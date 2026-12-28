import Foundation

/// Checks on request values that the runner can't leave to a cast.
///
/// Like `RunnerAuth.swift`, this file is compiled into both the `relay` CLI and the runner target so the
/// SwiftPM unit tests cover it.
enum RunnerRequestValues {
  /// Device poses, deliberately distinct from the foreground app’s screen orientation.
  static func hingeOrientation(_ name: String) -> String? {
    ["portrait": "portrait", "portraitUpsideDown": "pud",
     "landscapeLeft": "landscape-left", "landscapeRight": "landscape-right"][name]
  }

  static let jpegQualityRange = 0.05 ... 1.0
  static let defaultJPEGQuality = 0.7

  /// The value of a JSON number, or nil for anything else. JSONSerialization returns `true`/`false` as
  /// NSNumber too, so booleans are told apart by their CF type.
  static func number(_ value: Any) -> Double? {
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
    return number.doubleValue
  }

  /// The value of a JSON boolean, or nil for anything else (a number included, though NSNumber holds both).
  static func bool(_ value: Any) -> Bool? {
    guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
    return number.boolValue
  }

  /// The `quality` query value: the default when absent, nil when it isn't a number in `jpegQualityRange`.
  static func jpegQuality(_ value: String?) -> Double? {
    guard let value else { return defaultJPEGQuality }
    guard let quality = Double(value), jpegQualityRange.contains(quality) else { return nil }
    return quality
  }

  /// Why the point `x`, `y` of a `/tap`, `/press`, or `/swipe` field (`name`: `x`/`y`, `from`, `to`) is
  /// outside `screen` (points in the displayed orientation, as `/health` reports it), or nil when it is
  /// inside. A point is inside when 0 <= x < width and 0 <= y < height: the last point row and column
  /// start at width - 1 and height - 1, so `width` itself is past the edge. Such a touch reaches nothing,
  /// so the runner answers 400 and sends nothing rather than report a success that did nothing.
  static func pointOutsideScreen(_ name: String, x: Double, y: Double, screen: CGSize, orientation: String) -> String? {
    let width = Double(screen.width), height = Double(screen.height)
    guard width > 0, height > 0 else { return nil }
    guard !((0 ..< width).contains(x) && (0 ..< height).contains(y)) else { return nil }
    return "\(name): (\(decimal(CGFloat(x))), \(decimal(CGFloat(y)))) is outside the screen, "
      + "which is \(decimal(screen.width))x\(decimal(screen.height)) points in \(orientation) "
      + "(0 <= x < \(decimal(screen.width)), 0 <= y < \(decimal(screen.height)); relay health shows the screen)"
  }

  /// The most taps one `/tap` sends: a double tap. XCUI's coordinate gestures have `tap()` and `doubleTap()`
  /// only, so both touch paths do the same counts.
  static let maxTaps = 2

  /// The most presses one `/button` sends (`count`), and the longest one press may be held (`duration`), on tvOS.
  static let maxButtonCount = 20
  static let buttonDurationRange = 0.05 ... 10.0

  /// The optional `count` of `/button`: 1 when absent, nil unless an integer in 1...maxButtonCount.
  static func buttonCount(_ value: Any?) -> Int? {
    guard let value else { return 1 }
    guard let count = number(value), count.rounded() == count, (1 ... Double(maxButtonCount)).contains(count) else { return nil }
    return Int(count)
  }

  /// The optional `duration` of `/button` in seconds: nil when absent (a plain press), `.failure` unless in `buttonDurationRange`.
  static func buttonDuration(_ value: Any?) -> Result<Double?, RunnerError> {
    guard let value else { return .success(nil) }
    guard let seconds = number(value), seconds.isFinite, buttonDurationRange.contains(seconds) else {
      return .failure(.invalidField("duration: expected seconds in \(decimal(CGFloat(buttonDurationRange.lowerBound)))..."
          + "\(decimal(CGFloat(buttonDurationRange.upperBound)))"))
    }
    return .success(seconds)
  }

  /// The optional `taps` of `/tap`: 1 when absent, nil unless an integer in 1...maxTaps.
  static func taps(_ value: Any?) -> Int? {
    guard let value else { return 1 }
    guard let taps = number(value), taps.rounded() == taps, (1 ... Double(maxTaps)).contains(taps) else { return nil }
    return Int(taps)
  }

  /// The finger of a synthesized tap is down this long, and goes down again `tapPeriod` after the last time,
  /// so a double tap's taps are 0.1 s apart, with no idle wait or round trip in between. Two `/tap`s sent back to
  /// back on the simulator were taken as a double tap, but 0.1 s more between them made two single taps.
  static let tapDuration: TimeInterval = 0.05
  static let tapPeriod: TimeInterval = 0.15

  /// The smallest `maxSize`; anything smaller is too blurry to read.
  static let minScreenshotMaxSize = 16
  static let screenshotScaleRange = 0.1 ... 10.0

  /// A `maxSize` query value (pixels of the longer edge): an integer of at least `minScreenshotMaxSize`.
  /// Nil when invalid.
  static func screenshotMaxSize(_ value: String) -> Int? {
    guard let size = Int(value), size >= minScreenshotMaxSize else { return nil }
    return size
  }

  /// A `scale` query value (image pixels per point, like `/health`'s `screen.scale`): a number in
  /// `screenshotScaleRange`. Nil when invalid.
  static func screenshotScale(_ value: String) -> Double? {
    guard let scale = Double(value), screenshotScaleRange.contains(scale) else { return nil }
    return scale
  }

  /// The size in pixels to encode a screenshot of `pixels` at, for a screen of `screenScale` pixels per
  /// point. `maxSize` caps the longer edge and `scale` the pixels per point; with both, the smaller wins.
  /// It never upscales, keeps the aspect ratio, and returns `pixels` itself when nothing shrinks.
  static func screenshotSize(pixels: CGSize, screenScale: CGFloat, maxSize: Int?, scale: Double?) -> CGSize {
    var factor: CGFloat = 1
    if let maxSize, max(pixels.width, pixels.height) > 0 {
      factor = min(factor, CGFloat(maxSize) / max(pixels.width, pixels.height))
    }
    if let scale, screenScale > 0 {
      factor = min(factor, CGFloat(scale) / screenScale)
    }
    guard factor < 1 else { return pixels }
    return CGSize(width: max(1, (pixels.width * factor).rounded()), height: max(1, (pixels.height * factor).rounded()))
  }

  /// Response headers of `/screenshot` that relate the image to the tap coordinates: its size in pixels,
  /// the screen in points in the displayed orientation (as `/health` reports it), and pixels per point.
  enum ScreenshotHeader {
    static let imageWidth = "X-Relay-Image-Width"
    static let imageHeight = "X-Relay-Image-Height"
    static let screenWidth = "X-Relay-Screen-Width"
    static let screenHeight = "X-Relay-Screen-Height"
    static let scale = "X-Relay-Image-Scale"
    /// The display ID of the captured display, sent only on devices with more than one (iPhone Duo).
    static let display = "X-Relay-Display"
  }

  /// The `ScreenshotHeader` values for an image of `image` pixels of a screen of `screen` points.
  static func screenshotHeaders(image: CGSize, screen: CGSize) -> [String: String] {
    let scale = screen.width > 0 ? image.width / screen.width : 0
    return [
      ScreenshotHeader.imageWidth: decimal(image.width),
      ScreenshotHeader.imageHeight: decimal(image.height),
      ScreenshotHeader.screenWidth: decimal(screen.width),
      ScreenshotHeader.screenHeight: decimal(screen.height),
      ScreenshotHeader.scale: decimal(scale)
    ]
  }

  /// The shortest decimal of `value` rounded to 1/1000, like the frames of `/source` ("402", "1.172").
  static func decimal(_ value: CGFloat) -> String {
    guard value.isFinite else { return "0" }
    let number = Double(value)
    // A finite but huge coordinate must produce a field error, not overflow Int while describing it.
    guard abs(number) < Double(Int.max) / 1000 else { return String(number) }
    let rounded = (number * 1000).rounded() / 1000
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
  }
}

/// The button names accepted by the CLI and the platform-specific runner.
enum RunnerButton: String, CaseIterable {
  case home, volumeUp, volumeDown
  case up, down, left, right, select, menu, playPause

  init?(requestName: String) {
    switch requestName {
    case "volume-up": self = .volumeUp
    case "volume-down": self = .volumeDown
    default:
      guard let button = Self(rawValue: requestName) else { return nil }
      self = button
    }
  }

  func isSupported(television: Bool, simulator: Bool) -> Bool {
    switch self {
    case .home: return true
    case .volumeUp, .volumeDown: return !television && !simulator
    default: return television
    }
  }
}

/// Both ends of a drag are resolved before the single down/move/lift record is sent.
struct RunnerDrag: Equatable {
  enum End: Equatable {
    case point(CGPoint)
    case element(RunnerElementSelector)

    var json: [String: Any] {
      switch self {
      case .point(let point): return ["x": point.x, "y": point.y]
      case .element(let selector): return ["element": selector.json]
      }
    }

    init(_ name: String, _ value: Any?) throws {
      let object = value as? [String: Any] ?? [:]
      if let element = object["element"], object.count == 1 {
        do { self = .element(try RunnerElementSelector(json: element)) }
        catch { throw RunnerError.invalidField(String(describing: error)) }
      } else {
        guard Set(object.keys) == ["x", "y"],
              let x = object["x"].flatMap(RunnerRequestValues.number), x.isFinite, x >= 0,
              let y = object["y"].flatMap(RunnerRequestValues.number), y.isFinite, y >= 0 else {
          throw RunnerError.invalidField("expected x and y or element")
        }
        self = .point(CGPoint(x: x, y: y))
      }
    }
  }

  struct Timing: Equatable {
    let hold: TimeInterval
    let duration: TimeInterval
    let endHold: TimeInterval

    var arrival: TimeInterval { hold + duration }
    var lift: TimeInterval { arrival + endHold }

    // UIKit can ignore repeated samples at the same position when estimating release velocity.
    // Spread the last few points over endHold, using at most half of a short move.
    func path(from: CGPoint, to: CGPoint) -> (points: [CGPoint], offsets: [TimeInterval]) {
      let distance = hypot(to.x - from.x, to.y - from.y)
      guard lift > arrival, distance > 1 else {
        return ([from, from, to], [hold, arrival])
      }
      let fraction = min(4 / distance, 0.5)
      let near = CGPoint(x: to.x + (from.x - to.x) * fraction, y: to.y + (from.y - to.y) * fraction)
      return ([from, from, near, to], [hold, arrival, lift])
    }
  }

  let from: End
  let to: End
  let timing: Timing
  let timeout: TimeInterval
  var bundleID: String?
  let mode: String?

  init(json: [String: Any]) throws {
    let keys = ["from", "to", "hold", "duration", "endHold", "timeout", "bundleId", "mode"]
    if let unknown = json.keys.sorted().first(where: { !keys.contains($0) }) {
      throw RunnerError.invalidField(unknown)
    }
    func end(_ name: String) throws -> End {
      do { return try End(name, json[name]) }
      catch let error as RunnerError { throw error.atDragEnd(name) }
    }
    from = try end("from")
    to = try end("to")
    func seconds(_ key: String, _ fallback: Double) throws -> Double {
      guard let value = json[key] else { return fallback }
      guard let number = RunnerRequestValues.number(value), number.isFinite, number >= 0,
            key != "duration" || number > 0 else { throw RunnerError.invalidField(key) }
      return number
    }
    let hold = try seconds("hold", 1.1)
    let duration = try seconds("duration", 1.2)
    let endHold = try seconds("endHold", 0.5)
    timing = Timing(hold: hold, duration: duration, endHold: endHold)
    // The synthesizer converts lift + its completion grace to Int for the timeout error.
    let limit = Double(Int.max) - 1024
    guard hold < limit else { throw RunnerError.invalidField("hold") }
    guard timing.arrival > hold, timing.arrival < limit else { throw RunnerError.invalidField("duration") }
    guard timing.lift < limit else { throw RunnerError.invalidField("endHold") }
    guard let timeout = RunnerElementLookup.timeout(json["timeout"]) else { throw RunnerError.invalidField("timeout") }
    self.timeout = timeout
    mode = json["mode"] as? String
    if json["mode"] != nil, !["auto", "private", "xcui"].contains(mode ?? "") { throw RunnerError.invalidField("mode") }
    bundleID = json["bundleId"] as? String
    if json["bundleId"] != nil, bundleID?.isEmpty != false { throw RunnerError.invalidField("bundleId") }
    if case .point = from, case .point = to, bundleID != nil || json["timeout"] != nil {
      throw RunnerError.invalidField("bundleId and timeout require an element")
    }
  }

  var json: [String: Any] {
    var body: [String: Any] = ["from": from.json, "to": to.json, "hold": timing.hold,
                               "duration": timing.duration, "endHold": timing.endHold]
    body["mode"] = mode
    body["bundleId"] = bundleID
    if timeout > 0 { body["timeout"] = timeout }
    return body
  }
}
