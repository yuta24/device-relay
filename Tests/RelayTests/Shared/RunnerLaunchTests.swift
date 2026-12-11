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
      watch: RunnerLaunch.launchWatch(wasRunning: wasRunning),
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
    let opened = RunnerLaunch.exitedAfterOpenMessage(bundleID: "com.example", url: "myapp://item/42")
    #expect(opened.hasPrefix("com.example is not running"))
    #expect(opened.contains("myapp://item/42"))
    #expect(opened.contains("handled the URL"))
  }

  @Test func watchesTheAppsTheURLMayHaveGoneTo() {
    let home = "com.apple.springboard"
    func opened(_ bundleID: String?, before: String, arrived: String?) -> [String] {
      RunnerLaunch.openedApps(bundleID: bundleID, before: before, arrived: arrived)
    }
    // The app the request names, whether or not it came to the front.
    #expect(opened("com.example", before: home, arrived: nil) == ["com.example"])
    #expect(opened("com.example", before: "com.other", arrived: home) == ["com.example"])
    // Otherwise the app that came to the front, and the app that was in front.
    #expect(opened(nil, before: home, arrived: "com.apple.mobilesafari") == ["com.apple.mobilesafari"])
    #expect(opened(nil, before: "com.example", arrived: "com.apple.mobilesafari") == ["com.apple.mobilesafari", "com.example"])
    // The app in front opened it itself: nothing changed, or it died and left the home screen (or the TV app) in front.
    #expect(opened(nil, before: "com.example", arrived: nil) == ["com.example"])
    #expect(opened(nil, before: "com.example", arrived: home) == ["com.example"])
    #expect(opened(nil, before: "com.example", arrived: "com.apple.HeadBoard") == ["com.example"])
    #expect(opened(nil, before: "com.example", arrived: "com.apple.TVWatchList") == ["com.apple.TVWatchList", "com.example"])
    // From the home screen, with nothing coming to the front: nothing to watch.
    #expect(opened(nil, before: home, arrived: nil).isEmpty)
    #expect(opened(nil, before: "com.apple.PineBoard", arrived: "com.apple.HeadBoard").isEmpty)
  }

  @Test func watchesOnlyAnAppThatWasNotRunningOnLaunch() {
    #expect(RunnerLaunch.launchWatch(wasRunning: false) == RunnerLaunch.exitWatch)
    #expect(RunnerLaunch.launchWatch(wasRunning: true) == 0)
  }
}
