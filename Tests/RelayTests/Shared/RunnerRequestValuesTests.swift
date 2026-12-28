import CoreGraphics
import Foundation
@testable import Relay
import Testing

struct RunnerRequestValuesTests {
  @Test func pointsOnTheScreenPassAndOthersAreRejected() throws {
    let portrait = CGSize(width: 402, height: 874)
    func outside(_ x: Double, _ y: Double, _ screen: CGSize = portrait) -> String? {
      RunnerRequestValues.pointOutsideScreen("x, y", x: x, y: y, screen: screen, orientation: "portrait")
    }
    // 0 <= x < width, 0 <= y < height; fractions inside the last point are fine.
    for (x, y) in [(0.0, 0.0), (401.0, 873.0), (401.9, 873.9), (200, 120)] {
      #expect(outside(x, y) == nil)
    }
    for (x, y) in [(402.0, 100.0), (100.0, 874.0), (500.0, 500.0), (-1.0, 10.0), (10.0, -0.5)] {
      #expect(outside(x, y) != nil)
    }
    // The landscape screen swaps the bounds: (800, 100) is inside it but not inside portrait.
    let landscape = CGSize(width: 874, height: 402)
    #expect(outside(800, 100, landscape) == nil)
    #expect(outside(100, 800, landscape) != nil)
    #expect(outside(800, 100) != nil)
    let message = try #require(RunnerRequestValues.pointOutsideScreen("to", x: 900, y: 100.5, screen: landscape, orientation: "landscapeLeft"))
    #expect(message == "to: (900, 100.5) is outside the screen, which is 874x402 points in landscapeLeft "
      + "(0 <= x < 874, 0 <= y < 402; relay health shows the screen)")
    // An unknown (empty) screen rejects nothing.
    #expect(outside(5000, 5000, .zero) == nil)
  }

  private func number(fromJSON text: String) throws -> Double? {
    let object = try JSONSerialization.jsonObject(with: Data("{\"v\":\(text)}".utf8)) as? [String: Any]
    return try RunnerRequestValues.number(#require(object?["v"]))
  }

  @Test func acceptsJSONNumbers() throws {
    #expect(try number(fromJSON: "1") == 1)
    #expect(try number(fromJSON: "0") == 0)
    #expect(try number(fromJSON: "12.5") == 12.5)
    #expect(try number(fromJSON: "-3") == -3)
  }

  @Test func readsOnlyJSONBooleansAsBooleans() throws {
    func bool(fromJSON text: String) throws -> Bool? {
      let object = try JSONSerialization.jsonObject(with: Data("{\"v\":\(text)}".utf8)) as? [String: Any]
      return try RunnerRequestValues.bool(#require(object?["v"]))
    }
    #expect(try bool(fromJSON: "true") == true)
    #expect(try bool(fromJSON: "false") == false)
    // NSNumber holds numbers too; 1 is not true.
    #expect(try bool(fromJSON: "1") == nil)
    #expect(try bool(fromJSON: "0") == nil)
    #expect(try bool(fromJSON: "\"true\"") == nil)
    #expect(try bool(fromJSON: "null") == nil)
  }

  /// `{"x": true, "y": 1}` used to be read as a tap at (1, 1).
  @Test func rejectsBooleansAndNonNumbers() throws {
    #expect(try number(fromJSON: "true") == nil)
    #expect(try number(fromJSON: "false") == nil)
    #expect(try number(fromJSON: "\"1\"") == nil)
    #expect(try number(fromJSON: "null") == nil)
    #expect(try number(fromJSON: "[1]") == nil)
  }

  /// `taps` of `/tap`: one when absent, else 1 or 2 as a JSON integer.
  @Test func tapsAreOneOrTwo() throws {
    func taps(fromJSON text: String) throws -> Int? {
      let object = try JSONSerialization.jsonObject(with: Data("{\"v\":\(text)}".utf8)) as? [String: Any]
      return RunnerRequestValues.taps(try #require(object?["v"]))
    }
    #expect(RunnerRequestValues.taps(nil) == 1)
    #expect(try taps(fromJSON: "1") == 1)
    #expect(try taps(fromJSON: "2") == 2)
    #expect(try taps(fromJSON: "2.0") == 2)
    for bad in ["0", "3", "1.5", "-1", "true", "\"2\"", "null"] {
      #expect(try taps(fromJSON: bad) == nil, "\(bad)")
    }
    // A double tap's second finger goes down after the first lifts, 0.1 s later: two /tap requests back to back,
    // which UIKit still took as a double tap, are further apart.
    #expect(RunnerRequestValues.tapPeriod > RunnerRequestValues.tapDuration)
    #expect(RunnerRequestValues.tapPeriod - RunnerRequestValues.tapDuration <= 0.1)
  }

  /// `count` and `duration` of `/button`.
  @Test func buttonCountAndDuration() throws {
    func value(_ text: String) throws -> Any {
      let object = try JSONSerialization.jsonObject(with: Data("{\"v\":\(text)}".utf8)) as? [String: Any]
      return try #require(object?["v"])
    }
    #expect(RunnerRequestValues.buttonCount(nil) == 1)
    #expect(RunnerRequestValues.buttonCount(try value("20")) == 20)
    for bad in ["0", "21", "1.5", "true", "\"2\""] {
      #expect(RunnerRequestValues.buttonCount(try value(bad)) == nil, "\(bad)")
    }
    #expect(try RunnerRequestValues.buttonDuration(nil).get() == nil)
    #expect(try RunnerRequestValues.buttonDuration(try value("1.5")).get() == 1.5)
    for bad in ["0", "0.01", "10.5", "true", "\"1\""] {
      #expect(throws: RunnerError.self, "\(bad)") { try RunnerRequestValues.buttonDuration(try value(bad)).get() }
    }
  }

  @Test func jpegQualityDefaultsWhenAbsent() {
    #expect(RunnerRequestValues.jpegQuality(nil) == RunnerRequestValues.defaultJPEGQuality)
  }

  @Test func acceptsJPEGQualityInRange() {
    #expect(RunnerRequestValues.jpegQuality("0.05") == 0.05)
    #expect(RunnerRequestValues.jpegQuality("0.5") == 0.5)
    #expect(RunnerRequestValues.jpegQuality("1") == 1)
  }

  /// Unparsable values used to fall back to 0.7, and out-of-range ones were clamped.
  @Test func rejectsInvalidJPEGQuality() {
    for value in ["abc", "", " 0.5", "0", "0.04", "1.01", "2.0", "-0.5", "nan", "inf"] {
      #expect(RunnerRequestValues.jpegQuality(value) == nil, "\(value)")
    }
  }

  @Test func parsesScreenshotSizeQueries() {
    #expect(RunnerRequestValues.screenshotMaxSize("1024") == 1024)
    #expect(RunnerRequestValues.screenshotMaxSize("16") == 16)
    for value in ["15", "0", "-1", "1.5", "", "abc"] {
      #expect(RunnerRequestValues.screenshotMaxSize(value) == nil, "\(value)")
    }
    #expect(RunnerRequestValues.screenshotScale("1") == 1)
    #expect(RunnerRequestValues.screenshotScale("0.1") == 0.1)
    #expect(RunnerRequestValues.screenshotScale("10") == 10)
    for value in ["0", "0.09", "10.5", "-1", "", "nan", "inf"] {
      #expect(RunnerRequestValues.screenshotScale(value) == nil, "\(value)")
    }
  }

  /// iPhone 17 Pro: 1206x2622 pixels, 402x874 points at 3x.
  private let portrait = CGSize(width: 1206, height: 2622)

  @Test func shrinksScreenshotsToTheLongerEdge() {
    #expect(RunnerRequestValues.screenshotSize(pixels: portrait, screenScale: 3, maxSize: 1024, scale: nil)
      == CGSize(width: 471, height: 1024))
    // Landscape keeps the same pixels per point.
    #expect(RunnerRequestValues.screenshotSize(pixels: CGSize(width: 2622, height: 1206), screenScale: 3, maxSize: 1024, scale: nil)
      == CGSize(width: 1024, height: 471))
  }

  @Test func shrinksScreenshotsToPixelsPerPoint() {
    #expect(RunnerRequestValues.screenshotSize(pixels: portrait, screenScale: 3, maxSize: nil, scale: 1)
      == CGSize(width: 402, height: 874))
    #expect(RunnerRequestValues.screenshotSize(pixels: portrait, screenScale: 3, maxSize: nil, scale: 1.5)
      == CGSize(width: 603, height: 1311))
    // Both: the smaller one wins.
    #expect(RunnerRequestValues.screenshotSize(pixels: portrait, screenScale: 3, maxSize: 600, scale: 1)
      == CGSize(width: 276, height: 600))
    #expect(RunnerRequestValues.screenshotSize(pixels: portrait, screenScale: 3, maxSize: 2000, scale: 1)
      == CGSize(width: 402, height: 874))
  }

  @Test func neverEnlargesScreenshots() {
    for (maxSize, scale) in [(nil, nil), (2622, nil), (5000, nil), (nil, 3.0), (nil, 4.0), (4000, 5.0)] as [(Int?, Double?)] {
      #expect(RunnerRequestValues.screenshotSize(pixels: portrait, screenScale: 3, maxSize: maxSize, scale: scale) == portrait,
              "\(String(describing: maxSize)) \(String(describing: scale))")
    }
  }

  @Test func describesScreenshotsInHeaders() {
    let headers = RunnerRequestValues.screenshotHeaders(image: CGSize(width: 471, height: 1024), screen: CGSize(width: 402, height: 874))
    #expect(headers == [
      "X-Relay-Image-Width": "471", "X-Relay-Image-Height": "1024",
      "X-Relay-Screen-Width": "402", "X-Relay-Screen-Height": "874", "X-Relay-Image-Scale": "1.172"
    ])
    let full = RunnerRequestValues.screenshotHeaders(image: CGSize(width: 2622, height: 1206), screen: CGSize(width: 874, height: 402))
    #expect(full["X-Relay-Image-Scale"] == "3")
  }
}

struct RunnerDragTests {
  let ends = ["from": ["x": 1, "y": 2], "to": ["x": 10, "y": 12]]

  @Test func dragTimesIncludeBothRests() throws {
    let drag = try RunnerDrag(json: ends)
    #expect(drag.timing.hold == 1.1)
    #expect(drag.timing.arrival == 2.3)
    let to = CGPoint(x: 100, y: 0)
    let path = drag.timing.path(from: .zero, to: to)
    #expect(path.points == [.zero, .zero, CGPoint(x: 96, y: 0), to])
    #expect(path.offsets == [1.1, 2.3, 2.8])
    #expect(drag.timing.lift == 2.8)
    let fast = RunnerDrag.Timing(hold: 0.05, duration: 0.2, endHold: 0.5)
    let up = fast.path(from: CGPoint(x: 180, y: 600), to: CGPoint(x: 180, y: 240))
    #expect(up.points.map(\.y) == [600, 600, 244, 240])
    #expect(up.offsets == [0.05, 0.25, 0.75])
    #expect(fast.lift == up.offsets.last)
    let short = fast.path(from: .zero, to: CGPoint(x: 3, y: 4))
    #expect(short.points[2] == CGPoint(x: 1.5, y: 2))
    let tiny = fast.path(from: .zero, to: CGPoint(x: 0, y: 1))
    #expect(tiny.offsets == [0.05, 0.25])
    #expect(fast.lift == 0.75)
    let immediate = try RunnerDrag(json: ["from": drag.from.json, "to": drag.to.json, "hold": 0, "endHold": 0])
    #expect(immediate.timing.path(from: .zero, to: to).offsets == [0, immediate.timing.duration])
    #expect(immediate.timing.hold == 0)
    #expect(immediate.timing.lift == immediate.timing.duration)
  }

  @Test func dragPathMovesDirectlyWithinOnePoint() {
    let timing = RunnerDrag.Timing(hold: 0.05, duration: 0.3, endHold: 0.5)
    let point = CGPoint(x: 5, y: 5)
    let same = timing.path(from: point, to: point)
    #expect(same.points == [point, point, point])
    #expect(same.offsets == [timing.hold, timing.arrival])
    for to in [CGPoint(x: 0.99, y: 0), CGPoint(x: 0, y: 1)] {
      #expect(timing.path(from: .zero, to: to).points == [.zero, .zero, to])
    }
    let over = timing.path(from: .zero, to: CGPoint(x: 1.02, y: 0))
    #expect(over.points == [.zero, .zero, CGPoint(x: 0.51, y: 0), CGPoint(x: 1.02, y: 0)])
    #expect(over.offsets == [timing.hold, timing.arrival, timing.lift])
  }

  @Test func dragErrorsNameTheEndOnce() {
    var body: [String: Any] = ends
    body["to"] = ["x": -1, "y": 2]
    do {
      _ = try RunnerDrag(json: body)
      Issue.record("accepted a negative point")
    } catch let error as RunnerError {
      #expect(error.description == "to: invalid field: expected x and y or element")
    } catch { Issue.record("unexpected error: \(error)") }
    let offscreen = RunnerError.pointOffscreen("from: (500, 1) is outside the screen").atDragEnd("from")
    #expect(offscreen.description == "invalid field: from: (500, 1) is outside the screen")
    #expect(offscreen.json["error"] as? String == offscreen.description)
    #expect(offscreen.json["endpoint"] as? String == "from")
  }

  @Test func dragTimingErrorsNameTheFieldThatOverflows() {
    for key in ["hold", "duration", "endHold"] {
      var body: [String: Any] = ends
      body[key] = 1e300
      do {
        _ = try RunnerDrag(json: body)
        Issue.record("accepted \(key) above the lift limit")
      } catch let error as RunnerError {
        #expect(error.description == RunnerError.invalidField(key).description)
      } catch { Issue.record("unexpected error: \(error)") }
    }
  }

  @Test func onlyLocalErrorsIdentifyADragEnd() {
    let covered = RunnerCoverage.Covered(target: "a", foreground: "b", alert: nil)
    for failure: RunnerError in [.displayUnknown("display"), .windowPositionUnknown("window"),
                                 .coveredByOtherApp(covered), .hitTestUnavailable("hit test")] {
      let reported = failure.atDragEnd("to")
      #expect(reported.status == failure.status)
      #expect(reported.code == failure.code)
      #expect(reported.description == failure.description)
      #expect(reported.json["endpoint"] == nil)
    }
    let point = RunnerError.pointOffscreen("x is outside").atDragEnd("to")
    #expect(point.json["endpoint"] as? String == "to")
    #expect(point.code == .pointOffscreen)
  }

  @Test func dragRejectsAnInvalidEndByName() throws {
    for name in ["from", "to"] {
      var body: [String: Any] = ends
      body[name] = ["x": 1, "element": ["identifier": "item"]]
      do {
        _ = try RunnerDrag(json: body)
        Issue.record("accepted a mixed target")
      } catch let error as RunnerError {
        #expect(error.code == .invalidRequest)
        #expect(error.json["endpoint"] as? String == name)
      }
    }
  }

  @Test func dragDoesNotAcceptPartialTargetsOrInvalidTiming() {
    for (name, value): (String, Any) in [
      ("from", ["x": 3]), ("to", ["x": 1, "y": true]), ("to", ["element": [:]]),
      ("from", ["element": ["identifier": "row"], "x": 2]), ("to", ["x": 1, "y": Double.infinity]),
      ("mode", "bad"), ("duration", false), ("hold", -1), ("duration", 0), ("endHold", -0.1),
      ("timeout", 3), ("bundleId", "app"), ("scroll", ["direction": "up"])
    ] {
      var body: [String: Any] = ends
      body[name] = value
      #expect(throws: RunnerError.self) { try RunnerDrag(json: body) }
    }
  }
}
