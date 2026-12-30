import Combine
import Foundation

@MainActor final class StreamSound: ObservableObject {
  @Published private(set) var enabled = false
  @Published private(set) var waitingForSource = false
  @Published private(set) var status = ""
  @Published var volume: Double {
    didSet {
      let clamped = max(0, min(1, volume))
      if clamped != volume {
        volume = clamped
      }
      prefs.set(clamped, forKey: "streamVolume")
      route.volume = Float(clamped)
    }
  }
  private let route = PillStreamAudio()
  private var silenceSince: Date?

  init() {
    let saved = prefs.object(forKey: "streamVolume") as? Double ?? 0.5
    let clamped = max(0, min(1, saved))
    volume = clamped
    route.volume = Float(clamped)
  }

  func start() {
    stop()
    startRouteIfReady()
  }

  private func startRouteIfReady() {
    let sources = AudioMonitor.spotifySources()
    guard !sources.isEmpty else {
      waitingForSource = true
      status = "Жду запуск звука в Spotify"
      return
    }
    waitingForSource = false
    guard route.start(withProcesses: sources) else {
      status = "Проверь доступ Pill к системному аудио"
      return
    }
    enabled = true
    silenceSince = nil
    status = "Жду звук Spotify"
  }

  func update(playing: Bool, running: Bool) {
    if waitingForSource {
      guard running else {
        if status != "Жду запуск Spotify" { status = "Жду запуск Spotify" }
        return
      }
      if playing { startRouteIfReady() }
      return
    }
    guard enabled else { return }
    guard running else {
      stop()
      return
    }
    let signal = route.takeSignal()
    if signal || !playing {
      silenceSince = nil
      let next = signal ? "Есть сигнал" : "Пауза"
      if status != next { status = next }
    } else if let since = silenceSince {
      if Date().timeIntervalSince(since) >= 6 {
        stop()
        status = "Нет сигнала. Проверь доступ к системному аудио"
      }
    } else {
      silenceSince = Date()
      status = "Жду звук Spotify"
    }
  }

  func stop() {
    if enabled { route.stop() }
    enabled = false
    waitingForSource = false
    status = ""
    silenceSince = nil
  }
}
