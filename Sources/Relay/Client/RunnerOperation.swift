import Foundation

/// One request to the runner, as the runner commands (`relay tap`, `relay find`, ...) describe it.
///
/// Kept apart from argument parsing and from output so another front end (an MCP server, say) can build
/// the same operations from its own input and send them with `RunnerControl`.
enum RunnerOperation: Equatable {
  indirect case scrolling(RunnerOperation, RunnerScrolling.Options)
  case ping
  case health
  case foreground
  case waitStable(RunnerStability.Options, bundleID: String?)
  case screenshot(RunnerScreenshot)
  case source(format: String?, maxDepth: Int?, filter: String?, bundleID: String?)
  /// `gone`: wait for no element to match instead of for one to (`relay find --gone`).
  case find(RunnerElementSelector, limit: Int?, timeout: TimeInterval?, bundleID: String?, gone: Bool = false)
  case tap(RunnerTouch)
  case press(RunnerTouch)
  case pinch(RunnerTouch, RunnerPinch.Options)
  case drag(RunnerDrag)
  case swipe(from: RunnerPoint, to: RunnerPoint, duration: TimeInterval?, hold: TimeInterval?, mode: String?)
  /// Sets a slider or a picker wheel (`relay adjust`).
  case adjust(RunnerElementSelector, RunnerAdjusting.Target, timeout: TimeInterval?, bundleID: String?)
  /// `clear`: empty the field first (`relay type --clear`).
  case type(text: String?, keys: [String], bundleID: String?, clear: Bool = false)
  case key(String, bundleID: String?)
  /// `count` presses one after another, each held `duration` seconds (tvOS remote buttons); nil sends neither key.
  case button(String, count: Int? = nil, duration: TimeInterval? = nil)
  /// Moves the focus to an element with the remote's arrows (tvOS, `relay focus`).
  case focus(RunnerFocus.Request)
  case hinge(Double?)
  case orientation(String)
  case launch(bundleID: String)
  /// A URL checked with `RunnerOpen.url(_:)`; nil `bundleID` lets the system pick the app.
  case open(url: String, bundleID: String?)
  case terminate(bundleID: String)
  case shutdown

  /// The name of the `relay` command that sends it.
  var commandName: String {
    switch self {
    case .scrolling(let base, _): return base.commandName
    case .ping: return "ping"
    case .health: return "health"
    case .foreground: return "foreground"
    case .waitStable: return "wait"
    case .screenshot: return "screenshot"
    case .source: return "source"
    case .find: return "find"
    case .tap: return "tap"
    case .press: return "press"
    case .pinch: return "pinch"
    case .drag: return "drag"
    case .swipe: return "swipe"
    case .adjust: return "adjust"
    case .type: return "type"
    case .key: return "key"
    case .button: return "button"
    case .focus: return "focus"
    case .hinge: return "hinge"
    case .orientation: return "orientation"
    case .launch: return "launch"
    case .open: return "open"
    case .terminate: return "terminate"
    case .shutdown: return "shutdown"
    }
  }

  /// The element selector the operation sends, nil for one without.
  var selector: RunnerElementSelector? {
    switch self {
    case .scrolling(let base, _): return base.selector
    case .find(let selector, _, _, _, _), .adjust(let selector, _, _, _): return selector
    case .focus(let request): return request.selector
    case .tap(let touch), .press(let touch), .pinch(let touch, _):
      guard case .element(let selector) = touch.target else { return nil }
      return selector
    default: return nil
    }
  }

  var request: RunnerHTTPRequest {
    switch self {
    case .scrolling(let base, let options):
      var request = base.request
      request.body?["scroll"] = options.json
      request.body?["timeout"] = options.timeout
      return request
    case .ping: return .get("/ping")
    case .health: return .get("/health")
    case .foreground: return .get("/foreground")
    case .waitStable(let options, let bundleID):
      var body: [String: Any] = ["stable": true, "for": options.duration, "timeout": options.timeout]
      body["bundleId"] = bundleID
      return .post("/wait", body)
    case .screenshot(let screenshot):
      return .get("/screenshot", query: [
        ("format", screenshot.format),
        ("quality", screenshot.quality.map { String($0) }),
        ("maxSize", screenshot.maxSize.map(String.init)),
        ("scale", screenshot.scale.map { String($0) })
      ])
    case .source(let format, let maxDepth, let filter, let bundleID):
      return .get("/source", query: [
        ("format", format), ("maxDepth", maxDepth.map(String.init)), ("filter", filter), ("bundleId", bundleID)
      ])
    case .find(let selector, let limit, let timeout, let bundleID, let gone):
      var body: [String: Any] = ["element": selector.json]
      body["limit"] = limit
      body["timeout"] = timeout
      body["bundleId"] = bundleID
      body["gone"] = gone ? true : nil
      return .post("/find", body)
    case .tap(let touch): return .post("/tap", touch.json)
    case .press(let touch): return .post("/press", touch.json)
    case .pinch(let touch, let options):
      var body = touch.json
      body["scale"] = options.scale
      body["radius"] = options.radius
      body["duration"] = options.duration
      return .post("/pinch", body)
    case .drag(let drag): return .post("/drag", drag.json)
    case .swipe(let from, let to, let duration, let hold, let mode):
      var body: [String: Any] = ["from": from.json, "to": to.json]
      body["duration"] = duration
      body["hold"] = hold
      body["mode"] = mode
      return .post("/swipe", body)
    case .adjust(let selector, let target, let timeout, let bundleID):
      var body: [String: Any] = ["element": selector.json]
      switch target {
      case .position(let position): body["position"] = position
      case .pickerValue(let value): body["pickerValue"] = value
      }
      body["timeout"] = timeout
      body["bundleId"] = bundleID
      return .post("/adjust", body)
    case .type(let text, let keys, let bundleID, let clear):
      var body: [String: Any] = [:]
      body["text"] = text
      body["keys"] = keys.isEmpty ? nil : keys
      body["bundleId"] = bundleID
      body["clear"] = clear ? true : nil
      return .post("/type", body)
    case .key(let key, let bundleID):
      var body: [String: Any] = ["key": key]
      body["bundleId"] = bundleID
      return .post("/key", body)
    case .button(let name, let count, let duration):
      var body: [String: Any] = ["name": name]
      body["count"] = count
      body["duration"] = duration
      return .post("/button", body)
    case .focus(let request): return .post("/focus", request.json)
    case .hinge(let angle): return angle.map { .post("/hinge", ["angle": $0]) } ?? .get("/hinge")
    case .orientation(let name): return .post("/orientation", ["orientation": name])
    case .launch(let bundleID): return .post("/launch", ["bundleId": bundleID])
    case .open(let url, let bundleID):
      var body: [String: Any] = ["url": url]
      body["bundleId"] = bundleID
      return .post("/open", body)
    case .terminate(let bundleID): return .post("/terminate", ["bundleId": bundleID])
    case .shutdown: return .post("/shutdown", [:])
    }
  }

  /// How long the runner may legitimately take beyond a normal round trip: element waits, gesture
  /// durations, app state waits, and typing, which the HTTP timeout must not cut short. A request cut
  /// short leaves the runner busy with it, so the next command gets 409.
  var waitTime: TimeInterval {
    switch self {
    case .scrolling(let base, let options):
      return base.waitTime - base.selectorTimeout + options.timeout + RunnerScrolling.lastGestureWait
    case .waitStable(let options, _): return options.timeout + RunnerStability.captureAllowance
    case .find(_, _, let timeout, _, _): return timeout ?? 0
    case .tap(let touch):
      return (touch.timeout ?? 0) + Double((touch.taps ?? 1) - 1) * RunnerRequestValues.tapPeriod + touch.settleWaitTime
    case .press(let touch):
      return (touch.timeout ?? 0) + (touch.duration ?? 1) + touch.settleWaitTime
    case .pinch(let touch, let options):
      // Private completion grace is 10 s: the 30 s base leaves 20 s after it.
      return (touch.timeout ?? 0) + (touch.mode == "private"
        ? options.movementDuration + 2 * RunnerPinch.rest : RunnerPinch.xcuiAnswer)
    case .drag(let drag):
      // Auto can fall back to XCUI, which waits for the app to be idle both before and after the drag.
      return drag.timeout + drag.timing.lift + (drag.mode == "private" ? 0 : RunnerAdjusting.idleWait)
    case .swipe(_, _, let duration, let hold, _): return (duration ?? 0.3) + (hold ?? 0.05)
    // The runner answers within `RunnerAdjusting.longestAnswer` of finding the element (XCUI's idle waits and the last
    // slider correction included), so with the 30 s on top relay waits at least 20 s past the answer.
    case .adjust(_, _, let timeout, _): return (timeout ?? 0) + RunnerAdjusting.longestAnswer
    case .hinge: return 10 // runner: 2 s preflight + 3 s confirmation + 5 s display settling; CLI adds 30 s.
    // Duo: up to 2 s preflight + 3 s screen wait + 1 s settling. Leave at least 20 s beyond the answer.
    case .orientation: return 10
    case .launch, .open, .terminate: return Self.applicationStateWait
    // The runner gives up on synthesized text `RunnerTyping.synthesisGrace` after this, so it answers within
    // the 30 s on top. Clearing comes first with a grace of its own, which is added whole (`clearGiveUp`), so
    // the answer wait stays as far past the runner's give-up with --clear as without.
    case .type(let text, let keys, _, let clear):
      return RunnerTyping.wait(text: text ?? "", keyCount: keys.count) + (clear ? RunnerTyping.clearGiveUp : 0)
    case .key: return RunnerTyping.wait(text: "", keyCount: 1)
    case .button(_, let count, let duration):
      return Double(count ?? 1) * ((duration ?? 0) + RunnerFocus.pressAllowance)
    case .focus(let request): return request.answerTime
    default: return 0
    }
  }

  var baseOperation: RunnerOperation {
    if case .scrolling(let base, _) = self { return base.baseOperation }
    return self
  }

  var touch: RunnerTouch? {
    switch self {
    case .tap(let touch), .press(let touch): return touch
    default: return nil
    }
  }

  var scrollOptions: RunnerScrolling.Options? {
    if case .scrolling(_, let options) = self { return options }
    return nil
  }

  var selectorTimeout: TimeInterval {
    switch self {
    case .find(_, _, let timeout, _, _), .adjust(_, _, let timeout, _): return timeout ?? 0
    case .focus(let request): return request.timeout
    case .tap(let touch), .press(let touch), .pinch(let touch, _): return touch.timeout ?? 0
    default: return 0
    }
  }

  /// The app that must be installed for the operation to do anything: relay checks it before sending
  /// (`AppInstallCheck`), so a typo fails at once rather than after the runner's wait.
  var installRequiredBundleID: String? {
    switch self {
    case .launch(let bundleID): return bundleID
    case .open(_, let bundleID): return bundleID
    default: return nil
    }
  }

  /// `activate()` and `terminate()` wait for the app to reach the state for up to XCTest's
  /// application state timeout: 60 s once the runner restores it, but 120 s (the scheme's
  /// `-XCUIApplicationStateTimeout`) when the runner cannot, which relay cannot tell from here.
  static let applicationStateWait: TimeInterval = 120
}

struct RunnerPoint: Equatable {
  var x: Double
  var y: Double

  var json: [String: Any] { ["x": x, "y": y] }
}

/// `/tap` and `/press`: a point, or the element a selector picks.
struct RunnerTouch: Equatable {
  enum Target: Equatable {
    case point(RunnerPoint)
    case element(RunnerElementSelector)
  }

  var target: Target
  /// `/press` only.
  var duration: TimeInterval?
  /// `/tap` only: how many taps (2 is a double tap); nil is one.
  var taps: Int?
  /// `private` or `xcui`; nil lets the runner choose.
  var mode: String?
  /// Element targets only: seconds to wait for the element, and the app to look in.
  var timeout: TimeInterval?
  var bundleID: String?
  /// Observe visual change and settling after `/tap` or `/press` (`--settle`).
  var settle: RunnerStability.Options?

  var settleWaitTime: TimeInterval {
    settle.map { $0.timeout + RunnerStability.captureAllowance } ?? 0
  }

  var json: [String: Any] {
    var body: [String: Any]
    switch target {
    case .point(let point): body = point.json
    case .element(let selector): body = ["element": selector.json]
    }
    body["duration"] = duration
    body["taps"] = taps
    body["mode"] = mode
    body["timeout"] = timeout
    body["bundleId"] = bundleID
    body["settle"] = settle?.settleJSON
    return body
  }
}

struct RunnerScreenshot: Equatable {
  /// `png` or `jpeg`; nil is the runner's default (png).
  var format: String?
  var quality: Double?
  /// The longest edge in pixels, and the pixels per point; the runner shrinks the image to fit both.
  var maxSize: Int?
  var scale: Double?
  /// Where to save the image: a path, `-` for stdout, or nil for a new file under the temporary directory.
  var output: String?

  var fileExtension: String { format == "jpeg" ? "jpg" : "png" }

  var isResized: Bool { maxSize != nil || scale != nil }
}

struct RunnerHTTPRequest {
  var method: String
  /// The path with its query, relative to the runner URL.
  var path: String
  /// The JSON body of a POST.
  var body: [String: Any]?

  static func get(_ path: String, query: [(String, String?)] = []) -> RunnerHTTPRequest {
    var components = URLComponents()
    components.path = path
    let items = query.compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
    components.queryItems = items.isEmpty ? nil : items
    return RunnerHTTPRequest(method: "GET", path: components.string ?? path, body: nil)
  }

  static func post(_ path: String, _ body: [String: Any]) -> RunnerHTTPRequest {
    RunnerHTTPRequest(method: "POST", path: path, body: body)
  }
}
