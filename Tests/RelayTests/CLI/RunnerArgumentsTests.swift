import Foundation
@testable import Relay
import Testing

struct RunnerArgumentsTests {
  private func operation(_ arguments: [String]) throws -> RunnerOperation {
    guard case .runner(let options) = try Arguments.parse(arguments) else {
      Issue.record("not a runner command: \(arguments)")
      return .ping
    }
    return options.operation
  }

  @Test func dragAcceptsIndependentSelectorsAndPoints() throws {
    let operation = try operation(["drag", "--from-id", "row", "--from-index", "1", "--from-onscreen",
                                   "--to-label-match", "^Bin", "--to-type", "button", "--to-hittable",
                                   "--timeout", "4", "--hold", "1", "--duration", "2", "--end-hold", "0.5",
                                   "--bundle-id", "host", "--mode", "xcui"])
    guard case .drag(let drag) = operation else { Issue.record("expected a drag"); return }
    #expect(operation.waitTime == 7.5 + RunnerAdjusting.idleWait)
    #expect(operation.request.path == "/drag")
    let body = try #require(operation.request.body)
    #expect(try RunnerDrag(json: body) == drag)
    #expect(drag.from == .element(RunnerElementSelector(identifier: "row", index: 1, visibility: .onscreen)))
    let target = try RunnerElementSelector(json: ["type": "button", "labelMatch": "^Bin", "hittable": true])
    #expect(drag.to == .element(target))
    #expect(drag.bundleID == "host")
    #expect(drag.mode == "xcui")
    #expect(drag.timing.arrival == 3)
    #expect(drag.timing.lift == 3.5)
  }

  @Test func dragAllowsForIdleWaitsUnlessPrivateIsForced() throws {
    let args = ["drag", "--from-id", "item", "--to", "10,50", "--timeout", "2"]
    let direct = try operation(args + ["--mode", "private"])
    #expect(direct.waitTime == 4.8)
    #expect(try operation(args).waitTime == direct.waitTime + RunnerAdjusting.idleWait)
    #expect(try operation(args + ["--mode", "xcui"]).waitTime == direct.waitTime + RunnerAdjusting.idleWait)
  }

  @Test func dragHelpAndErrorsUseTheEndOptions() {
    let help = Arguments.usage(for: "drag")
    #expect(help.contains("--from-id"))
    #expect(help.contains("--to-hittable"))
    #expect(!help.contains("--scroll"))
    #expect(!help.contains(" --id "))
    for option in ["--from", "--to"] {
      let other = option == "--from" ? "--to" : "--from"
      do {
        _ = try operation(["drag", option + "-onscreen", other, "2,3"])
        Issue.record("accepted a visibility flag alone")
      } catch {
        let text = String(describing: error)
        #expect(text.contains(option + "-id"))
        #expect(text.contains(option + "-onscreen"))
        #expect(!text.contains(" --id"))
      }
    }
  }

  @Test func dragRejectsIncompleteOrConflictingEnds() throws {
    for args in [[], ["--from", "1,2,3"], ["--from", "1,nan"], ["--from", "1,2", "--from-id", "a"],
                 ["--from-index", "0"], ["--from-label-match", "["], ["--from", "1,2", "--scroll", "up"],
                 ["--from", "1,2", "--duration", "0"], ["--from", "1,2", "--end-hold", "-1"]] {
      #expect(throws: ArgumentError.self) { try operation(["drag", "--to-id", "b"] + args) }
    }
  }

  @Test func dragErrorsUseCommandLineNames() {
    let wrong: [([String], String)] = [
      (["drag", "--from-id", "a", "--from-onscreen=false", "--to", "1,2"],
       "--from-onscreen does not take a value (got --from-onscreen=false)"),
      (["drag", "--from", "1,2", "--to-id", "b", "--to-hittable=1"], "--to-hittable does not take a value (got --to-hittable=1)"),
      (["drag", "--from", "-10,20", "--to", "1,2"], "--from requires x,y of 0 or more"),
      (["drag", "--from", "1,2", "--to", "3,4", "--timeout", "3"],
       "--timeout and --bundle-id need an element end, not two x,y points"),
      (["drag", "--from", "1,2", "--to", "3,4", "--end-hold", "1e300"], "--hold, --duration, and --end-hold are too long together")
    ]
    for (arguments, message) in wrong {
      let error = #expect(throws: ArgumentError.self, "\(arguments)") { try Arguments.parse(arguments) }
      #expect(error?.description == message, "\(arguments)")
    }
  }

  @Test func parsesCommandsWithoutArguments() throws {
    #expect(try operation(["ping"]) == .ping)
    #expect(try operation(["health"]) == .health)
    #expect(try operation(["foreground"]) == .foreground)
    #expect(try operation(["shutdown"]) == .shutdown)
    #expect(throws: ArgumentError.self) { try Arguments.parse(["health", "extra"]) }
  }

  @Test func parsesRunnerPathAnywhere() throws {
    #expect(try Arguments.parse(["health", "--runner", "a.json"])
      == .runner(RunnerControlOptions(operation: .health, runnerPath: "a.json")))
    #expect(try Arguments.parse(["launch", "--runner", "a.json", "com.example"])
      == .runner(RunnerControlOptions(operation: .launch(bundleID: "com.example"), runnerPath: "a.json")))
  }

  @Test func parsesScreenshotFormats() throws {
    #expect(try operation(["screenshot"]) == .screenshot(RunnerScreenshot()))
    #expect(try operation(["screenshot", "-o", "shot.png"]) == .screenshot(RunnerScreenshot(output: "shot.png")))
    #expect(try operation(["screenshot", "--output", "shot.JPG"]) == .screenshot(RunnerScreenshot(format: "jpeg", output: "shot.JPG")))
    #expect(try operation(["screenshot", "--quality", "0.5"]) == .screenshot(RunnerScreenshot(format: "jpeg", quality: 0.5)))
    #expect(try operation(["screenshot", "--format", "jpeg", "-o", "-"]) == .screenshot(RunnerScreenshot(format: "jpeg", output: "-")))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["screenshot", "--format", "png", "--quality", "0.5"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["screenshot", "--quality", "2"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["screenshot", "--format", "gif"]) }
  }

  @Test func parsesScreenshotSize() throws {
    #expect(try operation(["screenshot", "--max-size", "1024"]) == .screenshot(RunnerScreenshot(maxSize: 1024)))
    #expect(try operation(["screenshot", "--scale", "1"]) == .screenshot(RunnerScreenshot(scale: 1)))
    #expect(try operation(["screenshot", "--max-size", "1024", "--scale", "1", "-o", "a.jpg"])
      == .screenshot(RunnerScreenshot(format: "jpeg", maxSize: 1024, scale: 1, output: "a.jpg")))
    for invalid in [["--max-size", "15"], ["--max-size", "1.5"], ["--max-size", "abc"], ["--scale", "0"],
                    ["--scale", "0.09"], ["--scale", "11"], ["--scale", "nan"], ["--max-size", "1024", "--max-size", "512"]] {
      #expect(throws: ArgumentError.self, "\(invalid)") { try Arguments.parse(["screenshot"] + invalid) }
    }
  }

  @Test func parsesSource() throws {
    #expect(try operation(["source"]) == .source(format: nil, maxDepth: nil, filter: nil, bundleID: nil))
    #expect(try operation(["source", "--format", "text", "--max-depth", "3", "--bundle-id", "com.apple.Preferences"])
      == .source(format: "text", maxDepth: 3, filter: nil, bundleID: "com.apple.Preferences"))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["source", "--max-depth", "-1"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["source", "--bundle-id", ""]) }
  }

  @Test func parsesSourceFilterAndCompactFormat() throws {
    #expect(try operation(["source", "--filter", "interactive"])
      == .source(format: nil, maxDepth: nil, filter: "interactive", bundleID: nil))
    #expect(try operation(["source", "--format", "compact", "--filter", "interactive"])
      == .source(format: "compact", maxDepth: nil, filter: "interactive", bundleID: nil))
    #expect(try operation(["source", "--format", "compact"]) == .source(format: "compact", maxDepth: nil, filter: nil, bundleID: nil))
    // debugDescription can't be filtered.
    #expect(throws: ArgumentError.self) { try Arguments.parse(["source", "--format", "text", "--filter", "interactive"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["source", "--filter", "buttons"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["source", "--format", "xml"]) }
  }

  @Test func parsesFindSelector() throws {
    #expect(try operation(["find", "--type", "textField"])
      == .find(RunnerElementSelector(type: "textField"), limit: nil, timeout: nil, bundleID: nil))
    #expect(try operation(["find", "--label", "General", "--type", "button", "--index", "1", "--limit", "5", "--timeout", "2.5", "--bundle-id", "b"])
      == .find(RunnerElementSelector(label: "General", type: "button", index: 1), limit: 5, timeout: 2.5, bundleID: "b"))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--index", "0"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--type", "notAType"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--id", "a", "--limit", "101"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--id", "a", "--timeout", "11"]) }
    #expect(try operation(["find", "--id", "spinner", "--gone", "--timeout", "5", "--limit", "3"])
      == .find(RunnerElementSelector(identifier: "spinner"), limit: 3, timeout: 5, bundleID: nil, gone: true))
    // --index picks another element as the others go.
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--type", "cell", "--index", "1", "--gone"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--gone"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--id", "a", "--gone=true"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "--id", "a", "--gone"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--id", "a", "--id", "b"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["find", "--id", "a", "--duration", "1"]) }
  }

  @Test func parsesOnscreenAndHittable() throws {
    #expect(try operation(["find", "--type", "staticText", "--hittable"])
      == .find(RunnerElementSelector(type: "staticText", visibility: .hittable), limit: nil, timeout: nil, bundleID: nil))
    #expect(try operation(["find", "--label", "Page title", "--onscreen", "--index", "0"])
      == .find(RunnerElementSelector(label: "Page title", index: 0, visibility: .onscreen), limit: nil, timeout: nil, bundleID: nil))
    // --hittable is on the screen too; with --gone it waits for none to be reachable.
    #expect(try operation(["find", "--id", "a", "--onscreen", "--hittable", "--gone", "--timeout", "3"])
      == .find(RunnerElementSelector(identifier: "a", visibility: .hittable), limit: nil, timeout: 3, bundleID: nil, gone: true))
    #expect(try operation(["tap", "--label", "Play", "--hittable"])
      == .tap(RunnerTouch(target: .element(RunnerElementSelector(label: "Play", visibility: .hittable)))))
    #expect(try operation(["press", "--label", "Play", "--onscreen", "--duration", "1"])
      == .press(RunnerTouch(target: .element(RunnerElementSelector(label: "Play", visibility: .onscreen)), duration: 1)))
    #expect(try operation(["adjust", "--type", "slider", "--hittable", "--position", "0.5"])
      == .adjust(RunnerElementSelector(type: "slider", visibility: .hittable), .position(0.5), timeout: nil, bundleID: nil))
    let needsSelector = "--onscreen and --hittable narrow an element selector; give --id, --label, --type, --value, --label-match, or --value-match too"
    let wrong: [([String], String)] = [
      (["find", "--hittable"], needsSelector),
      (["find", "--onscreen", "--index", "0"], needsSelector),
      (["tap", "100", "200", "--hittable"], needsSelector),
      (["find", "--id", "a", "--hittable=true"], "--hittable does not take a value (got --hittable=true)"),
      (["swipe", "1", "2", "3", "4", "--onscreen"], "unknown option for swipe: --onscreen"),
      (["source", "--onscreen"], "unknown option for source: --onscreen")
    ]
    for (arguments, message) in wrong {
      let error = #expect(throws: ArgumentError.self, "\(arguments)") { try Arguments.parse(arguments) }
      #expect(error?.description == message, "\(arguments)")
    }
    for command in ["find", "tap", "press", "adjust"] {
      #expect(flattened(Arguments.usage(for: command)).contains("--hittable"), "\(command)")
    }
  }

  @Test func parsesTapByPointOrSelector() throws {
    #expect(try operation(["tap", "200", "120.5"]) == .tap(RunnerTouch(target: .point(RunnerPoint(x: 200, y: 120.5)))))
    #expect(try operation(["tap", "--id", "relay.input", "--mode", "xcui", "--timeout", "3"])
      == .tap(RunnerTouch(target: .element(RunnerElementSelector(identifier: "relay.input")), mode: "xcui", timeout: 3)))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "200"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "x", "y"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "1", "2", "--id", "a"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "1", "2", "--timeout", "1"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "1", "2", "--mode", "fast"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "1", "2", "--duration", "1"]) }
  }

  @Test func parsesTapCount() throws {
    #expect(try operation(["tap", "200", "120", "--count", "2"])
      == .tap(RunnerTouch(target: .point(RunnerPoint(x: 200, y: 120)), taps: 2)))
    #expect(try operation(["tap", "--id", "map", "--count=2", "--mode", "xcui", "--timeout", "3"])
      == .tap(RunnerTouch(target: .element(RunnerElementSelector(identifier: "map")), taps: 2, mode: "xcui", timeout: 3)))
    #expect(try operation(["tap", "1", "2", "--count", "1"]) == .tap(RunnerTouch(target: .point(RunnerPoint(x: 1, y: 2)), taps: 1)))
    for count in ["0", "3", "1.5", "-1", "two"] {
      let error = #expect(throws: ArgumentError.self, "\(count)") { try Arguments.parse(["tap", "1", "2", "--count", count]) }
      #expect(error?.description == "--count requires 1 or 2 (2 is a double tap)", "\(count)")
    }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "1", "2", "--count", "2", "--count", "2"]) }
    // A long press is one touch.
    let press = #expect(throws: ArgumentError.self) { try Arguments.parse(["press", "1", "2", "--count", "2"]) }
    #expect(press?.description == "unknown option for press: --count")
    #expect(flattened(Arguments.usage(for: "tap")).contains("--count 2 double-taps"))
  }

  @Test func parsesAdjust() throws {
    #expect(try operation(["adjust", "--id", "volume", "--position", "0.5"])
      == .adjust(RunnerElementSelector(identifier: "volume"), .position(0.5), timeout: nil, bundleID: nil))
    #expect(try operation(["adjust", "--type", "pickerWheel", "--value", "June", "--picker-value", "March", "--timeout", "3",
                           "--bundle-id", "host"])
        == .adjust(RunnerElementSelector(type: "pickerWheel", value: "June"), .pickerValue("March"), timeout: 3, bundleID: "host"))
    #expect(try operation(["adjust", "--type=slider", "--index=1", "--position=1"])
      == .adjust(RunnerElementSelector(type: "slider", index: 1), .position(1), timeout: nil, bundleID: nil))
    // Text after -- is not the value of an option; a wheel's value that starts with - goes with =.
    #expect(try operation(["adjust", "--type", "pickerWheel", "--picker-value=-5"])
      == .adjust(RunnerElementSelector(type: "pickerWheel"), .pickerValue("-5"), timeout: nil, bundleID: nil))
    let wrong: [([String], String)] = [
      (["adjust", "--id", "a"], "adjust requires --position <0-1> (a slider) or --picker-value <value> (a picker wheel)"),
      (["adjust", "--id", "a", "--position", "0.5", "--picker-value", "x"], "adjust takes either --position or --picker-value, not both"),
      (["adjust", "--id", "a", "--position", "1.5"], "--position requires a number in 0...1 (0 is the left end)"),
      (["adjust", "--id", "a", "--position", "-0.1"], "--position requires a number in 0...1 (0 is the left end)"),
      (["adjust", "--position", "0.5"], "adjust requires an element selector (--id, --label, --type, --value, --label-match, or --value-match)"),
      (["adjust", "100", "200", "--position", "0.5"], "adjust takes an element selector, not arguments"),
      (["adjust", "--id", "a", "--position", "0.5", "--timeout", "11"], "--timeout requires seconds in 0...10"),
      (["adjust", "--id", "a", "--position", "0.5", "--mode", "xcui"], "unknown option for adjust: --mode")
    ]
    for (arguments, message) in wrong {
      let error = #expect(throws: ArgumentError.self, "\(arguments)") { try Arguments.parse(arguments) }
      #expect(error?.description == message, "\(arguments)")
    }
  }

  @Test func parsesPressDuration() throws {
    #expect(try operation(["press", "1", "2", "--duration", "1.5"])
      == .press(RunnerTouch(target: .point(RunnerPoint(x: 1, y: 2)), duration: 1.5)))
    #expect(try operation(["press", "--label", "History", "--bundle-id", "b"])
      == .press(RunnerTouch(target: .element(RunnerElementSelector(label: "History")), bundleID: "b")))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["press", "1", "2", "--duration", "0"]) }
  }

  @Test func parsesTapAndPressSettle() throws {
    let defaultSettle = RunnerStability.Options(duration: 0.5, timeout: 3)
    #expect(try operation(["tap", "--id", "save", "--settle"])
      == .tap(RunnerTouch(target: .element(RunnerElementSelector(identifier: "save")), settle: defaultSettle)))
    #expect(try operation(["tap", "10", "20", "--settle", "--settle-for", "0.3"])
      == .tap(RunnerTouch(target: .point(RunnerPoint(x: 10, y: 20)), settle: RunnerStability.Options(duration: 0.3, timeout: 3))))
    #expect(try operation(["press", "--id", "row3", "--settle", "--settle-for=0.3", "--duration", "1.5"])
      == .press(RunnerTouch(target: .element(RunnerElementSelector(identifier: "row3")), duration: 1.5,
                            settle: RunnerStability.Options(duration: 0.3, timeout: 3))))
    #expect(try operation(["press", "10", "20", "--settle"])
      == .press(RunnerTouch(target: .point(RunnerPoint(x: 10, y: 20)), settle: defaultSettle)))
    let wrong: [([String], String)] = [
      (["tap", "--id", "save", "--settle-for", "0.3"], "--settle-for requires --settle"),
      (["press", "10", "20", "--settle-for", "0.3"], "--settle-for requires --settle"),
      (["tap", "10", "20", "--settle", "--settle-for", "0.09"], "--settle-for requires seconds in 0.1...5"),
      (["tap", "10", "20", "--settle", "--settle-for", "5.1"], "--settle-for requires seconds in 0.1...5"),
      (["press", "10", "20", "--settle", "--settle-for", "0"], "--settle-for requires seconds in 0.1...5"),
      (["tap", "10", "20", "--settle", "--settle-for", "abc"], "--settle-for requires seconds in 0.1...5"),
      (["tap", "10", "20", "--settle=true"], "--settle does not take a value (got --settle=true)"),
      (["swipe", "1", "2", "3", "4", "--settle"], "unknown option for swipe: --settle"),
      (["pinch", "1", "2", "--scale", "2", "--settle"], "unknown option for pinch: --settle")
    ]
    for (arguments, message) in wrong {
      let error = #expect(throws: ArgumentError.self, "\(arguments)") { try Arguments.parse(arguments) }
      #expect(error?.description == message, "\(arguments)")
    }
    #expect(flattened(Arguments.usage(for: "tap")).contains("--settle-for"))
    #expect(flattened(Arguments.usage(for: "press")).contains("--settle-for"))
  }

  @Test func parsesSwipe() throws {
    #expect(try operation(["swipe", "200", "700", "200", "200", "--duration", "0.5", "--hold", "0", "--mode", "private"])
      == .swipe(from: RunnerPoint(x: 200, y: 700), to: RunnerPoint(x: 200, y: 200), duration: 0.5, hold: 0, mode: "private"))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["swipe", "1", "2", "3"]) }
  }

  @Test func parsesTypeClear() throws {
    #expect(try operation(["type", "--clear"]) == .type(text: nil, keys: [], bundleID: nil, clear: true))
    #expect(try operation(["type", "--clear", "new", "--key", "return"]) == .type(text: "new", keys: ["return"], bundleID: nil, clear: true))
    #expect(try operation(["type", "new", "--clear"]) == .type(text: "new", keys: [], bundleID: nil, clear: true))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["type", "--clear=yes"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["key", "delete", "--clear"]) }
    // Without --clear, there must still be something to type.
    #expect(throws: ArgumentError.self) { try Arguments.parse(["type"]) }
  }

  @Test func parsesTypeTextAndKeys() throws {
    #expect(try operation(["type", "hello world"]) == .type(text: "hello world", keys: [], bundleID: nil))
    #expect(try operation(["type", "example.com", "--key", "return", "--key", "Enter", "--bundle-id", "b"])
      == .type(text: "example.com", keys: ["return", "Enter"], bundleID: "b"))
    #expect(try operation(["type", "--key", "delete"]) == .type(text: nil, keys: ["delete"], bundleID: nil))
    // `--` lets text start with a dash; a negative number needs nothing.
    #expect(try operation(["type", "--", "--verbose"]) == .type(text: "--verbose", keys: [], bundleID: nil))
    #expect(try operation(["type", "-5"]) == .type(text: "-5", keys: [], bundleID: nil))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["type"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["type", ""]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["type", "a", "b"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["type", "a", "--key", "tab"]) }
  }

  @Test func readsTypeTextFromStandardInput() throws {
    func parse(_ arguments: [String], input: String) throws -> Command {
      try Arguments.parse(arguments, standardInput: { Data(input.utf8) })
    }
    func type(_ text: String?, keys: [String] = []) -> Command {
      .runner(RunnerControlOptions(operation: .type(text: text, keys: keys, bundleID: nil), runnerPath: nil))
    }
    #expect(try parse(["type", "--stdin"], input: "secret") == type("secret"))
    // Only one trailing line break is dropped.
    #expect(try parse(["type", "--stdin"], input: "secret\n") == type("secret"))
    #expect(try parse(["type", "--stdin"], input: "secret\r\n") == type("secret"))
    #expect(try parse(["type", "--stdin"], input: "two\nlines\n\n") == type("two\nlines\n"))
    #expect(try parse(["type", "--stdin"], input: " -x ") == type(" -x "))
    #expect(try parse(["type", "--key", "return", "--stdin"], input: "secret\n") == type("secret", keys: ["return"]))
    #expect(try parse(["type", "--stdin", "--key", "return"], input: "") == type(nil, keys: ["return"]))
    #expect(throws: ArgumentError.self) { try parse(["type", "--stdin"], input: "\n") }
    #expect(throws: ArgumentError.self) { try parse(["type", "--stdin", "text"], input: "secret") }
    #expect(throws: SetupError.self) { try Arguments.parse(["type", "--stdin"], standardInput: { Data([0xff, 0xfe]) }) }
    // Standard input is read only for --stdin, and --stdin is only a flag of type.
    #expect(try Arguments.parse(["type", "hello"], standardInput: { Issue.record("read stdin"); return Data() }) == type("hello"))
    #expect(throws: ArgumentError.self) { try parse(["key", "return", "--stdin"], input: "") }
  }

  @Test func parsesNamedArguments() throws {
    #expect(try operation(["key", "space"]) == .key("space", bundleID: nil))
    #expect(try operation(["button", "home"]) == .button("home"))
    #expect(try operation(["orientation", "landscapeLeft"]) == .orientation("landscapeLeft"))
    // The alias is resolved before sending, so the runner sees only its own four names.
    #expect(try operation(["orientation", "landscape"]) == .orientation("landscapeLeft"))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["orientation", "portraitUpsideDownish"]) }
    #expect(try operation(["launch", "com.apple.Preferences"]) == .launch(bundleID: "com.apple.Preferences"))
    #expect(try operation(["terminate", "com.apple.Preferences"]) == .terminate(bundleID: "com.apple.Preferences"))
    #expect(throws: ArgumentError.self) { try Arguments.parse(["key", "escape"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["button", "power"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["orientation", "upsideDown"]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["launch"]) }
  }

  @Test func parsesButtonCountAndDuration() throws {
    #expect(try operation(["button", "down", "--count", "5"]) == .button("down", count: 5))
    #expect(try operation(["button", "select", "--duration", "1.5"]) == .button("select", duration: 1.5))
    #expect(try operation(["button", "right", "--count=2", "--duration=0.05"]) == .button("right", count: 2, duration: 0.05))
    for arguments in [["button", "down", "--count", "0"], ["button", "down", "--count", "21"], ["button", "down", "--count", "1.5"],
                      ["button", "select", "--duration", "0"], ["button", "select", "--duration", "10.5"],
                      ["button", "select", "--duration", "x"]] {
      #expect(throws: ArgumentError.self, "\(arguments)") { try Arguments.parse(arguments) }
    }
  }

  @Test func parsesFocus() throws {
    #expect(try operation(["focus", "--id", "relay.delta"]) == .focus(RunnerFocus.Request(selector: RunnerElementSelector(identifier: "relay.delta"))))
    #expect(try operation(["focus", "--label", "Item 20", "--select", "--direction", "right", "--max-presses", "60", "--timeout", "2",
                           "--bundle-id", "b", "--onscreen", "--index", "1"])
        == .focus(RunnerFocus.Request(selector: RunnerElementSelector(label: "Item 20", index: 1, visibility: .onscreen), select: true,
                                      direction: .right, maxPresses: 60, timeout: 2, bundleID: "b")))
    for arguments in [["focus"], ["focus", "10", "20"], ["focus", "--id", "a", "--hittable"], ["focus", "--id", "a", "--direction", "next"],
                      ["focus", "--id", "a", "--max-presses", "0"], ["focus", "--id", "a", "--max-presses", "101"],
                      ["focus", "--id", "a", "--scroll", "down"], ["focus", "--id", "a", "--timeout", "11"]] {
      #expect(throws: ArgumentError.self, "\(arguments)") { try Arguments.parse(arguments) }
    }
  }

  @Test func findsTheFocusedElement() throws {
    #expect(try operation(["find", "--has-focus"]) == .find(RunnerElementSelector(hasFocus: true), limit: nil, timeout: nil, bundleID: nil))
    #expect(try operation(["find", "--type", "cell", "--has-focus", "--onscreen"])
      == .find(RunnerElementSelector(type: "cell", visibility: .onscreen, hasFocus: true), limit: nil, timeout: nil, bundleID: nil))
    // Only find takes it.
    #expect(throws: ArgumentError.self) { try Arguments.parse(["tap", "--id", "a", "--has-focus"]) }
  }

  @Test func remoteButtonsAreValidCLIArgumentsAndLimitedToTVOS() throws {
    for name in ["up", "down", "left", "right", "select", "menu", "playPause", "home"] {
      #expect(try operation(["button", name]) == .button(name))
      let button = try #require(RunnerButton(requestName: name))
      #expect(button.isSupported(television: true, simulator: true))
      #expect(button.isSupported(television: false, simulator: true) == (button == .home))
      #expect(button.isSupported(television: false, simulator: false) == (button == .home))
    }
    for (name, canonical) in [("volume-up", RunnerButton.volumeUp), ("volume-down", .volumeDown)] {
      #expect(RunnerButton(requestName: name) == canonical)
      #expect(canonical.isSupported(television: false, simulator: false))
      #expect(!canonical.isSupported(television: false, simulator: true))
      #expect(!canonical.isSupported(television: true, simulator: true))
    }
    #expect(RunnerButton(requestName: "power") == nil)
  }

  @Test func parsesOpen() throws {
    #expect(try operation(["open", "myapp://item/42?from=relay"]) == .open(url: "myapp://item/42?from=relay", bundleID: nil))
    #expect(try operation(["open", "https://example.com/a%20b", "--bundle-id", "com.example"])
      == .open(url: "https://example.com/a%20b", bundleID: "com.example"))
    // A URL is sent as written; one the runner would reject is a usage error before anything is sent.
    for bad in [["open"], ["open", "a", "b"], ["open", "example.com"], ["open", "https://example.com/a b"], ["open", "https://例え.jp/"]] {
      #expect(throws: ArgumentError.self, "\(bad)") { try Arguments.parse(bad) }
    }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["open", "myapp://x", "--bundle-id", ""]) }
    #expect(throws: ArgumentError.self) { try Arguments.parse(["open", "myapp://x", "--timeout", "1"]) }
    #expect(Arguments.usage(for: "open").contains("relay open <url> [--bundle-id <id>]"))
    #expect(try Scenario.action(["open", "myapp://item/1"]) == .runner(.open(url: "myapp://item/1", bundleID: nil)))
  }

  @Test func showsCommandHelp() throws {
    #expect(try Arguments.parse(["tap", "--help"]) == .commandHelp("tap"))
    #expect(try Arguments.parse(["screenshot", "-h"]) == .commandHelp("screenshot"))
    #expect(try Arguments.parse(["help", "find"]) == .commandHelp("find"))
    #expect(try Arguments.parse(["help", "start"]) == .commandHelp("start"))
    #expect(try Arguments.parse(["help", "bogus"]) == .help)
    #expect(Arguments.usage(for: "swipe").contains("relay swipe <x1> <y1> <x2> <y2>"))
    // Every runner command is in the overall usage, shutdown included (with a note pointing to relay stop).
    for name in Arguments.runnerUsages.keys {
      #expect(Arguments.usage.contains("relay \(name)"))
    }
    #expect(Arguments.listedRunnerCommands == Arguments.runnerCommandOrder)
    #expect(Set(Arguments.runnerCommandOrder) == Set(Arguments.runnerUsages.keys))
    // It still has its help, which says to use relay stop first.
    #expect(try Arguments.parse(["shutdown", "--help"]) == .commandHelp("shutdown"))
    #expect(Arguments.usage(for: "shutdown").contains("Normally use relay stop."))
  }

  @Test func parsesLabelAndValueMatch() throws {
    let remaining = try RunnerElementPattern(#"^Remaining \d+:\d{2}$"#)
    #expect(try operation(["tap", "--label-match", #"^Remaining \d+:\d{2}$"#])
      == .tap(RunnerTouch(target: .element(RunnerElementSelector(labelMatch: remaining)))))
    #expect(try operation(["find", "--value-match=^$", "--type", "textField", "--onscreen", "--index", "1", "--limit", "5"])
      == .find(RunnerElementSelector(type: "textField", valueMatch: try RunnerElementPattern("^$"), index: 1, visibility: .onscreen),
               limit: 5, timeout: nil, bundleID: nil))
    #expect(try operation(["press", "--label-match", "(?i)^play$", "--hittable", "--duration", "1"])
      == .press(RunnerTouch(target: .element(RunnerElementSelector(labelMatch: try RunnerElementPattern("(?i)^play$"), visibility: .hittable)),
                            duration: 1)))
    #expect(try operation(["adjust", "--value-match", "%$", "--position", "0.5"])
      == .adjust(RunnerElementSelector(valueMatch: try RunnerElementPattern("%$")), .position(0.5), timeout: nil, bundleID: nil))
    #expect(try operation(["find", "--label-match", "^Toast", "--gone", "--timeout", "3"])
      == .find(RunnerElementSelector(labelMatch: try RunnerElementPattern("^Toast")), limit: nil, timeout: 3, bundleID: nil, gone: true))
    // A pattern with = in it, written either way, is kept whole; one starting with - is a value too.
    #expect(try operation(["find", "--label-match", "(?=x)a=b"])
      == .find(RunnerElementSelector(labelMatch: try RunnerElementPattern("(?=x)a=b")), limit: nil, timeout: nil, bundleID: nil))
    #expect(try operation(["find", "--label-match=a=b"])
      == .find(RunnerElementSelector(labelMatch: try RunnerElementPattern("a=b")), limit: nil, timeout: nil, bundleID: nil))
    #expect(try operation(["find", "--value-match", "-1$"])
      == .find(RunnerElementSelector(valueMatch: try RunnerElementPattern("-1$")), limit: nil, timeout: nil, bundleID: nil))
    // An exact match on the other attribute is fine.
    #expect(try operation(["find", "--label", "Play", "--value-match", "on"])
      == .find(RunnerElementSelector(label: "Play", valueMatch: try RunnerElementPattern("on")), limit: nil, timeout: nil, bundleID: nil))
  }

  /// Usage errors (exit 2), found before anything is sent, in the words of the command line.
  @Test func rejectsBadLabelAndValueMatch() throws {
    let cases: [([String], String)] = [
      (["tap", "--label-match", "("], "--label-match: not a valid regular expression (ICU syntax, as NSRegularExpression)"),
      (["find", "--value-match", "[a"], "--value-match: not a valid regular expression (ICU syntax, as NSRegularExpression)"),
      (["find", "--label-match", String(repeating: "a", count: RunnerElementPattern.maxLength + 1)],
       "--label-match: the regular expression is longer than 1000 characters"),
      (["tap", "--label", "Play", "--label-match", "Play"],
       "--label and --label-match cannot be combined (--label matches exactly; write ^...$ in --label-match for that)"),
      (["find", "--value", "on", "--value-match", "on"],
       "--value and --value-match cannot be combined (--value matches exactly; write ^...$ in --value-match for that)"),
      (["find", "--label-match"], "--label-match requires a value"),
      (["find", "--label-match", ""], "--label-match requires a value"),
      // A value starting with -- reads as the next option, as for every other option.
      (["find", "--label-match", "--x"], "--label-match requires a value"),
      (["swipe", "--label-match", "a", "1", "2", "3", "4"], "unknown option for swipe: --label-match")
    ]
    func usageError(_ arguments: [String]) -> String? {
      do {
        _ = try Arguments.parse(arguments)
        return nil
      } catch {
        return (error as? ArgumentError)?.description
      }
    }
    for (arguments, message) in cases {
      #expect(usageError(arguments) == message, "\(arguments.prefix(3))")
    }
    #expect(usageError(["tap", "--label-match", "a", "10", "20"]) == "tap takes <x> <y> or an element selector, not both")
    #expect(usageError(["find", "--onscreen"])
      == "--onscreen and --hittable narrow an element selector; give --id, --label, --type, --value, --label-match, or --value-match too")
  }
}
