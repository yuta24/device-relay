import CoreGraphics
import Foundation

/// `/focus` on tvOS: moves the focus engine's focus to the element a selector picks by pressing the remote's arrows,
/// and optionally presses select there. The policy and the loop live here, with the remote and the snapshots passed in,
/// so the SwiftPM unit tests cover them; the runner only presses buttons and takes snapshots.
enum RunnerFocus {
  static let defaultMaxPresses = 30
  static let maxPresses = 100
  /// How long one press may take to move the focus before the direction counts as blocked.
  static let settleLimit: TimeInterval = 1
  static let settlePoll: TimeInterval = 0.1
  /// How long to wait for any element to have the focus, at least: an app just launched places it a moment after it
  /// is in front (on an Apple TV, after relay launch answers).
  static let focusWait: TimeInterval = 2
  /// The same focused element (and frame) seen this many times means the presses go round in a loop.
  static let visitLimit = 3

  enum Direction: String, CaseIterable {
    case up, down, left, right

    var button: RunnerButton {
      switch self {
      case .up: return .up
      case .down: return .down
      case .left: return .left
      case .right: return .right
      }
    }
  }

  struct Invalid: Error, CustomStringConvertible {
    var description: String
    init(_ text: String) { description = text }
  }

  /// The `/focus` body.
  struct Request: Equatable {
    static let keys: Set<String> = ["element", "select", "direction", "maxPresses", "timeout", "bundleId"]

    var selector: RunnerElementSelector
    /// Press select once the element has the focus.
    var select = false
    /// Where to press while no element matches (the target is past the end of a lazily loaded list); nil fails at once.
    var direction: Direction?
    var maxPresses = RunnerFocus.defaultMaxPresses
    /// How long to wait for the element to appear before pressing anything, as `timeout` of `/tap`.
    var timeout: TimeInterval = 0
    var bundleID: String?

    init(selector: RunnerElementSelector, select: Bool = false, direction: Direction? = nil,
         maxPresses: Int = RunnerFocus.defaultMaxPresses, timeout: TimeInterval = 0, bundleID: String? = nil) {
      self.selector = selector
      self.select = select
      self.direction = direction
      self.maxPresses = maxPresses
      self.timeout = timeout
      self.bundleID = bundleID
    }

    init(json object: [String: Any]) throws {
      if let key = object.keys.sorted().first(where: { !Self.keys.contains($0) }) {
        throw Invalid("unknown key '\(key)' (expected \(Self.keys.sorted().joined(separator: ", ")))")
      }
      guard let element = object["element"] else { throw Invalid("element: required") }
      do { selector = try RunnerElementSelector(json: element) }
      catch { throw Invalid(String(describing: error)) }
      if selector.visibility == .hittable {
        throw Invalid("element.hittable: what a touch reaches says nothing about the focus; use onscreen")
      }
      if let value = object["select"] {
        guard let flag = RunnerRequestValues.bool(value) else { throw Invalid("select: expected true or false") }
        select = flag
      }
      if let value = object["direction"] {
        guard let text = value as? String, let direction = Direction(rawValue: text) else {
          throw Invalid("direction: expected up, down, left, or right")
        }
        self.direction = direction
      }
      if let value = object["maxPresses"] {
        guard let number = RunnerRequestValues.number(value), number.rounded() == number,
              (1 ... Double(RunnerFocus.maxPresses)).contains(number) else {
          throw Invalid("maxPresses: expected an integer in 1...\(RunnerFocus.maxPresses)")
        }
        maxPresses = Int(number)
      }
      guard let timeout = RunnerElementLookup.timeout(object["timeout"]) else {
        throw Invalid("timeout: expected seconds in 0...\(Int(RunnerElementLookup.maxTimeout))")
      }
      self.timeout = timeout
      if let value = object["bundleId"] {
        guard let text = value as? String, !text.isEmpty else { throw Invalid("bundleId: expected a non-empty string") }
        bundleID = text
      }
    }

    var json: [String: Any] {
      var object: [String: Any] = ["element": selector.json]
      object["select"] = select ? true : nil
      object["direction"] = direction?.rawValue
      object["maxPresses"] = maxPresses == RunnerFocus.defaultMaxPresses ? nil : maxPresses
      object["timeout"] = timeout == 0 ? nil : timeout
      object["bundleId"] = bundleID
      return object
    }

    /// The longest the runner may take to answer: the wait for the focus, then for the element, and each press and its
    /// settling.
    var answerTime: TimeInterval {
      max(timeout, RunnerFocus.focusWait) + timeout + Double(maxPresses + (select ? 1 : 0)) * (RunnerFocus.settleLimit + RunnerFocus.pressAllowance)
    }
  }

  /// What one remote press takes in XCTest (about 0.25 s measured on the tvOS 27.2 simulator), with room to spare.
  static let pressAllowance: TimeInterval = 1

  /// Where the focus is: the deepest element with `hasFocus` (the focus engine marks one element), first in document order.
  static func focused(in root: RunnerElementNode) -> RunnerElementMatch? {
    var best: RunnerElementMatch?
    func visit(_ node: RunnerElementNode, path: [Int]) {
      let path = node.snapshotPath ?? path
      if node.hasFocus, path.count > (best?.path.count ?? -1) {
        var element = node
        element.children = []
        best = RunnerElementMatch(index: 0, node: element, path: path)
      }
      for (index, child) in node.children.enumerated() { visit(child, path: path + [index]) }
    }
    visit(root, path: [])
    return best
  }

  /// Whether the focus is on the target: the element itself, inside it (a cell's content), or around it (the focused
  /// button or cell that holds the text the selector named).
  static func reached(focused: [Int], target: [Int]) -> Bool {
    focused.starts(with: target) || target.starts(with: focused)
  }

  /// The arrows that move from `from` toward `to`, in the order to try them. An axis on which the frames do not overlap
  /// comes first, vertical before horizontal (tvOS screens are rows of shelves); when they overlap on both axes, the
  /// axis on which their centers are further apart. Empty when the centers coincide.
  static func directions(from: CGRect, to: CGRect) -> [Direction] {
    var vertical: Direction?
    if to.minY >= from.maxY { vertical = .down } else if to.maxY <= from.minY { vertical = .up }
    var horizontal: Direction?
    if to.minX >= from.maxX { horizontal = .right } else if to.maxX <= from.minX { horizontal = .left }
    let separated = [vertical, horizontal].compactMap { $0 }
    if !separated.isEmpty {
      // The other axis may still be worth a try when the first is blocked: by the centers.
      let dx = to.midX - from.midX, dy = to.midY - from.midY
      var result = separated
      if vertical == nil, dy != 0 { result.append(dy > 0 ? .down : .up) }
      if horizontal == nil, dx != 0 { result.append(dx > 0 ? .right : .left) }
      return result
    }
    let dx = to.midX - from.midX, dy = to.midY - from.midY
    var byCenter: [(Direction, CGFloat)] = []
    if dy != 0 { byCenter.append((dy > 0 ? .down : .up, abs(dy))) }
    if dx != 0 { byCenter.append((dx > 0 ? .right : .left, abs(dx))) }
    return byCenter.sorted { $0.1 > $1.1 }.map(\.0)
  }

  /// The matches the focus can go to: those not inside another match. On tvOS a button's label is also the label of
  /// the text inside it, and the focus on the button is the focus on both, so `--label Bravo` means the button.
  static func outermost(_ matches: [RunnerElementMatch]) -> [RunnerElementMatch] {
    let kept = matches.filter { match in
      !matches.contains { other in other.path != match.path && match.path.starts(with: other.path) }
    }
    return kept.enumerated().map { index, match in
      var match = match
      match.index = index
      return match
    }
  }

  /// The element the selector picks for the focus to go to: like a touch's, but it may be off the screen (the focus
  /// engine scrolls to it) and needs only a frame to aim at. Matches inside another match don't count (`outermost`).
  static func target(_ selector: RunnerElementSelector, in root: RunnerElementNode, screen: CGRect?)
    -> Result<RunnerElementMatch, RunnerElementLookupFailure> {
    let matches = outermost(selector.allMatches(in: root, screen: screen))
    let match: RunnerElementMatch
    switch (matches.count, selector.index) {
    case (0, _):
      return .failure(RunnerElementLookupFailure(reason: .notFound, count: 0, candidates: []))
    case (_, let index?):
      guard matches.indices.contains(index) else {
        return .failure(RunnerElementLookupFailure(reason: .indexOutOfRange, count: matches.count, candidates: matches))
      }
      match = matches[index]
    case (1, nil):
      match = matches[0]
    case (_, nil):
      return .failure(RunnerElementLookupFailure(reason: .ambiguous, count: matches.count, candidates: matches))
    }
    let frame = match.node.frame
    guard match.node.positionUnknown == nil, frame.width > 0, frame.height > 0, frame.origin.x.isFinite, frame.origin.y.isFinite else {
      return .failure(RunnerElementLookupFailure(reason: .emptyFrame, count: matches.count, candidates: [match]))
    }
    guard match.node.enabled else {
      return .failure(RunnerElementLookupFailure(reason: .disabled, count: matches.count, candidates: [match]))
    }
    return .success(match)
  }

  /// Why the focus did not get to the element. Answered with 422 `focus_unreachable`.
  struct Unreachable: Error {
    enum Reason: String {
      /// No element has the focus (the app is not in front, or nothing in it can take the focus).
      case noFocus
      /// No arrow toward the element moves the focus, or the presses go round in a loop.
      case blocked
      case maxPresses
    }

    var reason: Reason
    var presses: Int
    var focused: RunnerElementMatch?
    var element: RunnerElementMatch?

    var message: String {
      switch reason {
      case .noFocus: return "no element has the focus; bring the app to the front (relay launch) and check relay source for hasFocus"
      case .blocked:
        return "the focus does not move any closer to the element; it may not take the focus (a text label, a disabled control), "
          + "or the way to it needs a detour"
      case .maxPresses where element == nil: return "the element did not appear in \(presses) presses"
      case .maxPresses: return "the focus did not reach the element in \(presses) presses"
      }
    }

    var json: [String: Any] {
      [
        "ok": false,
        "code": RunnerErrorCode.focusUnreachable.rawValue,
        "error": message,
        "reason": reason.rawValue,
        "presses": presses,
        "focused": focused.map(\.json) ?? NSNull(),
        "element": element.map(\.json) ?? NSNull()
      ]
    }
  }

  struct Outcome {
    var presses: Int
    var element: RunnerElementMatch
    var focused: RunnerElementMatch
    var select: Bool

    func json(bundleID: String) -> [String: Any] {
      ["ok": true, "bundleId": bundleID, "presses": presses, "element": element.json, "focused": focused.json, "select": select]
    }
  }

  /// What tells one focus position from another: the focused element, what it says, and where it is. A carousel that
  /// keeps the focused cell in one place changes only the cell's identifier and label.
  struct Position: Hashable {
    var path: [Int]
    var identifier: String
    var label: String
    var frame: [Int]

    init?(_ root: RunnerElementNode) {
      guard let focused = RunnerFocus.focused(in: root) else { return nil }
      path = focused.path
      identifier = focused.node.identifier
      label = focused.node.label
      let rect = focused.node.frame
      frame = [rect.origin.x, rect.origin.y, rect.width, rect.height].map { $0.isFinite ? Int($0.rounded()) : 0 }
    }
  }

  /// Moves the focus to the element `request` picks. `snapshot` reads the app's tree again, `press` presses a remote
  /// button and returns when it is done, `pause` waits (running the run loop), and `now` is monotonic seconds.
  /// Throws `RunnerElementLookupFailure` when no element can be picked, and `Unreachable` when the focus can't get there.
  static func navigate(
    _ request: Request,
    screen: CGRect?,
    now: () -> TimeInterval,
    pause: (TimeInterval) -> Void,
    snapshot: () throws -> RunnerElementNode,
    press: (RunnerButton) throws -> Void
  ) throws -> Outcome {
    var presses = 0
    var root = try snapshot()

    // An app just brought to the front has no focus for a moment. The wait for the element starts after it.
    let focusDeadline = now() + max(request.timeout, focusWait)
    while focused(in: root) == nil, now() < focusDeadline {
      pause(settlePoll)
      root = try snapshot()
    }
    let deadline = now() + request.timeout

    /// Presses `button` and waits up to `settleLimit` for the focus to leave `before`.
    func pressAndSettle(_ button: RunnerButton, from before: Position?) throws -> Bool {
      try press(button)
      presses += 1
      let limit = now() + settleLimit
      repeat {
        pause(settlePoll)
        root = try snapshot()
        if Position(root) != before { return true }
      } while now() < limit
      return false
    }

    // The element to go to: wait for it, or with a direction, press that way until it is in the tree.
    func resolve() throws -> RunnerElementMatch {
      while true {
        try request.selector.checkPatternTime(in: root)
        switch Self.target(request.selector, in: root, screen: screen) {
        case .success(let match):
          return match
        case .failure(let failure) where failure.reason == .notFound && request.direction != nil:
          let before = Position(root)
          guard before != nil else { throw Unreachable(reason: .noFocus, presses: presses) }
          guard presses < request.maxPresses else {
            throw Unreachable(reason: .maxPresses, presses: presses, focused: focused(in: root))
          }
          // An unmoved focus is the end of the list: the element is not there.
          guard try pressAndSettle(request.direction!.button, from: before) else { throw failure }
        case .failure(let failure) where failure.isRetryable && now() < deadline:
          pause(RunnerElementLookup.pollInterval)
          root = try snapshot()
        case .failure(let failure):
          throw failure
        }
      }
    }
    var target = try resolve()

    var visits: [Position: Int] = [:]
    while let focused = focused(in: root), let position = Position(root) {
      if reached(focused: focused.path, target: target.path) {
        if request.select {
          try press(.select)
        }
        return Outcome(presses: presses, element: target, focused: focused, select: request.select)
      }
      visits[position, default: 0] += 1
      guard visits[position]! < visitLimit else {
        throw Unreachable(reason: .blocked, presses: presses, focused: focused, element: target)
      }
      var moved = false
      for direction in directions(from: focused.node.frame, to: target.node.frame) {
        guard presses < request.maxPresses else {
          throw Unreachable(reason: .maxPresses, presses: presses, focused: focused, element: target)
        }
        if try pressAndSettle(direction.button, from: position) {
          moved = true
          break
        }
      }
      guard moved else {
        let reason: Unreachable.Reason = presses >= request.maxPresses ? .maxPresses : .blocked
        throw Unreachable(reason: reason, presses: presses, focused: focused, element: target)
      }
      // Scrolling moves the element too, and a lazily loaded list may have let it go: with a direction, look for it
      // that way again.
      switch Self.target(request.selector, in: root, screen: screen) {
      case .success(let match): target = match
      case .failure(let failure) where failure.reason == .notFound && request.direction != nil: target = try resolve()
      case .failure(let failure): throw failure
      }
    }
    throw Unreachable(reason: .noFocus, presses: presses, element: target)
  }
}
