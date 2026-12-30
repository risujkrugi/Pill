import AppKit

enum Seek {
  static func stepSeconds(_ held: Double) -> Int {
    held < 1 ? 5 : held < 2.5 ? 10 : 20
  }

  static func target(_ base: Int, _ duration: Int, _ direction: Int, _ held: Double) -> Int {
    let seconds = stepSeconds(held)
    return max(0, min(duration - 1, base + seconds * 1000 * direction))
  }
}

@MainActor extension Player {
  func jump(_ direction: Int, repeatKey: Bool) {
    guard duration > 0, spotify.isRunning, current != nil else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let freshBurst = direction != lastSeekDirection || (!repeatKey && now - lastSeek > 0.75)
    if freshBurst {
      seekStart = now
      lastSeekDirection = direction
      seekAccumulatedSec = 0
    }
    if repeatKey && now - lastSeek < 0.14 { return }
    lastSeek = now
    autoPause.manual()

    let base = preview ?? timeline.value()
    let held = now - seekStart
    let stepSec = Seek.stepSeconds(held)
    seekAccumulatedSec += stepSec
    let target = Seek.target(base, duration, direction, held)
    preview = target
    timeline.set(target, playing: playing, discontinuity: true)
    position = target
    let shownSec = max(stepSec, min(seekAccumulatedSec, max(1, duration / 1000)))
    triggerHUD(
      direction > 0 ? "+\(shownSec)s" : "-\(shownSec)s",
      kind: direction > 0 ? .seekFwd : .seekBack,
      duration: 0.85
    )
    seekRevision += 1
    let seq = seekRevision

    seekWorker?.cancel()
    seekWorker = Task {
      try? await Task.sleep(nanoseconds: 110_000_000)
      guard !Task.isCancelled, seq == seekRevision else { return }
      spotify.setPosition(ms: target)
      preview = nil
      panelUpdate()
    }
  }

  func openSpotify() {
    spotify.launchSpotify()
  }

  func openCurrentInSpotify() {
    if let id = current?.id, !id.isEmpty {
      spotify.openInSpotify(id)
    } else {
      spotify.launchSpotify()
    }
  }

  func openAutomationSettings() {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
    {
      NSWorkspace.shared.open(url)
    }
  }

  func openAccessibilitySettings() {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    {
      NSWorkspace.shared.open(url)
    }
  }
}
