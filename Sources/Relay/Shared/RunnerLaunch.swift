import Foundation

/// `/launch` and `/open` (`relay launch`, `relay open`): after the app comes to the front, the runner watches it for
/// a moment so an app that crashes or quits as it starts, or as it handles the URL, is an error, not `{"ok":true}`.
///
/// XCUI's `activate()` says nothing when the app's process dies: an app that crashed in
/// `application(_:didFinishLaunchingWithOptions:)`, or half a second after its scene connected, answered
/// `{"ok":true}` while SpringBoard was in front. On the iOS simulator `activate()` took about 1.7 s for a cold
/// start, and those apps were already not running when it returned.
///
/// Like `RunnerAuth.swift`, this file is compiled into both the `relay` CLI and the runner target so the
/// SwiftPM unit tests cover it.
enum RunnerLaunch {
  /// How long the runner watches an app it started after `activate()` returns. Every cold start waits this long,
  /// so it is short: it catches a crash in the app's launch code and in its first moments, not one that comes later
  /// (an app that crashed 2 s after its scene connected answered `{"ok":true}`). An app that was running already is
  /// read once, not watched: bringing it to the front took about 0.5 s, which the watch would triple.
  static let exitWatch: TimeInterval = 1
  /// How often the app's state is read while it is watched.
  static let exitPoll: TimeInterval = 0.1

  /// How long `/launch` watches the app: `exitWatch` for an app that was not running before `activate()`, none
  /// (one read) for one that was. `/open` always watches for `exitWatch`: the app handles the URL after it comes
  /// to the front, running or not (an app that crashed handling it answered `{"ok":true}` 0.2 to 0.5 s after the
  /// URL was sent, while it was still starting or already gone).
  static func launchWatch(wasRunning: Bool) -> TimeInterval {
    wasRunning ? 0 : exitWatch
  }

  /// Whether the app stopped running: read at once, then every `exitPoll` until `watch` has passed.
  /// `isRunning` reads the app's state; `pause` waits between reads.
  static func exited(watch: TimeInterval, isRunning: () -> Bool, now: () -> TimeInterval, pause: (TimeInterval) -> Void) -> Bool {
    let start = now()
    while true {
      if !isRunning() { return true }
      let elapsed = now() - start
      guard elapsed < watch else { return false }
      pause(min(exitPoll, watch - elapsed))
    }
  }

  /// The `error` of an `app_exited` answer to `/launch`.
  static func exitedMessage(bundleID: String) -> String {
    "\(bundleID) is not running after the launch: it crashed or quit as it started"
  }

  /// The `error` of an `app_exited` answer to `/open`.
  static func exitedAfterOpenMessage(bundleID: String, url: String) -> String {
    "\(bundleID) is not running after it was given \(url): it crashed or quit as it handled the URL"
  }

  /// The home screens, which are never watched: SpringBoard on iOS; on tvOS PineBoard, or HeadBoard, which the
  /// tvOS simulator brought to the front when an app died.
  static let homeScreens: Set<String> = ["com.apple.springboard", "com.apple.PineBoard", "com.apple.HeadBoard"]

  /// The apps `/open` watches: the one the request names; otherwise the one that came to the front and `before`, the
  /// app in front when the URL was sent. `before` opens a URL of its own without leaving the front, and when it dies
  /// doing so another app comes to the front: the home screen, or on an Apple TV the TV app (its Home button may
  /// open that). An app that dies before it comes to the front is not found: `before` is then another app, still
  /// running.
  static func openedApps(bundleID: String?, before: String, arrived: String?) -> [String] {
    if let bundleID { return [bundleID] }
    var apps: [String] = []
    for app in [arrived, before].compactMap(\.self) where !homeScreens.contains(app) && !apps.contains(app) {
      apps.append(app)
    }
    return apps
  }
}
