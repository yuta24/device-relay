import Foundation
@testable import Relay
import Testing

struct RunnerStabilityTests {
  @Test func validatesWireOptions() throws {
    let json = RunnerStability.Outcome(stable: false, waitedMs: 500).json
    #expect(json["ok"] as? Bool == true)
    #expect(json["stable"] as? Bool == false)
    #expect(json["waitedMs"] as? Int == 500)
    #expect(try RunnerStability.Options(json: ["stable": true]) == RunnerStability.Options())
    #expect(try RunnerStability.Options(json: ["stable": true, "for": 0.1, "timeout": 0])
      == RunnerStability.Options(duration: 0.1, timeout: 0))
    #expect(try RunnerStability.Options(json: ["stable": true, "for": 5, "timeout": 10, "bundleId": "host"])
      == RunnerStability.Options(duration: 5, timeout: 10))
    for json: [String: Any] in [[:], ["stable": false], ["stable": 1], ["stable": true, "for": true],
                                ["stable": true, "for": 0], ["stable": true, "for": 5.1], ["stable": true, "for": "1"],
                                ["stable": true, "timeout": -1], ["stable": true, "timeout": 11],
                                ["stable": true, "timeout": Double.infinity], ["stable": true, "extra": 0]] {
      #expect(throws: RunnerError.self) { try RunnerStability.Options(json: json) }
    }
  }

  @Test func detectsSmallLocalDrawingChanges() {
    #expect(RunnerStability.samePixels([0, 10, 255], [8, 2, 247]))
    #expect(!RunnerStability.samePixels([0, 10, 255], [9, 10, 255]))
    #expect(!RunnerStability.samePixels([], []))
    #expect(!RunnerStability.samePixels([1], [1, 1]))
  }

  private func sequence(_ values: [[UInt8]], duration: Double = 0.5, timeout: Double = 3,
                        cost: Double = 0) -> (RunnerStability.Outcome, Int) {
    var time = 0.0
    var index = 0
    let outcome = RunnerStability.wait(.init(duration: duration, timeout: timeout), now: { time }, pause: { time += $0 }, sample: {
      time += cost
      defer { index += 1 }
      return values[min(index, values.count - 1)]
    }, equal: RunnerStability.samePixels)
    return (outcome, index)
  }

  @Test func stableScreenWaitsForTheWholeQuietInterval() {
    let (outcome, _) = sequence([[20]])
    #expect(outcome.stable)
    #expect(outcome.waitedMs == 500)
    let (slow, _) = sequence([[20]], cost: 0.09)
    #expect(slow.stable)
    #expect(slow.waitedMs >= 590)
    #expect(slow.waitedMs < 800)
  }

  @Test func animationResetsQuietWindowAndDriftUsesTheWindowStart() {
    let (outcome, _) = sequence([[0], [6], [12], [18], [24], [30]])
    #expect(outcome.stable)
    #expect(outcome.waitedMs >= 900)
    let (repeating, _) = sequence((0 ..< 50).map { [$0 % 2 == 0 ? 0 : 255] }, timeout: 1)
    #expect(!repeating.stable)
    #expect(repeating.waitedMs == 1000)
  }

  @Test func timeoutIncludesCaptureAndNeverStartsAnotherAfterDeadline() {
    let (zero, captures) = sequence([[20]], timeout: 0)
    #expect(!zero.stable)
    #expect(zero.waitedMs == 0)
    #expect(captures == 1)
    let (late, count) = sequence([[20]], timeout: 0.3, cost: 0.4)
    #expect(!late.stable)
    #expect(late.waitedMs == 400)
    #expect(count == 1)
    #expect(!sequence([[20]], duration: 2, timeout: 0.5).0.stable)
  }

  @Test func failedCaptureDoesNotBecomeAQuietScreen() {
    #expect(throws: RunnerError.self) {
      try RunnerStability.wait(.init(), pause: { _ in }, sample: { () throws -> [UInt8] in
        throw RunnerError.actionFailed("capture failed")
      }, equal: RunnerStability.samePixels)
    }
  }

  @Test func validatesSettleWireOptions() throws {
    #expect(try RunnerStability.settleOptions(json: [:])
      == RunnerStability.Options(duration: 0.5, timeout: 3))
    #expect(try RunnerStability.settleOptions(json: ["for": 0.3])
      == RunnerStability.Options(duration: 0.3, timeout: 3))
    #expect(try RunnerStability.settleOptions(json: ["timeout": 0])
      == RunnerStability.Options(duration: 0.5, timeout: 0))
    #expect(try RunnerStability.settleOptions(json: ["for": 5, "timeout": 10])
      == RunnerStability.Options(duration: 5, timeout: 10))
    let invalid: [Any] = [
      true, 1, "0.5", [1], NSNull(),
      ["extra": 1], ["for": 0.5, "bundleId": "host"],
      ["for": true], ["for": "0.5"], ["for": NSNull()], ["for": 0.09], ["for": 5.1], ["for": Double.infinity],
      ["timeout": false], ["timeout": "3"], ["timeout": -0.1], ["timeout": 10.1], ["timeout": Double.nan]
    ]
    for value in invalid {
      #expect(throws: RunnerError.self, "\(value)") { try RunnerStability.settleOptions(json: value) }
    }
  }

  private func sample(width: Int = 4, height: Int = 4, fill: UInt8 = 0,
                      pixels changes: [(x: Int, y: Int, value: UInt8)] = []) -> RunnerStability.Sample {
    var bytes = [UInt8](repeating: fill, count: width * height * 4)
    for change in changes {
      let i = (change.y * width + change.x) * 4
      bytes[i] = change.value
    }
    return RunnerStability.Sample(width: width, height: height, pixels: bytes)
  }

  private func runSettle(
    before: RunnerStability.Sample,
    after: [RunnerStability.Sample],
    screen: CGSize = CGSize(width: 400, height: 800),
    duration: Double = 0.5,
    timeout: Double = 3
  ) -> RunnerStability.SettleOutcome {
    var time = 0.0
    var index = 0
    return RunnerStability.settle(.init(duration: duration, timeout: timeout), before: before, screen: screen,
                                  now: { time }, pause: { time += $0 }) {
      defer { index += 1 }
      return after[min(index, after.count - 1)]
    }
  }

  @Test func settleComputesChangedAreaAndStability() throws {
    let base = sample()
    // No change (within the per-channel tolerance of 8).
    let unchanged = runSettle(before: base, after: [sample(fill: 8)])
    #expect(unchanged == RunnerStability.SettleOutcome(changed: false, stable: true, waitedMs: 500, changedArea: nil))
    #expect(unchanged.json["changedArea"] is NSNull)

    // Changed region grows across frames and settles: changedArea is the union in screen points.
    let frame1 = sample(pixels: [(1, 1, 200)])
    let frame2 = sample(pixels: [(2, 3, 200)])
    let settled = runSettle(before: base, after: [frame1, frame2])
    #expect(settled.changed == true)
    #expect(settled.stable)
    #expect(settled.changedArea == CGRect(x: 100, y: 200, width: 200, height: 600))
    let area = try #require(settled.json["changedArea"] as? [String: Any])
    #expect(area["x"] as? NSDecimalNumber == 100)
    #expect(area["y"] as? NSDecimalNumber == 200)
    #expect(area["width"] as? NSDecimalNumber == 200)
    #expect(area["height"] as? NSDecimalNumber == 600)

    // Transient change only in the middle, then back to the pre-touch frame.
    let transient = runSettle(before: base, after: [sample(pixels: [(0, 0, 200)]), base])
    #expect(transient.changed == true)
    #expect(transient.stable)
    #expect(transient.changedArea == CGRect(x: 0, y: 0, width: 100, height: 200))

    // Screen size changes (e.g. rotation): changed is true, changedArea is null.
    let resized = runSettle(before: base, after: [sample(width: 8, height: 2)])
    #expect(resized.changed == true)
    #expect(resized.stable)
    #expect(resized.changedArea == nil)

    // Keeps moving past the timeout: changed is true, stable is false, changedArea covers the motion.
    let moving = (0 ..< 50).map { sample(pixels: [(3, 0, $0 % 2 == 0 ? 50 : 200)]) }
    let spinner = runSettle(before: base, after: moving, timeout: 1)
    #expect(spinner.changed == true)
    #expect(!spinner.stable)
    #expect(spinner.waitedMs == 1000)
    #expect(spinner.changedArea == CGRect(x: 300, y: 0, width: 100, height: 200))

    // Capture failure before observing any change: changed is nil, changedArea is nil, error is set.
    var timeBefore = 0.0
    let failedBefore = RunnerStability.settle(.init(duration: 0.5, timeout: 3), before: base, screen: CGSize(width: 400, height: 800),
                                              now: { timeBefore }, pause: { timeBefore += $0 }) {
      timeBefore += 0.12
      throw RunnerError.actionFailed("capture failed")
    }
    #expect(failedBefore.changed == nil)
    #expect(!failedBefore.stable)
    #expect(failedBefore.changedArea == nil)
    #expect(failedBefore.waitedMs == 120)
    #expect(failedBefore.error == "capture failed")
    #expect(failedBefore.json["changed"] is NSNull)
    #expect(failedBefore.json["error"] as? String == "capture failed")

    // Capture failure after observing a change: keeps changed: true and changedArea, sets stable: false and error.
    var timeAfter = 0.0
    var attempts = 0
    let failedAfter = RunnerStability.settle(.init(duration: 0.5, timeout: 3), before: base, screen: CGSize(width: 400, height: 800),
                                             now: { timeAfter }, pause: { timeAfter += $0 }) {
      attempts += 1
      timeAfter += 0.12
      if attempts == 1 { return sample(pixels: [(0, 0, 200)]) }
      throw RunnerError.actionFailed("capture failed")
    }
    #expect(failedAfter.changed == true)
    #expect(!failedAfter.stable)
    #expect(failedAfter.changedArea == CGRect(x: 0, y: 0, width: 100, height: 200))
    #expect(failedAfter.waitedMs == 340)
    #expect(failedAfter.error == "capture failed")

    // Capture failure after a screen size change: keeps changed: true, changedArea stays nil, sets error.
    var attemptsResize = 0
    let failedResize = RunnerStability.settle(.init(duration: 0.5, timeout: 3), before: base, screen: CGSize(width: 400, height: 800),
                                              now: { 0 }, pause: { _ in }) {
      attemptsResize += 1
      if attemptsResize == 1 { return sample(width: 8, height: 2) }
      throw RunnerError.actionFailed("capture failed")
    }
    #expect(failedResize.changed == true)
    #expect(!failedResize.stable)
    #expect(failedResize.changedArea == nil)
    #expect(failedResize.error == "capture failed")

    // Recording a stray XCTest issue during wait moves it into error without losing observed change.
    var recorded = settled
    recorded.recordError("issue during pause")
    #expect(recorded.changed == true && !recorded.stable && recorded.changedArea == settled.changedArea)
    #expect(recorded.error == "issue during pause")
    var recordedUnchanged = unchanged
    recordedUnchanged.recordError("issue during pause")
    #expect(recordedUnchanged.changed == nil && !recordedUnchanged.stable && recordedUnchanged.changedArea == nil)
    #expect(recordedUnchanged.error == "issue during pause")

    // Pre-touch capture errors note "nothing was sent" while preserving error code and status.
    for (error, code, status) in [
      (RunnerError.displayUnknown("display 3 is gone"), RunnerErrorCode.displayUnknown, 422),
      (RunnerError.actionFailed("screenshot failed"), RunnerErrorCode.xcuiFailed, 422),
      (RunnerError.internalError("cannot resize screen image"), RunnerErrorCode.internalError, 500)
    ] {
      let noted = error.notingNothingSent()
      #expect(noted.code == code && noted.status == status)
      #expect(noted.description.hasSuffix("; nothing was sent"))
      #expect(noted.notingNothingSent().description == noted.description)
    }
  }
}
