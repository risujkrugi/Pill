import AppKit
import ApplicationServices
import Combine
import Foundation
import ScriptingBridge

@objc private protocol SpotifyTrackObj {
  @objc optional var artist: String? { get }
  @objc optional var album: String? { get }
  @objc optional var duration: Int { get }
  @objc optional var name: String? { get }
  @objc optional var artworkUrl: String? { get }
  @objc optional var spotifyUrl: String? { get }
  @objc optional func id() -> String?
}

@objc private protocol SpotifyAppObj {
  @objc optional var currentTrack: SpotifyTrackObj? { get }
  @objc optional var soundVolume: Int { get }
  @objc optional func setSoundVolume(_ soundVolume: Int)
  @objc optional var playerState: UInt32 { get }
  @objc optional var playerPosition: Double { get }
  @objc optional func setPlayerPosition(_ playerPosition: Double)
  @objc optional var shuffling: Bool { get }
  @objc optional func setShuffling(_ shuffling: Bool)
  @objc optional var repeating: Bool { get }
  @objc optional func setRepeating(_ repeating: Bool)
  @objc optional func nextTrack()
  @objc optional func previousTrack()
  @objc optional func pause()
  @objc optional func play()
  @objc optional func playTrack(_ x: String, inContext: String?)
}

extension SBApplication: SpotifyAppObj {}

struct SpotifySnapshot: Equatable {
  var running: Bool
  var playing: Bool
  var stopped: Bool
  var trackURI: String
  var title: String
  var artist: String
  var album: String
  var artworkURL: URL?
  var durationMs: Int
  var positionMs: Int
  var volume: Int
  var shuffling: Bool
  var repeating: Bool
  static let empty = SpotifySnapshot(
    running: false,
    playing: false,
    stopped: true,
    trackURI: "",
    title: "",
    artist: "",
    album: "",
    artworkURL: nil,
    durationMs: 0,
    positionMs: 0,
    volume: 100,
    shuffling: false,
    repeating: false
  )
}

struct SpotifyPushEvent: Equatable {
  var playing: Bool
  var stopped: Bool
  var trackURI: String
  var title: String
  var artist: String
  var album: String
  var durationMs: Int
  var positionMs: Int
  var popularity: Int?
}

@MainActor final class SpotifyBridge: NSObject, ObservableObject, SBApplicationDelegate {
  nonisolated static let bundleID = "com.spotify.client"
  private nonisolated static let playingCode: UInt32 = 0x6B50_5350  // 'kPSP'
  private nonisolated static let stoppedCode: UInt32 = 0x6B50_5353  // 'kPSS'
  private static let playbackNotification = NSNotification.Name(
    "com.spotify.client.PlaybackStateChanged")

  @Published private(set) var isRunning = false
  @Published private(set) var automationDenied = false

  var onPushUpdate: ((SpotifyPushEvent) -> Void)?
  var onRunningChanged: ((Bool) -> Void)?

  private let queue = DispatchQueue(
    label: AppInfo.identifier + ".spotify-ipc", qos: .userInteractive)
  private var observers = [NSObjectProtocol]()
  private nonisolated(unsafe) var cachedApp: SBApplication?
  private var backgroundLaunchTask: Task<Bool, Never>?
  private var explicitOpenRequested = false
  private var suppressSpotifyUntil = Date.distantPast
  private weak var lastUserApp: NSRunningApplication?

  override init() {
    super.init()
    isRunning = Self.checkRunning()
    let dist = DistributedNotificationCenter.default()
    observers.append(
      dist.addObserver(forName: Self.playbackNotification, object: nil, queue: .main) {
        [weak self] note in
        let info = note.userInfo ?? [:]
        let state = (info["Player State"] as? String ?? "").lowercased()
        let event = SpotifyPushEvent(
          playing: state == "playing",
          stopped: state == "stopped" || state.isEmpty,
          trackURI: info["Track ID"] as? String ?? "",
          title: info["Name"] as? String ?? "",
          artist: info["Artist"] as? String ?? "",
          album: info["Album"] as? String ?? "",
          durationMs: (info["Duration"] as? NSNumber)?.intValue ?? 0,
          positionMs: Int(((info["Playback Position"] as? NSNumber)?.doubleValue ?? 0) * 1000),
          popularity: (info["Popularity"] as? NSNumber)?.intValue
        )
        MainActor.assumeIsolated {
          guard let self else { return }
          if !self.isRunning {
            self.isRunning = true
            self.onRunningChanged?(true)
          }
          self.onPushUpdate?(event)
        }
      })

    let ws = NSWorkspace.shared.notificationCenter
    observers.append(
      ws.addObserver(
        forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          app.bundleIdentifier == Self.bundleID
        else { return }
        MainActor.assumeIsolated {
          guard let self else { return }
          self.isRunning = true
          self.onRunningChanged?(true)
        }
      })
    observers.append(
      ws.addObserver(
        forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          app.bundleIdentifier == Self.bundleID
        else { return }
        MainActor.assumeIsolated {
          guard let self else { return }
          self.isRunning = false
          self.cachedApp = nil
          self.onRunningChanged?(false)
        }
      })
    observers.append(
      ws.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        MainActor.assumeIsolated {
          guard let self else { return }
          let bid = app.bundleIdentifier
          if bid == Self.bundleID {
            if !self.explicitOpenRequested && Date() < self.suppressSpotifyUntil {
              app.hide()
              if let prev = self.lastUserApp, !prev.isTerminated {
                prev.activate()
              }
            }
          } else if bid != Bundle.main.bundleIdentifier {
            self.lastUserApp = app
          }
        }
      })
    if let front = NSWorkspace.shared.frontmostApplication,
      front.bundleIdentifier != Self.bundleID,
      front.bundleIdentifier != Bundle.main.bundleIdentifier
    {
      lastUserApp = front
    }
  }

  deinit {
    for token in observers {
      DistributedNotificationCenter.default().removeObserver(token)
      NSWorkspace.shared.notificationCenter.removeObserver(token)
    }
  }

  private nonisolated static func checkRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
  }

  private nonisolated func spotifyObject() -> SpotifyAppObj? {
    guard Self.checkRunning() else {
      cachedApp = nil
      return nil
    }
    if cachedApp == nil, let app = SBApplication(bundleIdentifier: Self.bundleID) {
      app.delegate = self
      cachedApp = app
    }
    return cachedApp
  }

  nonisolated func eventDidFail(_ event: UnsafePointer<AppleEvent>, withError error: any Error)
    -> Any?
  {
    let code = (error as NSError).code
    if code == -1743 {  // errAEEventNotPermitted
      Task { @MainActor [weak self] in
        self?.automationDenied = true
      }
    }
    return nil
  }

  private nonisolated func markAutomationOK() {
    Task { @MainActor [weak self] in
      if self?.automationDenied == true {
        self?.automationDenied = false
      }
    }
  }

  func snapshot() async -> SpotifySnapshot {
    let running = Self.checkRunning()
    if running != isRunning {
      isRunning = running
      onRunningChanged?(running)
    }
    guard running else { return .empty }

    return await withCheckedContinuation { cont in
      queue.async { [weak self] in
        guard let self, let app = self.spotifyObject() else {
          cont.resume(returning: .empty)
          return
        }
        let state = app.playerState ?? Self.stoppedCode
        let stopped = state == Self.stoppedCode
        let playing = state == Self.playingCode
        let posSec = app.playerPosition ?? 0
        let vol = max(0, min(100, app.soundVolume ?? 100))
        let shuf = app.shuffling ?? false
        let rep = app.repeating ?? false

        var uri = ""
        var title = ""
        var artist = ""
        var album = ""
        var artworkURL: URL?
        var durationMs = 0

        if !stopped, let track = app.currentTrack ?? nil {
          uri = (track.id?() ?? nil) ?? (track.spotifyUrl ?? nil) ?? ""
          title = (track.name ?? nil) ?? ""
          artist = (track.artist ?? nil) ?? ""
          album = (track.album ?? nil) ?? ""
          durationMs = SpotifyLinkParser.normalizeDurationMs(track.duration ?? 0)
          if let artStr = track.artworkUrl ?? nil, !artStr.isEmpty {
            artworkURL = URL(string: artStr)
          }
        }
        if !uri.isEmpty || !title.isEmpty || state != 0 {
          self.markAutomationOK()
        }
        cont.resume(
          returning: SpotifySnapshot(
            running: true,
            playing: playing,
            stopped: stopped,
            trackURI: uri,
            title: title,
            artist: artist,
            album: album,
            artworkURL: artworkURL,
            durationMs: durationMs,
            positionMs: max(0, Int(posSec * 1000)),
            volume: vol,
            shuffling: shuf,
            repeating: rep
          ))
      }
    }
  }

  func play() {
    queue.async { [weak self] in
      self?.spotifyObject()?.play?()
    }
  }

  func pause() {
    queue.async { [weak self] in
      self?.spotifyObject()?.pause?()
    }
  }

  func nextTrack() {
    queue.async { [weak self] in
      self?.spotifyObject()?.nextTrack?()
    }
  }

  func previousTrack() {
    queue.async { [weak self] in
      self?.spotifyObject()?.previousTrack?()
    }
  }

  func setPosition(ms: Int) {
    let seconds = max(0, Double(ms) / 1000.0)
    queue.async { [weak self] in
      self?.spotifyObject()?.setPlayerPosition?(seconds)
    }
  }

  func setVolume(_ value: Int) {
    let clamped = max(0, min(100, value))
    queue.async { [weak self] in
      self?.spotifyObject()?.setSoundVolume?(clamped)
    }
  }

  func setShuffling(_ enabled: Bool) {
    queue.async { [weak self] in
      self?.spotifyObject()?.setShuffling?(enabled)
    }
  }

  func setRepeating(_ enabled: Bool) {
    queue.async { [weak self] in
      self?.spotifyObject()?.setRepeating?(enabled)
    }
  }

  func playURI(_ uri: String, context: String? = nil) {
    guard !uri.isEmpty else { return }
    explicitOpenRequested = false
    if Self.checkRunning() {
      let sp = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first
      let wasActive = sp?.isActive ?? false
      if !wasActive {
        // Spotify's AppleScript `play track` activates itself; catch and hide it at 0ms.
        suppressSpotifyUntil = Date().addingTimeInterval(0.9)
      }
      queue.async { [weak self] in
        self?.spotifyObject()?.playTrack?(uri, inContext: context)
      }
      return
    }
    suppressSpotifyUntil = Date().addingTimeInterval(5.0)
    Task { @MainActor [weak self] in
      guard let self, await self.launchInBackground() else { return }
      self.suppressSpotifyUntil = Date().addingTimeInterval(1.0)
      self.queue.async { [weak self] in
        self?.spotifyObject()?.playTrack?(uri, inContext: context)
      }
    }
  }

  private func suppressWindow(_ app: NSRunningApplication, restoring prior: NSRunningApplication?) {
    guard !explicitOpenRequested else { return }
    if !app.isHidden { app.hide() }
    if app.isActive, let prior, !prior.isTerminated {
      prior.activate()
    }
  }

  func launchInBackground() async -> Bool {
    if Self.checkRunning() {
      if !isRunning {
        isRunning = true
        onRunningChanged?(true)
      }
      return true
    }
    if let existing = backgroundLaunchTask {
      return await existing.value
    }

    let task = Task<Bool, Never> { @MainActor [weak self] in
      guard let self else { return false }
      defer { self.backgroundLaunchTask = nil }

      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID)
      else {
        return false
      }
      self.explicitOpenRequested = false
      self.suppressSpotifyUntil = Date().addingTimeInterval(5.0)
      let priorFront = self.lastUserApp

      let config = NSWorkspace.OpenConfiguration()
      config.activates = false
      config.hides = true
      config.addsToRecentItems = false

      let runningApp: NSRunningApplication
      do {
        runningApp = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
      } catch {
        return false
      }
      // Electron/CEF paints its window lazily during cold boot, so suppress repeatedly.
      self.suppressWindow(runningApp, restoring: priorFront)

      if !self.isRunning {
        self.isRunning = true
        self.onRunningChanged?(true)
      }

      var ready = false
      for _ in 0..<30 {
        if Task.isCancelled || self.automationDenied { return false }
        self.suppressWindow(runningApp, restoring: priorFront)
        if Self.checkRunning() {
          ready = await self.probeReady()
          if ready { break }
        }
        try? await Task.sleep(nanoseconds: 150_000_000)
      }

      if ready {
        self.suppressWindow(runningApp, restoring: priorFront)
        try? await Task.sleep(nanoseconds: 250_000_000)
        self.suppressWindow(runningApp, restoring: priorFront)
      }

      // Catch Electron windows that finish painting after AppleEvents become ready.
      Task { @MainActor [weak self] in
        for _ in 0..<10 {
          try? await Task.sleep(nanoseconds: 200_000_000)
          guard let self, !self.explicitOpenRequested, !runningApp.isTerminated else { return }
          self.suppressWindow(runningApp, restoring: priorFront)
        }
      }
      return ready || Self.checkRunning()
    }
    backgroundLaunchTask = task
    return await task.value
  }

  private func probeReady() async -> Bool {
    await withCheckedContinuation { cont in
      queue.async { [weak self] in
        guard let self, let app = self.spotifyObject() else {
          cont.resume(returning: false)
          return
        }
        cont.resume(returning: (app.playerState ?? 0) != 0)
      }
    }
  }

  enum LikeResult {
    case sent
    case needsAccessibility
    case spotifyNotRunning
  }

  private var didPromptAccessibility = false

  func toggleLikeInSpotify() async -> LikeResult {
    let trusted: Bool
    if AXIsProcessTrusted() {
      trusted = true
    } else if !didPromptAccessibility {
      didPromptAccessibility = true
      let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
      trusted = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    } else {
      trusted = false
    }
    guard trusted else { return .needsAccessibility }

    guard
      let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first
    else {
      return .spotifyNotRunning
    }

    let wasHidden = app.isHidden
    let wasActive = app.isActive
    let priorFront = NSWorkspace.shared.frontmostApplication

    if !wasActive {
      if wasHidden { app.unhide() }
      app.activate()
      for _ in 0..<20 {
        if app.isActive { break }
        try? await Task.sleep(nanoseconds: 25_000_000)
      }
      try? await Task.sleep(nanoseconds: 40_000_000)
    }

    // Physical keyCode 11 ('B') + Option + Shift toggles Liked Songs in Spotify regardless of layout.
    if let source = CGEventSource(stateID: .hidSystemState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: 11, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: 11, keyDown: false)
    {
      let flags: CGEventFlags = [.maskAlternate, .maskShift]
      down.flags = flags
      up.flags = flags
      down.postToPid(app.processIdentifier)
      try? await Task.sleep(nanoseconds: 25_000_000)
      up.postToPid(app.processIdentifier)
    }

    try? await Task.sleep(nanoseconds: 80_000_000)
    if wasHidden { app.hide() }
    if !wasActive, let priorFront, !priorFront.isTerminated,
      priorFront.bundleIdentifier != Self.bundleID
    {
      priorFront.activate()
    }
    return .sent
  }

  func launchSpotify() {
    explicitOpenRequested = true
    suppressSpotifyUntil = .distantPast
    if let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first
    {
      app.unhide()
      app.activate()
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else {
      return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    config.hides = false
    NSWorkspace.shared.openApplication(at: url, configuration: config)
  }

  func openSearch(_ query: String) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
      let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
      let url = URL(string: "spotify:search:\(encoded)")
    else { return }
    NSWorkspace.shared.open(url)
    launchSpotify()
  }

  func openInSpotify(_ uri: String) {
    if uri.hasPrefix("spotify:"), let url = URL(string: uri) {
      NSWorkspace.shared.open(url)
      launchSpotify()
    } else if let parsed = SpotifyLinkParser.parseURI(from: uri),
      let url = URL(string: parsed.uri)
    {
      NSWorkspace.shared.open(url)
      launchSpotify()
    }
  }
}
