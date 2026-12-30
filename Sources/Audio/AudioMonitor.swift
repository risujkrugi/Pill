import AppKit
import CoreAudio
import Foundation

struct AudioProcessInfo: Identifiable, Equatable {
  let id: String
  let name: String
  let isIgnored: Bool
  var isSpotifyOrigin: Bool { id.hasPrefix("com.spotify.") }
  var isCallApp: Bool { Self.isCallApp(id) }
  var interruptsPlayback: Bool { !isSpotifyOrigin && !isIgnored }
  static let discordIDs = [
    "com.hnc.discord", "com.hnc.discordptb", "com.hnc.discordcanary",
  ]
  private static let callAppIDs =
    discordIDs + [
      "us.zoom.xos",
      "com.microsoft.teams",
      "com.microsoft.teams2",
      "com.tinyspeck.slackmacgap",
      "com.apple.facetime",
      "com.apple.telephonyutilities",
    ]
  static func streamExcludes(_ id: String) -> Bool {
    discordIDs.contains { id == $0 || id.hasPrefix($0 + ".") }
  }
  static func isCallApp(_ id: String) -> Bool {
    callAppIDs.contains { id == $0 || id.hasPrefix($0 + ".") }
  }
}

@MainActor final class AudioMonitor {
  private struct Identity {
    let pid: pid_t
    let id: String
    let name: String
    let system: Bool
  }
  private var identities: [AudioObjectID: Identity] = [:]
  var onChange: (() -> Void)?

  // Only mutated on @MainActor; cleaned up in deinit once uniquely unreferenced.
  nonisolated(unsafe) private var systemListener: AudioObjectPropertyListenerBlock?
  nonisolated(unsafe) private var processListeners:
    [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]

  private nonisolated static let keptApplePrefixes = [
    "com.apple.facetime",
    "com.apple.telephonyutilities",
    "com.apple.quicktimeplayerx",
    "com.apple.safari",
    "com.apple.webkit",
    "com.apple.music",
    "com.apple.tv",
    "com.apple.podcasts",
  ]

  private nonisolated static let deniedPrefixes = [
    AppInfo.identifier.lowercased(),
    "com.apple.mediaremoted",
    "com.apple.audiomxd",
    "com.apple.audio.",
    "com.apple.controlcenter",
    "com.apple.notificationcenter",
    "com.apple.usernoted",
    "com.apple.systemuiserver",
    "com.apple.dock",
    "com.apple.finder",
    "com.apple.screencapture",
    "com.apple.systempreferences",
    "com.apple.preference.",
    "com.apple.spotlight",
    "com.apple.loginwindow",
    "com.apple.talagent",
    "com.apple.siri",
    "com.apple.corespeech",
    "com.apple.powerchime",
    "com.apple.accessibility.",
    "com.apple.avconferenced",
  ]

  init() {
    start()
  }

  deinit {
    removeListeners()
  }

  // Resolve the outermost .app bundle so Chromium helpers (e.g. Dia's ArcCore helper) map to the host app.
  nonisolated static func resolveOuterAppBundleID(path: String) -> (
    bundleID: String, appName: String
  )? {
    guard !path.isEmpty else { return nil }
    let appPath: String
    if let range = path.range(of: ".app/", options: .caseInsensitive) {
      appPath = String(path[..<range.upperBound].dropLast())
    } else if path.lowercased().hasSuffix(".app") {
      appPath = path
    } else {
      return nil
    }
    guard let bundle = Bundle(path: appPath),
      let rawID = bundle.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawID.isEmpty
    else { return nil }
    let display = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let name = (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let fallback = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
    let appName = [display, name].compactMap { $0 }.first(where: { !$0.isEmpty }) ?? fallback
    return (rawID.lowercased(), appName)
  }

  nonisolated static func isSystemDaemon(bundleID: String, path: String) -> Bool {
    let id = bundleID.lowercased()
    let lowerPath = path.lowercased()
    // Keep Apple media/browser/call apps that live under /System/.
    if keptApplePrefixes.contains(where: id.hasPrefix) { return false }
    if deniedPrefixes.contains(where: id.hasPrefix) { return true }
    if id.contains("systemsoundserverd") || lowerPath.contains("systemsoundserverd") { return true }
    return path.hasPrefix("/System/") || path.hasPrefix("/usr/")
  }

  private func start() {
    var address = Self.address(kAudioHardwarePropertyProcessObjectList)
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      guard let self else { return }
      self.syncProcessListeners()
      self.onChange?()
    }
    let system = AudioObjectID(kAudioObjectSystemObject)
    if AudioObjectAddPropertyListenerBlock(system, &address, .main, block) == noErr {
      systemListener = block
    }
    syncProcessListeners()
  }

  private nonisolated func removeListeners() {
    if let block = systemListener {
      var address = Self.address(kAudioHardwarePropertyProcessObjectList)
      AudioObjectRemovePropertyListenerBlock(
        AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
      systemListener = nil
    }
    var runAddress = Self.address(kAudioProcessPropertyIsRunningOutput)
    for (object, block) in processListeners {
      AudioObjectRemovePropertyListenerBlock(object, &runAddress, .main, block)
    }
    processListeners.removeAll()
  }

  static func spotifySources() -> [NSNumber] {
    processObjects().compactMap { object in
      let pid = pid_t(bitPattern: uint32Property(object, kAudioProcessPropertyPID))
      guard pid > 0 else { return nil }
      let bundle =
        resolveOuterAppBundleID(path: executablePath(pid: pid))?.bundleID
        ?? bundleIDProperty(object)?.lowercased()
      guard bundle == SpotifyBridge.bundleID else { return nil }
      return NSNumber(value: object)
    }
  }

  func scan(
    ignored: Set<String>, streaming: Bool = false, ignoreCalls: Bool = true
  ) -> [AudioProcessInfo] {
    var byID: [String: AudioProcessInfo] = [:]
    for object in Self.processObjects() where object != kAudioObjectUnknown {
      guard Self.uint32Property(object, kAudioProcessPropertyIsRunningOutput) != 0 else { continue }
      let pid = pid_t(bitPattern: Self.uint32Property(object, kAudioProcessPropertyPID))
      guard pid > 0 else { continue }
      let source = identity(object, pid: pid)
      guard !source.system else { continue }
      let id = source.id
      let name = source.name
      let isIgnored =
        (streaming && AudioProcessInfo.streamExcludes(id))
        || (ignoreCalls && AudioProcessInfo.isCallApp(id))
        || ignored.contains(id)
        || (id.hasPrefix("com.apple.webkit") && ignored.contains("com.apple.safari"))
        || (id.hasPrefix("org.mozilla.plugincontainer")
          && ignored.contains("org.mozilla.firefox"))
      if byID[id] == nil {
        byID[id] = AudioProcessInfo(id: id, name: name, isIgnored: isIgnored)
      }
    }
    return byID.values.sorted {
      $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
    }
  }

  private func identity(_ object: AudioObjectID, pid: pid_t) -> Identity {
    if let cached = identities[object], cached.pid == pid { return cached }
    let path = Self.executablePath(pid: pid)
    let outer = Self.resolveOuterAppBundleID(path: path)
    let app = outer == nil ? NSRunningApplication(processIdentifier: pid) : nil
    let rawID =
      outer?.bundleID
      ?? app?.bundleIdentifier?.lowercased()
      ?? Self.bundleIDProperty(object)?.lowercased()
      ?? "pid.\(pid)"
    let id = rawID.isEmpty ? "pid.\(pid)" : rawID
    let name =
      outer?.appName
      ?? app?.localizedName
      ?? (path.isEmpty ? id : URL(fileURLWithPath: path).lastPathComponent)
    let value = Identity(
      pid: pid, id: id, name: name, system: Self.isSystemDaemon(bundleID: id, path: path))
    if !id.hasPrefix("pid."), processListeners[object] != nil { identities[object] = value }
    return value
  }

  private func syncProcessListeners() {
    let current = Set(Self.processObjects().filter { $0 != kAudioObjectUnknown })
    identities = identities.filter { current.contains($0.key) }
    var runAddress = Self.address(kAudioProcessPropertyIsRunningOutput)
    for (object, block) in processListeners where !current.contains(object) {
      AudioObjectRemovePropertyListenerBlock(object, &runAddress, .main, block)
      processListeners.removeValue(forKey: object)
    }
    for object in current where processListeners[object] == nil {
      let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.onChange?()
      }
      if AudioObjectAddPropertyListenerBlock(object, &runAddress, .main, block) == noErr {
        processListeners[object] = block
      }
    }
  }

  private nonisolated static func address(
    _ selector: AudioObjectPropertySelector
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
  }

  private static func processObjects() -> [AudioObjectID] {
    var addr = address(kAudioHardwarePropertyProcessObjectList)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else {
      return []
    }
    var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
    guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &list) == noErr else {
      return []
    }
    return list
  }

  private static func uint32Property(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector
  ) -> UInt32 {
    var addr = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr ? value : 0
  }

  private static func bundleIDProperty(_ object: AudioObjectID) -> String? {
    var addr = address(kAudioProcessPropertyBundleID)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr,
      let cf = value?.takeRetainedValue()
    else { return nil }
    return cf as String
  }

  private static func executablePath(pid: pid_t) -> String {
    var buf = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return "" }
    return String(cString: buf)
  }
}
