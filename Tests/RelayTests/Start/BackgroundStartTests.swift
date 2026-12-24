import Foundation
@testable import Relay
import Testing

// relay start --background, relay status, and relay stop. UDIDs and names are dummies.

struct BackgroundStartTests {
  @Test func readsProgressFromTheLog() {
    var progress = BackgroundStart.Progress()
    #expect(BackgroundStart.handle(line: "relay: building runner (log: /x/build.log)", progress: &progress) == "relay: building runner (log: /x/build.log)")
    #expect(!progress.launched)
    #expect(BackgroundStart.handle(line: "relay: launching runner on SIM (log: /x/runner.log)", progress: &progress) != nil)
    #expect(progress.launched)
    #expect(progress.udid == "SIM")
    // xcodebuild output and the Ctrl-C hint stay in the log.
    #expect(BackgroundStart.handle(line: "** TEST EXECUTE FAILED **", progress: &progress) == nil)
    #expect(BackgroundStart.handle(line: "relay: press Ctrl-C to stop the runner", progress: &progress) == nil)
    #expect(progress.readyURL == nil)
    #expect(BackgroundStart.handle(line: "ready: http://127.0.0.1:8100/", progress: &progress) == nil)
    #expect(progress.readyURL == "http://127.0.0.1:8100/")
  }

  @Test func namesTheDeviceOnlyFromItsOwnRunnerInfo() {
    let mine = RunnerInfo(url: "http://127.0.0.1:8100/", token: "t", udid: "SIM-A", name: "iPhone A", pid: 100)
    #expect(BackgroundStart.device(runnerInfo: mine, pid: 100, udid: "SIM-A") == "iPhone A (SIM-A)")
    // A start on another port in the same second wrote runner.json after this one.
    let other = RunnerInfo(url: "http://127.0.0.1:8101/", token: "u", udid: "SIM-B", name: "iPhone B", pid: 200)
    #expect(BackgroundStart.device(runnerInfo: other, pid: 100, udid: "SIM-A") == "SIM-A")
    #expect(BackgroundStart.device(runnerInfo: nil, pid: 100, udid: "SIM-A") == "SIM-A")
    #expect(BackgroundStart.device(runnerInfo: nil, pid: 100, udid: nil) == nil)
  }

  @Test func startsOnlyWhenNothingAnswersAtTheRunnerURL() throws {
    let existing = RunnerInfo(url: "http://127.0.0.1:8100/", token: "t", udid: "SIM", name: "iPhone 17 Pro")
    #expect(BackgroundStart.conflict(with: existing, port: 8100, ping: .unreachable("refused"), owner: nil) == nil)

    let alive = try #require(BackgroundStart.conflict(with: existing, port: 8100, ping: .alive(busy: false, busyForMs: nil), owner: 1234))
    #expect(alive.contains("already running at http://127.0.0.1:8100/ (iPhone 17 Pro, relay start pid 1234)"))
    #expect(alive.contains("relay stop"))
    #expect(alive.contains("--port"))

    // Another runner with another token on the same port.
    let unauthorized = try #require(BackgroundStart.conflict(with: existing, port: 8100, ping: .status(401), owner: nil))
    #expect(unauthorized.contains("401"))
    #expect(unauthorized.contains("another runner"))
    #expect(unauthorized.contains("relay stop"))
    #expect(unauthorized.contains("--port"))

    let other = try #require(BackgroundStart.conflict(with: existing, port: 8100, ping: .status(404), owner: nil))
    #expect(other.contains("HTTP 404"))
    #expect(other.contains("--port"))
  }

  @Test func startsOnAnotherPortWhateverAnswersAtTheRunnerURL() {
    let existing = RunnerInfo(url: "http://127.0.0.1:8100/", token: "t", udid: "SIM")
    for ping: RunnerPing in [.alive(busy: true, busyForMs: 10), .status(401), .status(404), .unreachable("refused")] {
      #expect(BackgroundStart.conflict(with: existing, port: 8101, ping: ping, owner: 1234) == nil)
    }
  }

  @Test func doesNotPingARunnerOnAnotherPort() {
    let existing = RunnerInfo(url: "http://127.0.0.1:8100/", token: "t", udid: "SIM")
    var pinged = false
    func ping() -> RunnerPing {
      pinged = true
      return .alive(busy: false, busyForMs: nil)
    }
    #expect(BackgroundStart.conflict(with: existing, port: 8101, ping: ping(), owner: nil) == nil)
    #expect(!pinged)
    #expect(BackgroundStart.conflict(with: existing, port: 8100, ping: ping(), owner: nil) != nil)
    #expect(pinged)
  }

  @Test func refusesWhenTheRunnerURLHasNoPort() {
    for url in ["http://127.0.0.1/", "not a url"] {
      let existing = RunnerInfo(url: url, token: "t", udid: "SIM")
      #expect(BackgroundStart.conflict(with: existing, port: 8101, ping: .status(401), owner: nil) != nil)
      #expect(BackgroundStart.conflict(with: existing, port: 8101, ping: .unreachable("refused"), owner: nil) == nil)
    }
  }

  @Test func statusHelpListsTheExitStatuses() {
    #expect(flattened(Arguments.usage).contains("4 if it answers 401"))
    #expect(flattened(Arguments.usage(for: "status")).contains("4 the token was rejected (401)"))
  }

  @Test func describesWaitStatus() {
    #expect(BackgroundStart.describe(0) == "status 0")
    #expect(BackgroundStart.describe(1 << 8) == "status 1")
    #expect(BackgroundStart.describe(65 << 8) == "status 65")
    #expect(BackgroundStart.describe(9) == "signal 9")
  }
}

// relay start --session, and what keeps several relay starts apart. UDIDs and names are dummies.

struct SessionConflictTests {
  private let existing = RunnerInfo(url: "http://127.0.0.1:8101/", token: "t", udid: "SIM", name: "iPhone 17")

  @Test func aRunnerThatStillAnswersIsAConflict() throws {
    let message = try #require(BackgroundStart.conflict(session: "a", with: existing, ping: .alive(busy: false, busyForMs: nil)))
    #expect(message.contains("relay stop --session a"))
    #expect(message.contains("iPhone 17"))
  }

  /// A port another session took since answers 401 to this token: that is not this session's runner.
  @Test func anythingElseIsNot() {
    for ping in [RunnerPing.status(401), .status(404), .unreachable("refused"), .refusedByOS("EPERM")] {
      #expect(BackgroundStart.conflict(session: "a", with: existing, ping: ping) == nil)
    }
  }
}

// The check every relay start makes once it holds its locks. UDIDs and names are dummies.

struct StartConflictTests {
  private let alive: (RunnerInfo) -> RunnerPing = { _ in .alive(busy: false, busyForMs: nil) }
  private let noOwner: (RunnerInfo) -> Int32? = { _ in nil }

  /// `relay start` killed with kill -9 leaves its runner and runner.json, and frees the port's lock.
  @Test func aRunnerLeftOnThePortStopsAStartWithoutASession() throws {
    let home = try temporaryDirectory()
    let options = StartOptions(port: 8310, portGiven: true)
    #expect(BackgroundStart.startConflict(options, home: home, ping: alive, owner: noOwner) == nil)

    try RunnerInfo(url: "http://127.0.0.1:8310/", token: "t", udid: "SIM", name: "iPhone 17").write(to: RunnerLocator.userURL(home: home))
    let message = try #require(BackgroundStart.startConflict(options, home: home, ping: alive, owner: noOwner))
    #expect(message.contains("already running at http://127.0.0.1:8310/ (iPhone 17)"))
    #expect(BackgroundStart.startConflict(options, home: home, ping: { _ in .unreachable("refused") }, owner: noOwner) == nil)
    #expect(BackgroundStart.startConflict(StartOptions(port: 8311, portGiven: true), home: home, ping: alive, owner: noOwner) == nil)
  }

  @Test func aSessionChecksOnlyItsOwnRunnerJSON() throws {
    let home = try temporaryDirectory()
    try RunnerInfo(url: "http://127.0.0.1:8310/", token: "t", udid: "SIM").write(to: RunnerLocator.userURL(home: home))
    let options = StartOptions(port: 8310, portGiven: true, session: "a")
    #expect(BackgroundStart.startConflict(options, home: home, ping: alive, owner: noOwner) == nil)

    try RunnerInfo(url: "http://127.0.0.1:8312/", token: "u", udid: "SIM-A", name: "iPhone A", session: "a")
      .write(to: RelaySession.infoURL(name: "a", home: home))
    let message = try #require(BackgroundStart.startConflict(options, home: home, ping: alive, owner: noOwner))
    #expect(message.contains("session a already has a runner at http://127.0.0.1:8312/"))
  }
}

struct BackgroundReadyTimeoutTests {
  /// The detached relay start gives up at --ready-timeout, before the waiting one's deadline (+ readyGrace).
  @Test func aDetachedStartThatTimedOutItselfIsATimeout() {
    var progress = BackgroundStart.Progress()
    _ = BackgroundStart.handle(line: "relay: launching runner on SIM (log: /x/runner.log)", progress: &progress)
    let line = "relay: \(RunnerLauncher.readyTimeoutMessage)5s; addresses reported: []"
    #expect(BackgroundStart.handle(line: line, progress: &progress) == line)
    #expect(progress.readyTimedOut)

    let timedOut = BackgroundStart.exitedBeforeReady(status: 3 << 8, progress: progress, readyTimeout: 5)
    #expect(timedOut.code == .unavailable)
    #expect(timedOut.reason.hasPrefix("the runner did not become ready within 5s of its launch"))
    // Killed after the line, or exit status 3 without it, is an exit before ready.
    #expect(BackgroundStart.exitedBeforeReady(status: 9, progress: progress, readyTimeout: 5).code == .failure)
    #expect(BackgroundStart.exitedBeforeReady(status: 3 << 8, progress: BackgroundStart.Progress(), readyTimeout: 5).code == .failure)
    let failed = BackgroundStart.exitedBeforeReady(status: 1 << 8, progress: BackgroundStart.Progress(), readyTimeout: 5)
    #expect(failed.code == .failure)
    #expect(failed.reason == "relay start exited (status 1) before the runner was ready")
  }
}
