import Foundation

/// `/launch` (and `relay launch`): after the app comes to the front, the runner watches it for a moment so an app
/// that crashes or quits as it starts is an error, not `{"ok":true}`.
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

  /// Whether the app stopped running: read at once, then, for an app that was not running before `activate()`
  /// (`wasRunning` false), every `exitPoll` until `exitWatch` has passed. `isRunning` reads the app's state;
  /// `pause` waits between reads.
  static func exited(wasRunning: Bool, isRunning: () -> Bool, now: () -> TimeInterval, pause: (TimeInterval) -> Void) -> Bool {
    let watch = wasRunning ? 0 : exitWatch
    let start = now()
    while true {
      if !isRunning() { return true }
      let elapsed = now() - start
      guard elapsed < watch else { return false }
      pause(min(exitPoll, watch - elapsed))
    }
  }

  /// The `error` of an `app_exited` answer.
  static func exitedMessage(bundleID: String) -> String {
    "\(bundleID) is not running after the launch: it crashed or quit as it started"
  }
}
