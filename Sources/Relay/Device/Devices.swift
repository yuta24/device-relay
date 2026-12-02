import Foundation

/// A physical device from `devicectl list devices` or a simulator from `simctl list devices`.
struct Device: Equatable {
  enum Kind: String, Codable {
    case device
    case simulator
  }

  enum Platform: String, CaseIterable, Sendable {
    case iOS
    case tvOS
  }

  var name: String
  var udid: String
  var kind: Kind
  var model: String?
  /// `iOS 26.7.1`.
  var os: String?
  /// Devices: devicectl's connection state (`connected`, `disconnected`, `unavailable`).
  /// Simulators: simctl's state, lowercased (`booted`, `shutdown`, ...).
  var state: String
  /// Devices: reachable from this Mac now. Simulators: the runtime is installed.
  var isAvailable: Bool
  // Devices only; nil when devicectl does not report it.
  var pairingState: String?
  var developerModeEnabled: Bool?
  var ddiServicesAvailable: Bool?
  /// Devices: devicectl's transport (`wired` for USB, `localNetwork`); nil when it has none.
  var transport: String?
  var platform: Platform? = .iOS

  var isSupported: Bool { kind == .simulator || platform != .tvOS }
  var unsupportedReason: String? {
    isSupported ? nil : "\(name) (\(udid)): Physical Apple TV is unsupported; select a tvOS simulator"
  }

  /// Apple TV simulators must be selected explicitly.
  var canSelectAutomatically: Bool { isSupported && (kind == .device || platform == .iOS) }

  var isBooted: Bool { kind == .simulator && state == "booted" }

  /// A connected device or a booted simulator.
  var isActive: Bool { kind == .device ? isAvailable : isBooted }

  /// The major version of `os`, e.g. 26 for `iOS 26.7.1`.
  var osMajorVersion: Int? {
    os?.split(separator: " ").last?.split(separator: ".").first.flatMap { Int($0) }
  }

  /// The version in `os`, e.g. [26, 7, 1] for `iOS 26.7.1`.
  var osVersion: [Int]? {
    guard let version = os?.split(separator: " ").last else { return nil }
    let parts = version.split(separator: ".").map { Int($0) }
    return parts.isEmpty || parts.contains(nil) ? nil : parts.compactMap { $0 }
  }

  /// `--os`: each component of `version` equals the OS's, so `27` matches iOS 27.0 and 27.1, and
  /// `26.5` matches 26.5 and 26.5.1 but not 26.6. Missing components count as 0 (`27.0` matches iOS 27).
  func matches(os version: String) -> Bool {
    guard let osVersion else { return false }
    let requested = version.split(separator: ".").compactMap { Int($0) }
    return requested.enumerated().allSatisfy { index, part in part == (index < osVersion.count ? osVersion[index] : 0) }
  }

  /// One line for messages: `Test Phone (iPhone 14 Pro, iOS 26.7.1, device, connected) <UDID>`.
  var summary: String {
    let details = [model, os, kind.rawValue, state, isSupported ? nil : "unsupported"].compactMap { $0 }.joined(separator: ", ")
    return "\(name) (\(details)) \(udid)"
  }
}

enum DeviceList {
  /// Physical devices and supported simulators, read with `devicectl` and `simctl`. A failing `devicectl`
  /// (older Xcode, CoreDevice not running) leaves only the simulators, with the error in `warnings`.
  /// `udid` and `simulator` are the `--udid` and `--simulator` of `relay start` / `relay doctor`: when they
  /// leave only simulators to pick from (`devicectlSkipReason`), devicectl is not asked at all, so a slow or
  /// stuck CoreDevice (`Timed out waiting for CoreDeviceService`) neither delays nor warns about a simulator.
  static func load(_ commands: HostCommands = .live, udid: String? = nil, simulator: Bool = false) throws -> (devices: [Device], warnings: [String]) {
    var warnings: [String] = []
    var devices = try parseSimctl(Data(commands.xcrun(["simctl", "list", "devices", "--json"], CommandTimeout.query).utf8))
    if devicectlSkipReason(udid: udid, simulator: simulator, simulators: devices) == nil {
      do {
        devices += try parseDevicectl(commands.devicectlJSON(["list", "devices"], CommandTimeout.devicectl))
      } catch {
        warnings.append(devicectlWarning(error))
      }
    }
    return (sort(devices), warnings)
  }

  /// Put the incomplete-list warning and any actionable hint before devicectl's verbose details.
  /// Permission failures suggest a sandbox; a timeout or an unrelated failure alone does not.
  static func devicectlWarning(_ error: Error) -> String {
    var warning = "cannot list physical devices with devicectl; showing simulators only"
    if isAccessDenied(error) {
      warning += "; relay may be running inside a sandbox (an AI agent's, for example) that blocks CoreDevice or file access. "
        + "Run relay outside the sandbox; see the sandbox section of docs/setup.md in device-relay"
    }
    return warning + "\ndevicectl details: \(error)"
  }

  private static func isAccessDenied(_ error: Error) -> Bool {
    let nsError = error as NSError
    let posixCodes = [Int(EPERM), Int(EACCES), Int(EROFS)]
    let cocoaCodes = [NSFileReadNoPermissionError, NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError]
    if nsError.domain == NSPOSIXErrorDomain, posixCodes.contains(nsError.code) { return true }
    if nsError.domain == NSCocoaErrorDomain, cocoaCodes.contains(nsError.code) { return true }
    if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error, isAccessDenied(underlying) { return true }

    // ShellError.description keeps only the last 20 lines; inspect the full output so a permission
    // denial isn't lost behind a later CoreDevice timeout. NSError domains/codes survive localization.
    let output = ((error as? ShellError)?.output ?? String(describing: error)).lowercased()
      .replacingOccurrences(of: "’", with: "'")
    if ["operation not permitted", "permission denied", "read-only file system", "don't have permission", "access denied"]
      .contains(where: output.contains) { return true }
    for (domain, codes) in [(NSPOSIXErrorDomain, posixCodes), (NSCocoaErrorDomain, cocoaCodes)] {
      let alternatives = codes.map(String.init).joined(separator: "|")
      let pattern = "\\b\(domain.lowercased())\\b[\\s,]+code\\s*=\\s*(\(alternatives))\\b"
      if output.range(of: pattern, options: .regularExpression) != nil { return true }
    }
    return false
  }

  /// Why physical devices need not be listed for `DeviceSelector.select`, or nil when they must be:
  /// `--simulator` leaves them out, and a `--udid` that simctl lists can only pick that simulator. A
  /// `--device` name is not enough: a device may have the same name, which `select` reports as an error.
  static func devicectlSkipReason(udid: String?, simulator: Bool, simulators: [Device]) -> String? {
    if simulator {
      return "--simulator"
    }
    if let udid, simulators.contains(where: { $0.kind == .simulator && $0.udid.caseInsensitiveCompare(udid) == .orderedSame }) {
      return "--udid is a simulator"
    }
    return nil
  }

  /// Devices first, then simulators; active ones (connected / booted) first in each, then by name.
  static func sort(_ devices: [Device]) -> [Device] {
    devices.sorted {
      ($0.kind == .device ? 0 : 1, $0.isActive ? 0 : 1, $0.name.lowercased(), $0.os ?? "")
        < ($1.kind == .device ? 0 : 1, $1.isActive ? 0 : 1, $1.name.lowercased(), $1.os ?? "")
    }
  }

  // MARK: - Parsing

  /// Physical devices in `devicectl list devices --json-output` (also `device info details`, whose
  /// `result` is one device). devicectl lists simulators too; they come from simctl instead.
  /// Reads the `properties` dictionary and falls back to the deprecated `*Properties` fields.
  static func parseDevicectl(_ data: Data) throws -> [Device] {
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let result = root["result"] as? [String: Any] else {
      throw SetupError(description: "unexpected devicectl output: no result")
    }
    let entries = result["devices"] as? [[String: Any]] ?? [result]
    return entries.compactMap(device(fromDevicectl:))
  }

  private static func device(fromDevicectl entry: [String: Any]) -> Device? {
    let properties = entry["properties"] as? [String: Any] ?? [:]
    let connection = properties["connection"] as? [String: Any] ?? [:]
    let hardware = properties["hardware"] as? [String: Any] ?? [:]
    let software = properties["software"] as? [String: Any] ?? [:]
    let state = properties["state"] as? [String: Any] ?? [:]
    let oldConnection = entry["connectionProperties"] as? [String: Any] ?? [:]
    let oldDevice = entry["deviceProperties"] as? [String: Any] ?? [:]
    let oldHardware = entry["hardwareProperties"] as? [String: Any] ?? [:]

    let reality = hardware["reality"] as? String ?? oldHardware["reality"] as? String
    let isSimulator = reality == "simulated" || entry["visibilityClass"] as? String == "simulators"
      || oldDevice["provider"] as? String == "com.apple.CoreSimulator.SimulatorCoreDevicePlugin"
    guard !isSimulator else { return nil }
    guard let udid = hardware["udid"] as? String ?? oldHardware["udid"] as? String ?? entry["identifier"] as? String else {
      return nil
    }

    let platformName = hardware["platform"] as? String ?? oldHardware["platform"] as? String
    let productType = hardware["productType"] as? String ?? oldHardware["productType"] as? String
    let platform: Device.Platform? = switch platformName?.lowercased() {
    case "tvos", "appletvos": .tvOS
    case "ios", "ipados", "iphoneos": .iOS
    default: productType?.hasPrefix("AppleTV") == true ? .tvOS : nil
    }
    let version = (software["osVersionNumber"] as? [String: Any])?["stringValue"] as? String
      ?? oldDevice["osVersionNumber"] as? String
    let transport = connection["transportType"] as? String ?? oldConnection["transportType"] as? String
    let connectionState = connection["state"] as? String ?? oldConnection["tunnelState"] as? String ?? "unknown"
    return Device(
      name: state["name"] as? String ?? oldDevice["name"] as? String ?? udid,
      udid: udid,
      kind: .device,
      model: hardware["marketingName"] as? String ?? oldHardware["marketingName"] as? String
        ?? hardware["productType"] as? String ?? oldHardware["productType"] as? String,
      os: version.map { [platformName ?? platform?.rawValue, $0].compactMap { $0 }.joined(separator: " ") },
      state: connectionState,
      // A device that is not plugged in or on the network has no transport and is `unavailable`.
      isAvailable: connectionState == "connected" || (transport != nil && connectionState != "unavailable"),
      pairingState: connection["pairingState"] as? String ?? oldConnection["pairingState"] as? String,
      developerModeEnabled: developerMode(state["developerModeStatus"] ?? oldDevice["developerModeStatus"]),
      ddiServicesAvailable: oldDevice["ddiServicesAvailable"] as? Bool,
      transport: transport,
      platform: platform
    )
  }

  /// `"enabled"` / `"disabled"` (deprecated field), or `{"enabled": {...}}` / `{"disabled": {...}}`.
  private static func developerMode(_ value: Any?) -> Bool? {
    let key = (value as? String) ?? (value as? [String: Any])?.keys.first
    switch key {
    case "enabled": return true
    case "disabled": return false
    default: return nil
    }
  }

  /// iOS and tvOS simulators in `simctl list devices --json`.
  static func parseSimctl(_ data: Data) throws -> [Device] {
    // simctl may print warnings before the JSON on the merged output.
    let json = data.firstIndex(of: UInt8(ascii: "{")).map { data[$0...] } ?? data
    guard let root = try? JSONSerialization.jsonObject(with: Data(json)) as? [String: Any],
          let runtimes = root["devices"] as? [String: Any] else {
      throw SetupError(description: "unexpected simctl output: no devices")
    }
    var devices: [Device] = []
    for (runtime, entries) in runtimes {
      guard let os = osName(simulatorRuntime: runtime),
            let platform = Device.Platform.allCases.first(where: { os.hasPrefix("\($0.rawValue) ") }) else { continue }
      for entry in entries as? [[String: Any]] ?? [] {
        guard let udid = entry["udid"] as? String, let name = entry["name"] as? String else { continue }
        devices.append(Device(
          name: name,
          udid: udid,
          kind: .simulator,
          model: (entry["deviceTypeIdentifier"] as? String).flatMap(modelName(simulatorDeviceType:)),
          os: os,
          state: (entry["state"] as? String ?? "unknown").lowercased(),
          isAvailable: entry["isAvailable"] as? Bool ?? false,
          platform: platform
        ))
      }
    }
    return devices
  }

  /// `com.apple.CoreSimulator.SimRuntime.iOS-27-0` → `iOS 27.0`.
  ///
  /// A runtime made for one device type puts it after the version (iPhone Duo's is `iOS-27-2-iPhone19-4`);
  /// the version ends at the first part that isn't a number, so that is `iOS 27.2`, which sorts and matches
  /// `--os 27.2` like any other. The device type is shown as the model anyway.
  static func osName(simulatorRuntime runtime: String) -> String? {
    guard let last = runtime.split(separator: ".").last else { return nil }
    let parts = last.split(separator: "-")
    guard parts.count >= 2 else { return nil }
    let version = parts.dropFirst().prefix { Int($0) != nil }
    return "\(parts[0]) \((version.isEmpty ? parts.dropFirst() : version).joined(separator: "."))"
  }

  /// `com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro` → `iPhone 17 Pro`.
  static func modelName(simulatorDeviceType identifier: String) -> String? {
    identifier.split(separator: ".").last.map { $0.replacingOccurrences(of: "-", with: " ") }
  }

  // MARK: - Output

  /// The `relay devices` table: name, UDID, kind, platform, OS, state.
  static func table(_ devices: [Device]) -> String {
    let header = ["NAME", "UDID", "KIND", "PLATFORM", "OS", "STATE"]
    let rows = devices.map { device in
      let state = device.isAvailable || device.state == "unavailable" ? device.state : "\(device.state) (unavailable)"
      return [device.name, device.udid, device.kind.rawValue, device.platform?.rawValue ?? "-", device.os ?? "-",
              device.isSupported ? state : "\(state) (unsupported)"]
    }
    let widths = header.indices.map { column in ([header] + rows).map { displayWidth($0[column]) }.max() ?? 0 }
    return ([header] + rows).map { row in
      row.enumerated().map { column, value in
        column == row.count - 1 ? value : value + String(repeating: " ", count: widths[column] - displayWidth(value))
      }.joined(separator: "  ")
    }.joined(separator: "\n")
  }

  /// Terminal columns of `text`: East Asian wide characters (device names such as 「…のiPhone」) take two.
  static func displayWidth(_ text: String) -> Int {
    let wide: [ClosedRange<UInt32>] = [
      0x1100 ... 0x115F, 0x2E80 ... 0x303E, 0x3041 ... 0x33FF, 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF, 0xA000 ... 0xA4CF,
      0xAC00 ... 0xD7A3, 0xF900 ... 0xFAFF, 0xFE30 ... 0xFE4F, 0xFF00 ... 0xFF60, 0xFFE0 ... 0xFFE6, 0x1F300 ... 0x1F64F,
      0x1F900 ... 0x1F9FF, 0x20000 ... 0x3FFFD
    ]
    return text.reduce(0) { width, character in
      let value = character.unicodeScalars.first?.value ?? 0
      return width + (wide.contains { $0.contains(value) } ? 2 : 1)
    }
  }

  /// The `relay devices --json` array.
  static func json(_ devices: [Device]) throws -> Data {
    let objects: [[String: Any]] = devices.map { device in
      var object: [String: Any] = [
        "name": device.name, "udid": device.udid, "kind": device.kind.rawValue,
        "state": device.state, "available": device.isAvailable, "supported": device.isSupported
      ]
      object["platform"] = device.platform?.rawValue
      object["model"] = device.model
      object["os"] = device.os
      object["pairingState"] = device.pairingState
      object["developerMode"] = device.developerModeEnabled
      return object
    }
    return CLIOutput.json(objects, fallback: Data("[]".utf8))
  }
}

/// The device `DeviceSelector` picked, and how, for `relay start` and `relay doctor` to show.
struct DeviceSelection: Equatable {
  var device: Device
  /// The options that picked it and why, e.g. `--device; the newest runtime of 3 simulators named "iPhone 17 Pro"`,
  /// or why it was picked automatically, e.g. `the only booted simulator (--simulator)`.
  var reason: String
  /// Neither `--udid` nor `--device`: picked from what is connected or booted.
  var isAutomatic: Bool
}

/// Picks the device `relay start` and `relay doctor` work on.
enum DeviceSelector {
  /// `--udid`, else `--device <name>`, else the only connected device, else the only booted iOS simulator.
  /// `simulator` (`--simulator`) leaves out devices, and `os` (`--os`) keeps those whose OS version
  /// starts with it (see `Device.matches(os:)`), before any of that. `inUse` holds the devices another
  /// `relay start` runs on, by uppercase UDID, with who runs there: the automatic choice leaves them out,
  /// since another relay start could not use them anyway, while one named with `--udid` or `--device` is
  /// picked as usual, so the error says it is in use rather than some other device being operated.
  /// `session` (a `relay start` of a session) takes the first of several free booted simulators, newest runtime
  /// then name then UDID, instead of failing: sessions start side by side, and the one that loses the race for
  /// a simulator selects again (see `StartSetup.prepare`) and takes the next. Connected devices are never guessed.
  static func select(from devices: [Device], udid: String?, name: String?, simulator: Bool = false, os: String? = nil,
                     inUse: [String: String] = [:], session: String? = nil) throws -> DeviceSelection {
    let candidates = devices.filter { (!simulator || $0.kind == .simulator) && (os.map($0.matches(os:)) ?? true) }
    let scope = simulator ? "simulator" : "device or simulator"
    let filters = [simulator ? "--simulator" : nil, os.map { "--os \($0)" }].compactMap { $0 }
    let filterNote = filters.isEmpty ? "" : " (\(filters.joined(separator: " ")))"
    func selection(_ device: Device, _ option: String?, _ detail: String? = nil) throws -> DeviceSelection {
      if let reason = device.unsupportedReason {
        throw SetupError(description: reason)
      }
      guard let option else {
        return DeviceSelection(device: device, reason: (detail ?? "") + filterNote, isAutomatic: true)
      }
      let options = ([option] + filters).joined(separator: " ")
      return DeviceSelection(device: device, reason: [options, detail].compactMap { $0 }.joined(separator: "; "), isAutomatic: false)
    }

    if let udid {
      guard let device = candidates.first(where: { $0.udid.caseInsensitiveCompare(udid) == .orderedSame }) else {
        throw SetupError(description: "no \(scope) with UDID \(udid)\(filterNote)\(candidateList(candidates))")
      }
      return try selection(device, "--udid")
    }
    if let name {
      let named = { (devices: [Device]) in devices.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
      let namedCandidates = named(candidates)
      let supported = namedCandidates.filter(\.isSupported)
      let matches = supported.isEmpty ? namedCandidates : supported
      switch matches.count {
      case 0:
        // The same name outside --simulator/--os shows what to change; otherwise every candidate.
        let others = named(devices)
        throw SetupError(description: "no \(scope) named \"\(name)\"\(filterNote)\(candidateList(others.isEmpty ? candidates : others))")
      case 1:
        return try selection(matches[0], "--device")
      default:
        // Simulators of different runtimes share names; the one in use is what people mean.
        let active = matches.filter(\.isActive)
        if active.count == 1 {
          return try selection(active[0], "--device", "the only connected or booted one of \(matches.count) named \"\(name)\"")
        }
        // Else the newest runtime, usually the one the selected Xcode ships with. Devices are never guessed.
        let pool = active.isEmpty ? matches : active
        if pool.allSatisfy({ $0.kind == .simulator }), let newest = newest(pool) {
          let which = active.isEmpty ? "" : " booted"
          return try selection(newest, "--device", "the newest runtime of \(pool.count)\(which) simulators named \"\(name)\"")
        }
        let kinds = Set(matches.map(\.kind))
        let hint = kinds.count > 1 ? " (or --simulator for the simulator)" : ""
        throw SetupError(description: "\(matches.count) devices are named \"\(name)\"\(filterNote); pass --udid with one of them\(hint)"
          + candidateList(matches))
      }
    }

    let automaticCandidates = candidates.filter(\.canSelectAutomatically)
    let free = automaticCandidates.filter { inUse[$0.udid.uppercased()] == nil }
    let taken = automaticCandidates.filter { inUse[$0.udid.uppercased()] != nil && $0.isActive }
    let takenList = taken.isEmpty ? "" : "\nin use by another relay start:\n" + taken.map {
      "  \($0.summary) (\(inUse[$0.udid.uppercased()] ?? "in use"))"
    }.joined(separator: "\n")
    if !simulator {
      let connected = free.filter { $0.kind == .device && $0.isAvailable }
      if connected.count == 1 {
        return try selection(connected[0], nil, "the only connected device")
      }
      if connected.count > 1 {
        throw SetupError(description: "\(connected.count) devices are connected\(filterNote); pass --udid or --device (or --simulator)"
          + candidateList(connected))
      }
    }
    let booted = free.filter(\.isBooted)
    if booted.count == 1 {
      return try selection(booted[0], nil, "the only booted simulator")
    }
    if booted.count > 1, let session {
      let ordered = booted.sorted {
        let order = compare($0.osVersion ?? [], $1.osVersion ?? [])
        if order != 0 { return order > 0 }
        let names = $0.name.caseInsensitiveCompare($1.name)
        return names != .orderedSame ? names == .orderedAscending : $0.udid < $1.udid
      }
      return try selection(ordered[0], nil, "the first of \(booted.count) free booted simulators (newest runtime, then name), for session \(session)")
    }
    if booted.count > 1 {
      throw SetupError(description: "\(booted.count) simulators are booted\(filterNote); pass --udid or --device" + candidateList(booted))
    }
    let appleTVs = candidates.filter { $0.isBooted && $0.platform == .tvOS }
    if !appleTVs.isEmpty {
      throw SetupError(description: "no iOS simulator available for automatic selection\(filterNote); "
        + "pass --udid or --device to select a booted tvOS simulator" + candidateList(appleTVs) + takenList)
    }

    // Newest runtime first, so the list starts with the simulators worth booting. Include tvOS for explicit selection.
    let simulators = candidates.filter { $0.kind == .simulator && $0.isAvailable && inUse[$0.udid.uppercased()] == nil }
      .sorted {
        let order = compare($0.osVersion ?? [], $1.osVersion ?? [])
        return order != 0 ? order > 0 : $0.name.lowercased() < $1.name.lowercased()
      }
    if simulator {
      throw SetupError(description: "no booted simulator\(filterNote); pass --device <name> to boot one "
        + "(it is shut down when relay exits)" + candidateList(simulators) + takenList)
    }
    throw SetupError(description: "no connected device or booted simulator\(filterNote); connect a device, or pass --udid/--device "
      + "(a shut-down simulator is booted for you)" + candidateList(simulators) + takenList)
  }

  /// The device with the highest OS version, or nil when two share it or one has no version.
  private static func newest(_ devices: [Device]) -> Device? {
    let versions = devices.compactMap(\.osVersion)
    guard versions.count == devices.count, let highest = versions.max(by: { compare($0, $1) < 0 }) else { return nil }
    let newest = devices.filter { compare($0.osVersion ?? [], highest) == 0 }
    return newest.count == 1 ? newest[0] : nil
  }

  /// Compares versions component by component, missing ones as 0 (`27` equals `27.0`).
  static func compare(_ lhs: [Int], _ rhs: [Int]) -> Int {
    for index in 0 ..< max(lhs.count, rhs.count) {
      let left = index < lhs.count ? lhs[index] : 0
      let right = index < rhs.count ? rhs[index] : 0
      if left != right { return left < right ? -1 : 1 }
    }
    return 0
  }

  /// `--os`: a version such as `27`, `27.0`, or `26.5`.
  static func isValidOSVersion(_ value: String) -> Bool {
    let parts = value.split(separator: ".", omittingEmptySubsequences: false)
    return !parts.isEmpty && parts.count <= 3 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { ("0" ... "9").contains($0) } }
  }

  private static func candidateList(_ devices: [Device]) -> String {
    guard !devices.isEmpty else { return "" }
    let limit = 20
    var lines = devices.prefix(limit).map { "  \($0.summary)" }
    if devices.count > limit {
      lines.append("  ... \(devices.count - limit) more (relay devices lists all)")
    }
    return ":\n" + lines.joined(separator: "\n")
  }
}
