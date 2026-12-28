import CoreGraphics
import Foundation

/// Visual quiet-window detection, shared with the CLI tests. Sampling does not wait for XCUI idleness.
enum RunnerStability {
  static let defaultDuration: TimeInterval = 0.5
  static let defaultTimeout: TimeInterval = 10
  static let defaultSettleTimeout: TimeInterval = 3
  static let durationRange = 0.1 ... 5.0
  static let timeoutRange = 0.0 ... 10.0
  static let pollInterval: TimeInterval = 0.1
  /// Allow for display discovery and a final XCTest capture after the polling deadline.
  static let captureAllowance: TimeInterval = 180
  static let imageEdge = 256
  static let pixelTolerance = 8

  struct Sample: Equatable {
    var width, height: Int
    var pixels: [UInt8]
    var isValid: Bool { width > 0 && height > 0 && pixels.count == width * height * 4 }
  }

  struct Options: Equatable {
    var duration: TimeInterval = defaultDuration
    var timeout: TimeInterval = defaultTimeout

    init(duration: TimeInterval = defaultDuration, timeout: TimeInterval = defaultTimeout) {
      self.duration = duration
      self.timeout = timeout
    }

    init(json: [String: Any]) throws {
      guard Set(json.keys).isSubset(of: ["stable", "for", "timeout", "bundleId"]) else {
        throw RunnerError.invalidField("unknown /wait field")
      }
      guard RunnerRequestValues.bool(json["stable"] ?? NSNull()) == true else {
        throw RunnerError.invalidField("stable: expected true")
      }
      duration = try RunnerStability.seconds("for", in: json, fallback: RunnerStability.defaultDuration, range: RunnerStability.durationRange)
      timeout = try RunnerStability.seconds("timeout", in: json, fallback: RunnerStability.defaultTimeout, range: RunnerStability.timeoutRange)
    }

    var settleJSON: [String: Any] { ["for": duration, "timeout": timeout] }
  }

  static func settleOptions(json: Any) throws -> Options {
    guard let object = json as? [String: Any] else {
      throw RunnerError.invalidField("settle: expected an object")
    }
    if let key = object.keys.sorted().first(where: { !["for", "timeout"].contains($0) }) {
      throw RunnerError.invalidField("settle: unknown key '\(key)'")
    }
    return Options(
      duration: try seconds("for", in: object, prefix: "settle.", fallback: defaultDuration, range: durationRange),
      timeout: try seconds("timeout", in: object, prefix: "settle.", fallback: defaultSettleTimeout, range: timeoutRange)
    )
  }

  private static func seconds(
    _ key: String, in object: [String: Any], prefix: String = "", fallback: Double, range: ClosedRange<Double>
  ) throws -> Double {
    guard let raw = object[key] else { return fallback }
    guard let value = RunnerRequestValues.number(raw), value.isFinite, range.contains(value) else {
      throw RunnerError.invalidField("\(prefix)\(key): expected seconds in \(range.lowerBound)...\(range.upperBound)")
    }
    return value
  }

  struct Outcome: Equatable {
    var stable: Bool
    var waitedMs: Int
    var json: [String: Any] { ["ok": true, "stable": stable, "waitedMs": waitedMs] }
  }

  struct SettleOutcome: Equatable {
    var changed: Bool?
    var stable: Bool
    var waitedMs: Int
    var changedArea: CGRect?
    var error: String?

    var json: [String: Any] {
      var object: [String: Any] = [
        "changed": changed ?? NSNull(),
        "stable": stable,
        "waitedMs": waitedMs,
        "changedArea": changedArea.map(RunnerElementTree.json) ?? NSNull()
      ]
      object["error"] = error
      return object
    }

    mutating func recordError(_ message: String) {
      stable = false
      if changed != true {
        changed = nil
        changedArea = nil
      }
      error = error.map { "\($0); \(message)" } ?? message
    }
  }

  /// RGB(A) bytes drawn at a fixed size. Compare against the start of the quiet window so slow drift
  /// cannot disappear into the per-channel tolerance. A changed size/orientation always resets it.
  static func samePixels(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
    guard !lhs.isEmpty, lhs.count == rhs.count else { return false }
    return zip(lhs, rhs).allSatisfy { abs(Int($0) - Int($1)) <= pixelTolerance }
  }

  /// Waits for stability using `wait` while comparing every post-touch sample against `before` and
  /// accumulating the bounding box of changed pixels in `screen` points. Capture failures after the
  /// touch return `changed: nil` with the reason so callers know the touch was already sent.
  static func settle(
    _ options: Options,
    before: Sample,
    screen: CGSize,
    now: () -> TimeInterval = { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 },
    pause: (TimeInterval) -> Void,
    sample: () throws -> Sample
  ) -> SettleOutcome {
    let start = now()
    var changed = false
    var sizeChanged = false
    var bounds: CGRect?
    func computedArea() -> CGRect? {
      guard !sizeChanged, screen.width > 0, screen.height > 0 else { return nil }
      return bounds.map {
        let sx = screen.width / CGFloat(before.width), sy = screen.height / CGFloat(before.height)
        return CGRect(x: $0.minX * sx, y: $0.minY * sy, width: $0.width * sx, height: $0.height * sy)
      }
    }
    do {
      let outcome = try wait(options, now: now, pause: pause, sample: { () throws -> Sample in
        let current = try sample()
        if !before.isValid || !current.isValid || current.width != before.width || current.height != before.height {
          changed = true
          sizeChanged = true
        } else if !sizeChanged, accumulateDiff(before, current, into: &bounds) {
          changed = true
        }
        return current
      }, equal: { $0.width == $1.width && $0.height == $1.height && samePixels($0.pixels, $1.pixels) })
      return SettleOutcome(changed: changed, stable: outcome.stable, waitedMs: outcome.waitedMs, changedArea: computedArea())
    } catch {
      let waitedMs = max(0, Int(((now() - start) * 1000).rounded()))
      return SettleOutcome(
        changed: changed ? true : nil,
        stable: false,
        waitedMs: waitedMs,
        changedArea: changed ? computedArea() : nil,
        error: String(describing: error)
      )
    }
  }

  /// Whether a `/tap` or `/press` response carries a valid `settle` object (absent on older runners).
  static func acceptsSettleAnswer(_ body: Data) -> Bool {
    guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
          let settle = object["settle"] as? [String: Any],
          RunnerRequestValues.bool(settle["stable"] ?? NSNull()) != nil,
          let waited = RunnerRequestValues.number(settle["waitedMs"] ?? NSNull()) else {
      return false
    }
    return waited.isFinite && waited >= 0
  }

  private static func accumulateDiff(_ lhs: Sample, _ rhs: Sample, into bounds: inout CGRect?) -> Bool {
    let width = lhs.width, height = lhs.height, tolerance = pixelTolerance
    var minX = width, minY = height, maxX = -1, maxY = -1
    lhs.pixels.withUnsafeBufferPointer { a in
      rhs.pixels.withUnsafeBufferPointer { b in
        guard let pa = a.baseAddress, let pb = b.baseAddress else { return }
        var i = 0
        var y = 0
        while y < height {
          var x = 0
          while x < width {
            let d0 = Int(pa[i]) &- Int(pb[i])
            let d1 = Int(pa[i &+ 1]) &- Int(pb[i &+ 1])
            let d2 = Int(pa[i &+ 2]) &- Int(pb[i &+ 2])
            let d3 = Int(pa[i &+ 3]) &- Int(pb[i &+ 3])
            if d0 > tolerance || d0 < -tolerance
              || d1 > tolerance || d1 < -tolerance
              || d2 > tolerance || d2 < -tolerance
              || d3 > tolerance || d3 < -tolerance {
              if x < minX { minX = x }
              if x > maxX { maxX = x }
              if y < minY { minY = y }
              if y > maxY { maxY = y }
            }
            i &+= 4
            x &+= 1
          }
          y &+= 1
        }
      }
    }
    guard maxX >= 0 else { return false }
    let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    bounds = bounds?.union(rect) ?? rect
    return true
  }

  /// The deadline includes acquisition. No new capture starts after it. One in flight may finish later,
  /// but cannot turn an expired wait into success. `now` is monotonic; `pause` drains the runner run loop.
  static func wait<Sample>(
    _ options: Options,
    now: () -> TimeInterval = { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 },
    pause: (TimeInterval) -> Void,
    sample: () throws -> Sample,
    equal: (Sample, Sample) -> Bool
  ) rethrows -> Outcome {
    let start = now()
    let deadline = start + options.timeout
    var baseline: Sample?
    var quietSince = start
    while true {
      let current = try sample()
      let time = now()
      if let previous = baseline, equal(previous, current) {
        if time <= deadline, time - quietSince >= options.duration {
          return Outcome(stable: true, waitedMs: Int(((time - start) * 1000).rounded()))
        }
      } else {
        baseline = current
        quietSince = time
      }
      guard time < deadline else {
        return Outcome(stable: false, waitedMs: Int(((time - start) * 1000).rounded()))
      }
      pause(min(pollInterval, deadline - time))
      if now() >= deadline {
        return Outcome(stable: false, waitedMs: Int(((now() - start) * 1000).rounded()))
      }
    }
  }
}
