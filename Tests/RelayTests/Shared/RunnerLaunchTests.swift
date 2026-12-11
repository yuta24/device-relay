import Foundation
@testable import Relay
import Testing

struct RunnerLaunchTests {
  /// A clock that `pause` moves forward.
  private final class Clock {
    var time: TimeInterval = 100
    var reads = 0
    var pauses: [TimeInterval] = []
  }

  /// An app that stops running `exitAt` seconds after the watch starts (never when nil).
  private func exited(exitAt: TimeInterval?, wasRunning: Bool = false, clock: Clock = Clock()) -> Bool {
    let start = clock.time
    return RunnerLaunch.exited(
      wasRunning: wasRunning,
      isRunning: {
        clock.reads += 1
        return exitAt.map { clock.time - start < $0 } ?? true
      },
      now: { clock.time },
      pause: {
        clock.pauses.append($0)
        clock.time += $0
      }
    )
  }

  @Test func reportsAnAppThatIsNotRunningOnceActivateReturns() {
    let clock = Clock()
    #expect(exited(exitAt: 0, clock: clock))
    #expect(clock.reads == 1)
    #expect(clock.pauses.isEmpty)
  }

  @Test func reportsAnAppThatStopsWhileItIsWatched() {
    let clock = Clock()
    #expect(exited(exitAt: 0.45, clock: clock))
    // Seen at the first read after it stopped.
    #expect(abs(clock.time - 100 - 0.5) < 0.0001)
  }

  @Test func passesAnAppThatKeepsRunningAfterTheWholeWatch() {
    let clock = Clock()
    #expect(!exited(exitAt: nil, clock: clock))
    #expect(abs(clock.pauses.reduce(0, +) - RunnerLaunch.exitWatch) < 0.0001)
    #expect(clock.pauses.allSatisfy { $0 <= RunnerLaunch.exitPoll })
    // It reads the state once more at the end of the watch.
    #expect(clock.reads == clock.pauses.count + 1)
  }

  @Test func missesACrashAfterTheWatch() {
    #expect(!exited(exitAt: RunnerLaunch.exitWatch + 0.5))
  }

  @Test func readsAnAppThatWasRunningOnlyOnce() {
    let clock = Clock()
    #expect(!exited(exitAt: 0.3, wasRunning: true, clock: clock))
    #expect(clock.reads == 1)
    #expect(clock.pauses.isEmpty)
    #expect(exited(exitAt: 0, wasRunning: true))
  }

  @Test func namesTheApp() {
    let message = RunnerLaunch.exitedMessage(bundleID: "com.example")
    #expect(message.hasPrefix("com.example is not running"))
    #expect(message.contains("crashed"))
  }
}
