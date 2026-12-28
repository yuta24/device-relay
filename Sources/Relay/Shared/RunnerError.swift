import Foundation

/// The stable, machine-readable `code` of every error the on-device runner answers with:
/// `{"ok":false,"code":"<code>","error":"<message for people>"}`.
///
/// The raw values are part of the HTTP API: never rename one. A code stands for what a client should do
/// next, not for every message, so several messages (and sometimes several statuses) share one. The
/// message in `error` stays as it was before codes existed. Like `RunnerAuth.swift`, this file is compiled
/// into both the `relay` CLI and the runner target so the SwiftPM unit tests cover it.
enum RunnerErrorCode: String, CaseIterable {
  /// 400: a body that is not a JSON object, a missing field, or a value of the wrong type or out of range.
  case invalidRequest = "invalid_request"
  /// 400: a point of `/tap`, `/press`, or `/swipe` is outside the screen in the displayed orientation.
  case pointOffscreen = "point_offscreen"
  /// 400 or 422: the touch path asked for (`mode`) or chosen can't be used or can't reach the target; nothing was sent.
  case touchModeUnavailable = "touch_mode_unavailable"
  /// 400 or 501: the HTTP request itself was rejected (request line, encoding, `Content-Length`, `Transfer-Encoding`).
  case httpMalformed = "http_malformed"
  /// 413 or 431: the body or the head is larger than the runner accepts.
  case requestTooLarge = "request_too_large"
  /// 401: no `Authorization: Bearer <token>`, or not the runner's token.
  case unauthorized
  /// 409: another command is running. Safe to retry.
  case busy
  /// 404: no such endpoint (a runner older than the client, if the endpoint is documented).
  case notFound = "not_found"
  /// 405: the endpoint exists but not with this method.
  case methodNotAllowed = "method_not_allowed"
  /// 422: the command or option isn't available on the runner's platform.
  case unsupportedOnPlatform = "unsupported_on_platform"
  /// 422: no element matches the selector (or its `index` is out of range). Waiting may help.
  case elementNotFound = "element_not_found"
  /// 422: more than one element matches and no `index` was given. Waiting won't help.
  case elementAmbiguous = "element_ambiguous"
  /// 422: the element has an empty frame, is outside the screen, or is disabled.
  case elementNotHittable = "element_not_hittable"
  /// 422: hit testing identified another control at the selected touch point; nothing was sent.
  case elementPointCovered = "element_point_covered"
  /// 422: a selector with `hittable` where what a touch reaches can't be told (an iPad window on part of the
  /// screen, more than one display, or no hit test in XCTest); nothing was looked up or sent.
  case hitTestUnavailable = "hit_test_unavailable"
  /// 422: `/type` or `/key` found no element with keyboard focus.
  case noKeyboardFocus = "no_keyboard_focus"
  /// 422: on a device with more than one display, the foreground app's display can't be told; nothing was sent.
  case displayUnknown = "display_unknown"
  /// 422: on iPad, where the app's window is on the screen can't be told; nothing was sent.
  case windowPositionUnknown = "window_position_unknown"
  /// 422: an element touch selected an element inside a view another process draws (the share sheet) whose
  /// frames can't be placed on the screen; nothing was sent.
  case remoteViewPositionUnknown = "remote_view_position_unknown"
  /// 422: SpringBoard (a system alert, Control Center, …) is in front of the app an element touch is for;
  /// nothing was sent.
  case coveredByOtherApp = "covered_by_other_app"
  /// 422 or 500: a synthesized touch failed or did not complete in time.
  case touchFailed = "touch_failed"
  /// 422 or 500: synthesized text failed or was not typed in time (some of it may have been typed).
  case typingFailed = "typing_failed"
  /// 422: `/type`'s `clear` left characters in the field with keyboard focus; nothing was typed.
  case clearFailed = "clear_failed"
  /// 422: `/open` was refused: no installed app handles the URL, or the app named could not open it.
  case openFailed = "open_failed"
  /// 422: `/launch` brought the app up, but it stopped running within a second (it crashed or quit as it started).
  case appExited = "app_exited"
  /// 422: no simulator hinge or required runtime API; nothing was sent.
  case hingeUnavailable = "hinge_unavailable"
  /// 422: angle confirmation or display settling timed out after sending.
  case hingeFailed = "hinge_failed"
  /// 422: `/adjust` selected an element that is not a slider (for `position`) or a picker wheel (for `pickerValue`);
  /// nothing was adjusted.
  case elementNotAdjustable = "element_not_adjustable"
  /// 422: after `/adjust`, the slider or picker wheel is not at what was asked for (XCUI failed, or the value read
  /// again differs); the answer has the value it shows.
  case adjustFailed = "adjust_failed"
  /// 422: `/focus` could not move the focus to the element (nothing has the focus, no arrow moves it closer, or it took
  /// too many presses); the answer says where the focus is.
  case focusUnreachable = "focus_unreachable"
  /// 422: XCUI reported a failure (a recorded test issue, a snapshot that failed).
  case xcuiFailed = "xcui_failed"
  /// 500: anything else that went wrong in the runner.
  case internalError = "internal_error"

  /// The error body without extra fields.
  func body(_ message: String) -> [String: Any] {
    ["ok": false, "code": rawValue, "error": message]
  }

  /// The code of an error body, or nil when there is none: a runner from before codes, a code this
  /// client doesn't know yet, or a body that isn't JSON.
  static func parse(body: Data) -> RunnerErrorCode? {
    guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
          let code = object["code"] as? String else { return nil }
    return RunnerErrorCode(rawValue: code)
  }
}

/// The errors a runner command throws; the runner answers each with `status` and `json`.
enum RunnerError: Error, CustomStringConvertible {
  indirect case dragEnd(String, RunnerError)
  case invalidJSON
  case missingField(String)
  case invalidField(String)
  /// A point outside the screen; the reason from `RunnerRequestValues.pointOutsideScreen`.
  case pointOffscreen(String)
  /// `mode: private` asked for where it can't be used (400, worded as an invalid `mode`).
  case touchModeRejected(String)
  /// The chosen touch path can't reach the target (422); nothing was sent.
  case touchUnreachable(String)
  case notFound
  case methodNotAllowed
  case unsupportedOnPlatform(String)
  case internalError(String)
  /// A synthesized touch that failed or timed out (422).
  case touchFailed(String)
  /// The synthesizer refused the touch before sending it (500, as before codes).
  case touchSynthesisError(String)
  /// Synthesized text that failed or timed out (422), or that the synthesizer refused to send (500).
  case typingFailed(String, status: Int)
  /// An XCUI failure that has no code of its own (422).
  case actionFailed(String)
  case noKeyboardFocus(bundleID: String)
  /// The app's display can't be told, or is gone (422).
  case displayUnknown(String)
  /// Where the app's window is can't be told, so an element's frame says nothing about the screen (422).
  case windowPositionUnknown(String)
  /// A `hittable` selector where hit testing can't answer (422).
  case hitTestUnavailable(String)
  /// Another app is in front of the app an element touch is for (422); nothing was sent.
  case coveredByOtherApp(RunnerCoverage.Covered)
  /// `/open` was refused (422).
  case openFailed(String)
  /// The app `/launch` brought up stopped running at once (422).
  case appExited(String)
  /// `/type`'s `clear` did not empty the field (422); nothing was typed.
  case clearFailed(RunnerClearing.NotCleared)
  /// A selector that didn't lead to one touchable element; answered with the failure's JSON.
  case elementNotResolved(RunnerElementLookupFailure)
  /// `/adjust` selected an element of another type (422); nothing was adjusted.
  case notAdjustable(String, element: RunnerElementMatch)
  /// `/adjust` did not reach its target (422); answered with what the element shows now.
  case adjustFailed(String, RunnerAdjusting.Outcome)
  /// `/focus` did not get the focus to the element (422); answered with where the focus is.
  case focusUnreachable(RunnerFocus.Unreachable)

  /// Only failures specific to the chosen point or selector identify an end of the drag.
  func atDragEnd(_ name: String) -> RunnerError {
    switch self {
    case .invalidField, .pointOffscreen, .elementNotResolved: return .dragEnd(name, self)
    default: return self
    }
  }

  var description: String {
    switch self {
    case .dragEnd(_, .pointOffscreen(let reason)): return "invalid field: \(reason)" // The reason names the end.
    case .dragEnd(let name, let failure): return "\(name): \(failure)"
    case .invalidJSON: return "request body must be a JSON object"
    case .missingField(let name): return "missing required field: \(name)"
    case .invalidField(let name), .pointOffscreen(let name), .touchModeRejected(let name): return "invalid field: \(name)"
    case .notFound: return "not found"
    case .unsupportedOnPlatform(let message): return message
    case .methodNotAllowed: return "method not allowed"
    case .internalError(let message), .touchFailed(let message), .touchSynthesisError(let message),
         .actionFailed(let message), .touchUnreachable(let message), .displayUnknown(let message),
         .windowPositionUnknown(let message), .typingFailed(let message, _), .openFailed(let message),
         .hitTestUnavailable(let message), .appExited(let message):
      return message
    case .noKeyboardFocus(let bundleID): return RunnerTyping.missingKeyboardFocusMessage(bundleID: bundleID)
    case .coveredByOtherApp(let covered): return covered.message
    case .elementNotResolved(let failure): return failure.message
    case .clearFailed(let failure): return failure.message
    case .notAdjustable(let message, _), .adjustFailed(let message, _): return message
    case .focusUnreachable(let failure): return failure.message
    }
  }

  var status: Int {
    switch self {
    case .dragEnd(_, let failure): return failure.status
    case .invalidJSON, .missingField, .invalidField, .pointOffscreen, .touchModeRejected: return 400
    case .notFound: return 404
    case .methodNotAllowed: return 405
    case .internalError, .touchSynthesisError: return 500
    case .typingFailed(_, let status): return status
    case .unsupportedOnPlatform, .touchFailed, .actionFailed, .touchUnreachable, .noKeyboardFocus, .displayUnknown, .windowPositionUnknown,
         .hitTestUnavailable, .coveredByOtherApp, .elementNotResolved, .openFailed, .clearFailed, .notAdjustable, .adjustFailed,
         .focusUnreachable, .appExited: return 422
    }
  }

  var code: RunnerErrorCode {
    switch self {
    case .dragEnd(_, let failure): return failure.code
    case .invalidJSON, .missingField, .invalidField: return .invalidRequest
    case .pointOffscreen: return .pointOffscreen
    case .touchModeRejected, .touchUnreachable: return .touchModeUnavailable
    case .notFound: return .notFound
    case .methodNotAllowed: return .methodNotAllowed
    case .unsupportedOnPlatform: return .unsupportedOnPlatform
    case .internalError: return .internalError
    case .touchFailed, .touchSynthesisError: return .touchFailed
    case .typingFailed: return .typingFailed
    case .actionFailed: return .xcuiFailed
    case .noKeyboardFocus: return .noKeyboardFocus
    case .displayUnknown: return .displayUnknown
    case .windowPositionUnknown: return .windowPositionUnknown
    case .hitTestUnavailable: return .hitTestUnavailable
    case .coveredByOtherApp: return .coveredByOtherApp
    case .openFailed: return .openFailed
    case .appExited: return .appExited
    case .clearFailed: return .clearFailed
    case .elementNotResolved(let failure): return failure.code
    case .notAdjustable: return .elementNotAdjustable
    case .adjustFailed: return .adjustFailed
    case .focusUnreachable: return .focusUnreachable
    }
  }

  /// The response body: `code` and `error`, plus `reason`, `count`, and `candidates` for an element lookup, and
  /// `bundleId`, `foreground`, and `alert` for a covered app, and `remaining` (a count of characters, never the
  /// text: it may be a password) for a field `clear` left, `element` for an element `/adjust` does not take, and
  /// `bundleId`, `element`, `value` (and `position`) for an adjust that missed.
  var json: [String: Any] {
    switch self {
    case .dragEnd(let name, let failure):
      var body = failure.json
      body["endpoint"] = name
      body["error"] = description
      return body
    case .elementNotResolved(let failure): return failure.json
    case .focusUnreachable(let failure): return failure.json
    case .coveredByOtherApp(let covered): return covered.json
    case .clearFailed(let failure):
      var body = code.body(description)
      body["remaining"] = failure.remaining
      return body
    case .notAdjustable(_, let element):
      var body = code.body(description)
      body["element"] = element.json
      return body
    case .adjustFailed(_, let outcome):
      return code.body(description).merging(outcome.json) { current, _ in current }
    default: return code.body(description)
    }
  }

  /// Appends "; nothing was sent" to errors thrown before sending input, preserving `code` and `status`.
  func notingNothingSent() -> RunnerError {
    func annotate(_ message: String) -> String {
      message.contains("nothing was sent") ? message : "\(message); nothing was sent"
    }
    switch self {
    case .displayUnknown(let message): return .displayUnknown(annotate(message))
    case .actionFailed(let message): return .actionFailed(annotate(message))
    case .internalError(let message): return .internalError(annotate(message))
    default: return self
    }
  }
}
