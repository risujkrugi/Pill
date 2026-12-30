import Foundation

struct Interruption {
  enum Action: Equatable { case pause, resume }
  // Wait past short UI blips and notification chimes so only sustained media pauses Spotify.
  static let pauseDelay: TimeInterval = 1.1
  var since: TimeInterval?
  var quiet: TimeInterval?
  var held: Playback?
  var suppressed = false
  var last: TimeInterval?

  func awaitingDecision(busy: Bool, playing: Bool) -> Bool {
    busy ? (playing && !suppressed && held == nil) : (held != nil || suppressed)
  }

  mutating func cancel() {
    held = nil
    since = nil
    quiet = nil
    suppressed = true
  }

  mutating func observe(
    _ now: TimeInterval,
    busy: Bool,
    confident: Bool,
    autoResume: Bool,
    resumeDelay: TimeInterval = 0.55,
    state: Playback?
  ) -> Action? {
    if let last, now - last > 6 || now < last {
      if held != nil {
        cancel()
      } else {
        since = nil
        quiet = nil
        suppressed = false
      }
    }
    last = now
    if let held, let state, !held.matchesHeld(state) { cancel() }
    if busy {
      quiet = nil
      if since == nil { since = now }
      if !suppressed, held == nil, confident, state?.playing == true,
        now - (since ?? now) >= Self.pauseDelay
      {
        return .pause
      }
    } else {
      since = nil
      if quiet == nil { quiet = now }
      let wait = max(0.2, resumeDelay)
      if now - (quiet ?? now) >= wait {
        suppressed = false
        if let held, let state, held.matchesHeld(state) {
          if autoResume { return .resume }
          self.held = nil
        }
      }
    }
    return nil
  }
}

// A monotonic presentation clock. The raw Spotify position is kept separately for interruption checks.
struct PlaybackClock {
  private var base = 0, correction = 0
  private var timestamp = 0.0
  private(set) var running = false

  func value(_ now: Double = ProcessInfo.processInfo.systemUptime) -> Int {
    guard running else { return base }
    let seconds = max(0, now - timestamp)
    return base + Int(seconds * 1000 + Double(correction) * min(1, seconds / 5))
  }

  mutating func set(
    _ target: Int, playing: Bool, discontinuity: Bool = false,
    now: Double = ProcessInfo.processInfo.systemUptime
  ) {
    let old = value(now)
    let delta = target - old
    let reset = discontinuity || abs(delta) > 2100
    base = reset ? target : old
    correction = reset ? 0 : delta
    timestamp = now
    running = playing
  }

  mutating func request(_ play: Bool, now: Double = ProcessInfo.processInfo.systemUptime) {
    set(value(now), playing: play, now: now)
  }
}

enum PauseMode: String { case hide, dim }
enum PauseAppearance { case normal, dimmed, hidden }

struct PauseVisibility {
  var otherSince: Date?
  private var hiddenPausedAt: Date?

  mutating func observe(_ other: Bool, at now: Date = Date()) {
    if !other { otherSince = nil } else if otherSince == nil { otherSince = now }
  }

  mutating func markHidden(pausedAt: Date) {
    hiddenPausedAt = pausedAt
  }

  mutating func resetHidden() { hiddenPausedAt = nil }

  func appearance(
    pausedAt: Date, ordinary: Int, other: Int, mode: PauseMode, now: Date = Date()
  ) -> PauseAppearance {
    if hiddenPausedAt == pausedAt { return .hidden }
    if let otherSince, other > 0, now.timeIntervalSince(max(pausedAt, otherSince)) >= Double(other)
    {
      return .hidden
    }
    // Another source owns the hide timer. Dimming still follows the original pause.
    if otherSince != nil && mode == .hide { return .normal }
    guard ordinary > 0, now.timeIntervalSince(pausedAt) >= Double(ordinary) else { return .normal }
    return mode == .dim ? .dimmed : .hidden
  }
}
