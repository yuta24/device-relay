import CoreGraphics
import Foundation
@testable import Relay
import Testing

struct RunnerFocusTests {
  private static func node(
    _ type: String, identifier: String = "", label: String = "", frame: CGRect, enabled: Bool = true,
    focus: Bool = false, children: [RunnerElementNode] = []
  ) -> RunnerElementNode {
    RunnerElementNode(
      type: type, identifier: identifier, label: label, value: nil, placeholder: nil, frame: frame,
      enabled: enabled, selected: false, hasFocus: focus, hasKeyboardFocus: nil, children: children
    )
  }

  private static let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

  /// A 2x2 grid of buttons, each holding a text with its label, like the TV host app: Alpha Bravo / Charlie Delta,
  /// a label that never takes the focus, and a disabled button. `focused` names the button with the focus.
  private static func grid(focused: String?) -> RunnerElementNode {
    let names = ["Alpha", "Bravo", "Charlie", "Delta"]
    let buttons = names.enumerated().map { index, name in
      let frame = CGRect(x: 500 + CGFloat(index % 2) * 500, y: 150 + CGFloat(index / 2) * 100, width: 400, height: 60)
      return node("button", identifier: "relay.\(name.lowercased())", label: name, frame: frame, focus: name == focused, children: [
        node("staticText", label: name, frame: frame.insetBy(dx: 150, dy: 10))
      ])
    }
    return node("application", frame: screen, children: [
      node("window", frame: screen, children: buttons + [
        node("staticText", identifier: "relay.status", label: "Ready", frame: CGRect(x: 500, y: 400, width: 900, height: 40)),
        node("button", identifier: "relay.off", label: "Off", frame: CGRect(x: 500, y: 500, width: 400, height: 60), enabled: false)
      ])
    ])
  }

  /// The focus engine of `grid`: arrows move between the four buttons and stop at the edges.
  private static func move(_ focused: String, _ button: RunnerButton) -> String {
    let layout = [["Alpha", "Bravo"], ["Charlie", "Delta"]]
    guard let row = layout.firstIndex(where: { $0.contains(focused) }), let column = layout[row].firstIndex(of: focused) else {
      return focused
    }
    switch button {
    case .up: return layout[max(row - 1, 0)][column]
    case .down: return layout[min(row + 1, 1)][column]
    case .left: return layout[row][max(column - 1, 0)]
    case .right: return layout[row][min(column + 1, 1)]
    default: return focused
    }
  }

  private struct Run {
    var outcome: Result<RunnerFocus.Outcome, Error>
    var pressed: [RunnerButton]
    var time: TimeInterval
  }

  /// Runs `navigate` on `grid` starting at `start`, with a clock that advances only by pauses.
  private func run(_ request: RunnerFocus.Request, start: String?, tree: ((String?) -> RunnerElementNode)? = nil,
                   engine: ((String, RunnerButton) -> String)? = nil) -> Run {
    var focused = start
    var pressed: [RunnerButton] = []
    var time: TimeInterval = 0
    let outcome = Result {
      try RunnerFocus.navigate(
        request, screen: Self.screen, now: { time }, pause: { time += $0 },
        snapshot: { (tree ?? Self.grid)(focused) },
        press: { button in
          pressed.append(button)
          if let current = focused { focused = (engine ?? Self.move)(current, button) }
        }
      )
    }
    return Run(outcome: outcome, pressed: pressed, time: time)
  }

  @Test func parsesTheRequest() throws {
    let request = try RunnerFocus.Request(json: [
      "element": ["identifier": "relay.delta"], "select": true, "direction": "right", "maxPresses": 50, "timeout": 2, "bundleId": "b"
    ])
    #expect(request == RunnerFocus.Request(selector: RunnerElementSelector(identifier: "relay.delta"), select: true,
                                           direction: .right, maxPresses: 50, timeout: 2, bundleID: "b"))
    // What relay sends parses back to the same request, without the defaults.
    #expect(try RunnerFocus.Request(json: request.json) == request)
    let plain = RunnerFocus.Request(selector: RunnerElementSelector(label: "Bravo"))
    #expect(plain.json.keys.sorted() == ["element"])
    for json: [String: Any] in [
      [:], ["element": [:]], ["element": ["label": "A"], "extra": 1], ["element": ["label": "A"], "select": 1],
      ["element": ["label": "A"], "direction": "forward"], ["element": ["label": "A"], "maxPresses": 0],
      ["element": ["label": "A"], "maxPresses": 101], ["element": ["label": "A"], "maxPresses": 1.5],
      ["element": ["label": "A"], "timeout": 11], ["element": ["label": "A"], "bundleId": ""],
      ["element": ["label": "A", "hittable": true]]
    ] {
      #expect(throws: RunnerFocus.Invalid.self, "\(json)") { try RunnerFocus.Request(json: json) }
    }
    // The answer allows every press its settling and the wait for the element.
    #expect(plain.answerTime == RunnerFocus.focusWait + 30 * (RunnerFocus.settleLimit + RunnerFocus.pressAllowance))
  }

  @Test func choosesArrowsTowardTheElement() {
    let a = CGRect(x: 0, y: 0, width: 100, height: 50)
    // Apart on one axis: that way, then the other by the centers.
    #expect(RunnerFocus.directions(from: a, to: a.offsetBy(dx: 200, dy: 0)) == [.right])
    #expect(RunnerFocus.directions(from: a, to: a.offsetBy(dx: -200, dy: 10)) == [.left, .down])
    #expect(RunnerFocus.directions(from: a, to: a.offsetBy(dx: 30, dy: -100)) == [.up, .right])
    // Apart on both: vertical first (rows of shelves).
    #expect(RunnerFocus.directions(from: a, to: a.offsetBy(dx: 200, dy: 100)) == [.down, .right])
    // Overlapping on both: the axis with the centers further apart first.
    #expect(RunnerFocus.directions(from: a, to: a.offsetBy(dx: 10, dy: -20)) == [.up, .right])
    #expect(RunnerFocus.directions(from: a, to: a).isEmpty)
  }

  @Test func aSelectorCanAskForTheFocus() throws {
    let selector = try RunnerElementSelector(json: ["hasFocus": true])
    #expect(selector == RunnerElementSelector(hasFocus: true))
    #expect(selector.json.keys.sorted() == ["hasFocus"])
    #expect(selector.allMatches(in: Self.grid(focused: "Delta")).map(\.node.identifier) == ["relay.delta"])
    #expect(selector.allMatches(in: Self.grid(focused: nil)).isEmpty)
    // false is the same as absent, so alone it selects nothing.
    #expect(throws: RunnerElementSelectorError.empty) { try RunnerElementSelector(json: ["hasFocus": false]) }
    #expect(throws: RunnerElementSelectorError.notABoolean("hasFocus")) { try RunnerElementSelector(json: ["hasFocus": 1]) }
    #expect(RunnerElementSelector(label: "A").json["hasFocus"] == nil)
  }

  @Test func findsTheFocusAndWhenItIsThere() {
    let tree = Self.grid(focused: "Charlie")
    let focused = RunnerFocus.focused(in: tree)
    #expect(focused?.node.identifier == "relay.charlie")
    #expect(RunnerFocus.focused(in: Self.grid(focused: nil)) == nil)
    // The element itself, its contents, or the control around it.
    #expect(RunnerFocus.reached(focused: [0, 2], target: [0, 2]))
    #expect(RunnerFocus.reached(focused: [0, 2], target: [0, 2, 0]))
    #expect(RunnerFocus.reached(focused: [0, 2, 0], target: [0, 2]))
    #expect(!RunnerFocus.reached(focused: [0, 2], target: [0, 3]))
  }

  @Test func aLabelOfAButtonAndItsTextIsTheButton() throws {
    let selector = RunnerElementSelector(label: "Bravo")
    #expect(selector.allMatches(in: Self.grid(focused: nil)).count == 2)
    let target = try RunnerFocus.target(selector, in: Self.grid(focused: nil), screen: Self.screen).get()
    #expect(target.node.type == "button")
    #expect(target.index == 0)
    // Still ambiguous across branches, and an index counts the outer matches only.
    let any = RunnerElementSelector(type: "button")
    guard case .failure(let failure) = RunnerFocus.target(any, in: Self.grid(focused: nil), screen: Self.screen) else {
      Issue.record("expected ambiguous"); return
    }
    #expect(failure.reason == .ambiguous)
    #expect(failure.count == 5)
    let last = RunnerElementSelector(labelMatch: try RunnerElementPattern("^(Alpha|Delta)$"), index: 1)
    #expect(try RunnerFocus.target(last, in: Self.grid(focused: nil), screen: Self.screen).get().node.identifier == "relay.delta")
    guard case .failure(let range) = RunnerFocus.target(RunnerElementSelector(label: "Alpha", index: 1), in: Self.grid(focused: nil),
                                                        screen: Self.screen) else { Issue.record("expected out of range"); return }
    #expect(range.reason == .indexOutOfRange)
    let empty = Self.node("application", frame: Self.screen, children: [Self.node("button", label: "Zero", frame: .zero)])
    guard case .failure(let zero) = RunnerFocus.target(RunnerElementSelector(label: "Zero"), in: empty, screen: Self.screen) else {
      Issue.record("expected empty frame"); return
    }
    #expect(zero.reason == .emptyFrame)
    guard case .failure(let disabled) = RunnerFocus.target(RunnerElementSelector(identifier: "relay.off"), in: Self.grid(focused: nil),
                                                           screen: Self.screen) else { Issue.record("expected disabled"); return }
    #expect(disabled.reason == .disabled)
  }

  @Test func movesTheFocusAndSelects() throws {
    let request = RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta"), select: true)
    let result = run(request, start: "Alpha")
    let outcome = try result.outcome.get()
    #expect(outcome.presses == 2)
    #expect(outcome.focused.node.identifier == "relay.delta")
    #expect(result.pressed == [.down, .right, .select])
    let json = outcome.json(bundleID: "b")
    #expect(json["presses"] as? Int == 2 && json["select"] as? Bool == true && json["bundleId"] as? String == "b")
    // Already there: nothing is pressed.
    let still = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Alpha")), start: "Alpha")
    #expect(try still.outcome.get().presses == 0)
    #expect(still.pressed.isEmpty)
  }

  @Test func triesTheOtherArrowWhenOneIsBlocked() throws {
    // The engine moves only horizontally on the top row, so down from Alpha does nothing at first.
    var blockedOnce = true
    let result = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta")), start: "Alpha", engine: { focused, button in
      if focused == "Alpha", button == .down, blockedOnce {
        blockedOnce = false
        return focused
      }
      return Self.move(focused, button)
    })
    #expect(try result.outcome.get().presses == 3)
    #expect(result.pressed == [.down, .right, .down])
  }

  @Test func reportsWhyTheFocusCannotGetThere() throws {
    // A label never takes the focus: the arrows toward it stop moving.
    let label = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "relay.status")), start: "Alpha")
    guard case .failure(let error as RunnerFocus.Unreachable) = label.outcome else {
      Issue.record("expected unreachable, got \(label.outcome)"); return
    }
    #expect(error.reason == .blocked)
    #expect(error.focused?.node.identifier == "relay.charlie")
    #expect(error.element?.node.identifier == "relay.status")
    #expect(error.json["code"] as? String == "focus_unreachable")
    #expect(error.json["presses"] as? Int == error.presses)

    let none = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta")), start: nil)
    guard case .failure(let noFocus as RunnerFocus.Unreachable) = none.outcome else { Issue.record("expected noFocus"); return }
    #expect(noFocus.reason == .noFocus)
    #expect(noFocus.json["focused"] is NSNull)
    #expect(none.time >= RunnerFocus.focusWait)

    // An app just launched places its focus a moment later: wait for it.
    var looks = 0
    let late = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta")), start: "Alpha", tree: { focused in
      looks += 1
      return Self.grid(focused: looks < 4 ? nil : focused)
    })
    #expect(try late.outcome.get().focused.node.label == "Delta")

    // The wait for the element starts once the focus is there: a focus at 1.4 s and the element at 1.8 s, timeout 1.5.
    let clock = Locked<TimeInterval>(0)
    let slow = try RunnerFocus.navigate(
      RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta"), timeout: 1.5), screen: Self.screen,
      now: { clock.withLock { $0 } }, pause: { step in clock.withLock { $0 += step } },
      snapshot: {
        let time = clock.withLock { $0 }
        let tree = Self.grid(focused: time < 1.4 ? nil : "Delta")
        return time < 1.8 ? Self.node("application", frame: Self.screen, children: [Self.node("window", frame: Self.screen)]) : tree
      },
      press: { _ in }
    )
    #expect(slow.element.node.label == "Delta")

    let short = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta"), maxPresses: 1), start: "Alpha")
    guard case .failure(let limit as RunnerFocus.Unreachable) = short.outcome else { Issue.record("expected maxPresses"); return }
    #expect(limit.reason == .maxPresses)
    #expect(short.pressed.count == 1)
  }

  @Test func aFocusThatNeverMovesIsBlockedAndTheMessagesSaySo() {
    let result = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta")), start: "Alpha", engine: { focused, _ in focused })
    guard case .failure(let error as RunnerFocus.Unreachable) = result.outcome else { Issue.record("expected blocked"); return }
    #expect(error.reason == .blocked)
    // Both arrows toward Delta were tried once, each for the whole settling time.
    #expect(result.pressed == [.down, .right])
    #expect(result.time >= 2 * RunnerFocus.settleLimit)
    // The last press used up the presses: that is what stopped it.
    let last = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta"), maxPresses: 2), start: "Alpha",
                   engine: { focused, _ in focused })
    guard case .failure(let limit as RunnerFocus.Unreachable) = last.outcome else { Issue.record("expected maxPresses"); return }
    #expect(limit.reason == .maxPresses)
    // The focus lost after a press.
    var lost = false
    let gone = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta")), start: "Alpha",
                   tree: { focused in Self.grid(focused: lost ? nil : focused) }, engine: { focused, button in
                     lost = true
                     return Self.move(focused, button)
                   })
    guard case .failure(let noFocus as RunnerFocus.Unreachable) = gone.outcome else { Issue.record("expected noFocus"); return }
    #expect(noFocus.reason == .noFocus)
    for reason in [RunnerFocus.Unreachable.Reason.noFocus, .blocked, .maxPresses] {
      #expect(!RunnerFocus.Unreachable(reason: reason, presses: 3).message.isEmpty)
    }
    #expect(RunnerError.focusUnreachable(error).status == 422)
    #expect(RunnerError.focusUnreachable(error).code == .focusUnreachable)
    #expect(RunnerError.focusUnreachable(error).description == error.message)
    #expect(RunnerError.focusUnreachable(error).json["reason"] as? String == "blocked")
  }

  @Test func aLoopIsBlocked() {
    // An engine that bounces between two buttons whatever is pressed.
    let result = run(RunnerFocus.Request(selector: RunnerElementSelector(label: "Delta"), maxPresses: 100), start: "Alpha", engine: { focused, _ in
      focused == "Alpha" ? "Bravo" : "Alpha"
    })
    guard case .failure(let error as RunnerFocus.Unreachable) = result.outcome else { Issue.record("expected blocked"); return }
    #expect(error.reason == .blocked)
    #expect(result.pressed.count < 10)
  }

  @Test func searchesInADirectionForAnElementNotInTheTree() throws {
    // A row of 10 items of which the three around the focus are in the tree, as a lazily loaded list.
    func row(_ focused: String?) -> RunnerElementNode {
      let index = Int(focused?.dropFirst(5) ?? "0") ?? 0
      let items = (max(index - 1, 0) ... min(index + 1, 9)).map { item in
        Self.node("cell", identifier: "item.\(item)", label: "Item \(item)",
                  frame: CGRect(x: 600 + CGFloat(item - index) * 300, y: 500, width: 260, height: 140), focus: item == index)
      }
      return Self.node("application", frame: Self.screen, children: items)
    }
    func engine(_ focused: String, _ button: RunnerButton) -> String {
      let index = Int(focused.dropFirst(5))!
      switch button {
      case .right: return "Item \(min(index + 1, 9))"
      case .left: return "Item \(max(index - 1, 0))"
      default: return focused
      }
    }
    let found = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "item.6"), direction: .right), start: "Item 0",
                    tree: row, engine: engine)
    // Five presses bring item 6 into the tree, one more onto it.
    #expect(try found.outcome.get().presses == 6)
    #expect(found.pressed == Array(repeating: .right, count: 6))

    // Past the end the focus stops moving: not found.
    let missing = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "item.42"), direction: .right), start: "Item 7",
                      tree: row, engine: engine)
    guard case .failure(let failure as RunnerElementLookupFailure) = missing.outcome else { Issue.record("expected not found"); return }
    #expect(failure.reason == .notFound)
    #expect(missing.pressed.count == 3)

    // Without a direction it fails at once, after the timeout.
    let wait = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "item.6"), timeout: 1), start: "Item 0",
                   tree: row, engine: engine)
    #expect(wait.pressed.isEmpty)
    #expect(wait.time >= 1)
    guard case .failure(let late as RunnerElementLookupFailure) = wait.outcome else { Issue.record("expected not found"); return }
    #expect(late.reason == .notFound)

    // Out of presses before the element appears: maxPresses, with no element.
    let short = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "item.6"), direction: .right, maxPresses: 3),
                    start: "Item 0", tree: row, engine: engine)
    guard case .failure(let limit as RunnerFocus.Unreachable) = short.outcome else { Issue.record("expected maxPresses"); return }
    #expect(limit.reason == .maxPresses)
    #expect(limit.presses == 3)
    #expect(limit.element == nil)
    #expect(limit.focused?.node.label == "Item 3")
    #expect(limit.message == "the element did not appear in 3 presses")
  }

  @Test func looksAgainInTheDirectionWhenTheListLetsTheElementGo() throws {
    // Items 0-9 with two on each side of the focus in the tree; on the first look after leaving item 0, item 2 is gone.
    var dropped = false
    func row(_ focused: String?) -> RunnerElementNode {
      let index = Int(focused?.dropFirst(5) ?? "0") ?? 0
      let drop = index == 1 && !dropped
      if drop { dropped = true }
      let items = (max(index - 2, 0) ... min(index + 2, 9)).filter { !(drop && $0 == 2) }.map { item in
        Self.node("cell", identifier: "item.\(item)", label: "Item \(item)",
                  frame: CGRect(x: 600 + CGFloat(item - index) * 300, y: 500, width: 260, height: 140), focus: item == index)
      }
      return Self.node("application", frame: Self.screen, children: items)
    }
    func engine(_ focused: String, _ button: RunnerButton) -> String {
      let index = Int(focused.dropFirst(5))!
      return button == .right ? "Item \(min(index + 1, 9))" : focused
    }
    let found = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "item.2"), direction: .right), start: "Item 0",
                    tree: row, engine: engine)
    #expect(try found.outcome.get().presses == 2)
    #expect(try found.outcome.get().focused.node.label == "Item 2")

    // Without a direction the element is not found.
    dropped = false
    let lost = run(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "item.2")), start: "Item 0", tree: row, engine: engine)
    guard case .failure(let failure as RunnerElementLookupFailure) = lost.outcome else { Issue.record("expected not found"); return }
    #expect(failure.reason == .notFound)
  }
}
