import Combine
import Foundation

@MainActor final class AutoPause: ObservableObject {
  @Published private(set) var activeProcesses: [AudioProcessInfo] = []
  @Published var status = ""
  @Published var ignoredApps: Set<String>

  private let monitor = AudioMonitor()
  private var logic = Interruption()
  private(set) var nextCheck = Date.distantPast
  private var epoch = 0
  private var lastBusy = false
  private var acting = false
  var wake: (() -> Void)?

  var enabled: Bool {
    prefs.object(forKey: "autoPause") == nil ? true : prefs.bool(forKey: "autoPause")
  }

  var autoResume: Bool {
    prefs.object(forKey: "autoResume") == nil ? true : prefs.bool(forKey: "autoResume")
  }

  var ignoreCalls: Bool {
    prefs.object(forKey: "autoPauseIgnoreCalls") == nil
      ? true : prefs.bool(forKey: "autoPauseIgnoreCalls")
  }

  var resumeDelay: TimeInterval {
    let value = prefs.double(forKey: "resumeDelay")
    return value > 0 ? value : 0.55
  }

  init() {
    var saved = Set((prefs.stringArray(forKey: "ignoredAudioApps") ?? []).map { $0.lowercased() })
    if !prefs.bool(forKey: "ignoredAppsCleanedV26") {
      // Remove auto-seeded Discord entries so the user exclusion list stays clean.
      saved.subtract(AudioProcessInfo.discordIDs)
      prefs.set(saved.sorted(), forKey: "ignoredAudioApps")
      prefs.set(true, forKey: "ignoredAppsCleanedV26")
    }
    ignoredApps = saved
    monitor.onChange = { [weak self] in
      self?.requestScan()
    }
  }

  func toggleIgnore(_ bundleID: String) {
    let key = bundleID.lowercased()
    guard !key.isEmpty else { return }
    if ignoredApps.contains(key) {
      ignoredApps.remove(key)
    } else {
      ignoredApps.insert(key)
    }
    prefs.set(ignoredApps.sorted(), forKey: "ignoredAudioApps")
    requestScan()
  }

  func reset() {
    epoch += 1
    logic = Interruption()
    status = ""
    requestScan()
  }

  func manual() {
    epoch += 1
    if lastBusy || logic.held != nil { logic.cancel() }
    status = ""
  }

  private func scan(streaming: Bool) -> Bool {
    let processes = monitor.scan(
      ignored: ignoredApps, streaming: streaming, ignoreCalls: ignoreCalls)
    if activeProcesses != processes { activeProcesses = processes }
    lastBusy = processes.contains(where: \.interruptsPlayback)
    return lastBusy
  }

  func requestScan() {
    nextCheck = .distantPast
    wake?()
  }

  func tick(_ p: Player) {
    let nowDate = Date()
    guard nowDate >= nextCheck else { return }
    // Keep the fallback inside Interruption's six-second sleep detection window.
    nextCheck = nowDate.addingTimeInterval(3)

    guard p.spotifyRunning || p.current != nil || logic.held != nil || acting else {
      if !activeProcesses.isEmpty { activeProcesses = [] }
      lastBusy = false
      return
    }

    let otherBusy = scan(streaming: p.streamDisplayActive)
    p.visibility.observe(otherBusy && !p.playing, at: nowDate)

    guard enabled, !acting else { return }
    let playback = p.localPlayback
    defer {
      if logic.awaitingDecision(busy: otherBusy, playing: playback?.playing == true) {
        nextCheck = nowDate.addingTimeInterval(0.35)
      }
    }
    if let held = logic.held, let playback, !held.matchesHeld(playback) {
      logic.cancel()
      status = ""
    }

    let now = nowDate.timeIntervalSinceReferenceDate
    guard
      let action = logic.observe(
        now, busy: otherBusy, confident: true, autoResume: autoResume,
        resumeDelay: resumeDelay, state: playback)
    else { return }

    let ticket = epoch
    let pausing = action == .pause
    acting = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      defer {
        self.acting = false
        self.requestScan()
      }
      let ok = await p.performAutoPause(pause: pausing)
      guard ticket == self.epoch else { return }
      if pausing && ok {
        self.logic.held = p.localPlayback
        self.status = "На автопаузе"
      } else {
        self.logic.cancel()
        self.status = ""
      }
    }
  }
}
