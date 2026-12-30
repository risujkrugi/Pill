import AppKit
import SwiftUI

enum SearchState: Equatable {
  case idle
  case link
  case searching
  case settled
}

struct PillHUDFlash: Equatable {
  enum Kind: Equatable {
    case seekFwd, seekBack, next, prev, like, unliked
  }
  let id = UUID()
  let text: String
  let kind: Kind
}

@MainActor final class Player: ObservableObject {
  let spotify = SpotifyBridge()
  let autoPause = AutoPause()
  let listeningHistory = ListeningHistory()
  let pinnedLibrary = PinnedLibrary()
  let searchSession = SearchSession()
  private let lyricsService = LyricsService()
  weak var fieldRef: NSTextField?

  @Published var presentation: PlayerPresentation = .strip
  @Published var stripVisible = false
  @Published var fullscreenOpen = false
  @Published var streamDisplayActive = false
  @Published var fullscreenAnchor: UnitPoint = UnitPoint(x: 0.5, y: 0.04)
  @Published var stripSheenTick = 0
  @Published var showLyrics = true
  @Published var lyrics: LyricsState = .idle
  @Published var ambientPalette: (Color, Color, Color) = (
    .white, Color(white: 0.45), Color(white: 0.62)
  )
  @Published var stripOffset: CGFloat = 0
  @Published var drawerHeight: CGFloat = PanelSize.maxDrawerHeight
  @Published var stripWidth: CGFloat = PanelSize.minimum
  @Published var stripHeight: CGFloat = Strip.height
  @Published var notchTopInset: CGFloat = 0
  @Published var current: Entry?
  @Published private(set) var credit = TrackCredit("", "")
  private var creditTask: Task<Void, Never>?
  private var artistCache: [String: [String]] = [:]

  private func updateCredit(_ item: Entry) {
    creditTask?.cancel()
    let id = item.id
    credit = TrackCredit(item.title, item.detail, extra: artistCache[id] ?? [])
    guard id.hasPrefix("spotify:track:"), artistCache[id] == nil,
      !item.detail.contains(", ")
    else { return }
    creditTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 500_000_000)
      guard !Task.isCancelled else { return }
      let names = await TrackCredit.fetch(id)
      guard !Task.isCancelled, let self, self.current?.id == id, !names.isEmpty else { return }
      if self.artistCache.count >= 250 { self.artistCache.removeAll() }
      self.artistCache[id] = names
      self.credit = TrackCredit(item.title, item.detail, extra: names)
      self.resize()
    }
  }
  @Published var artworkImage: NSImage?
  @Published var playing = false {
    didSet { if oldValue != playing { autoPause.requestScan() } }
  }
  @Published var spotifyRunning = false
  @Published var timeline = PlaybackClock()
  @Published var position = 0
  @Published var duration = 0
  @Published var volume = 100
  @Published var shuffling = false
  @Published var repeating = false
  @Published var active = false
  @Published var expanded = false
  @Published var drawerOpen = false
  @Published var drawerOrigin: UnitPoint = UnitPoint(x: 0.5, y: 0.0)
  @Published var query = "" { didSet { queryDidChange() } }
  @Published var matches = [Entry]()
  @Published var pinnedItems = [PinnedItem]()
  @Published var selection: Int? = nil
  @Published var keyboardScrollTick = 0
  @Published var transientNotice = ""
  @Published var hudFlash: PillHUDFlash?
  @Published var searchIssue = "" { didSet { resize() } }
  @Published var searchState: SearchState = .idle {
    didSet { if oldValue != searchState { resize() } }
  }
  @Published var submittingSearch = false
  @Published var preview: Int?
  @Published var lastStep = 1
  @Published var ambientColor: Color = .white
  @Published var listeningSummary = ""
  @Published var lastPlayedTrack: Entry?
  @Published var pinningBusy = false
  @Published var sessionLikedURIs = Set<String>()

  var searchingOnline: Bool { searchState == .searching }
  var home: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var isCurrentLiked: Bool {
    guard let id = current?.id else { return false }
    return sessionLikedURIs.contains(id)
  }
  var pausedAt = Date.distantPast
  var visibility = PauseVisibility()
  @Published private(set) var pauseDimmed = false

  var pauseAppearance: PauseAppearance {
    if playing { return .normal }
    guard current != nil else { return .hidden }
    let mode = PauseMode(rawValue: prefs.string(forKey: "pauseMode") ?? "") ?? .hide
    return visibility.appearance(
      pausedAt: pausedAt, ordinary: prefs.integer(forKey: mode == .dim ? "dimTimeout" : "timeout"),
      other: prefs.integer(forKey: "otherTimeout"), mode: mode)
  }

  var shown: Bool { pauseAppearance != .hidden }

  func updateDimming(_ appearance: PauseAppearance) {
    let dim = appearance == .dimmed
    if pauseDimmed != dim { pauseDimmed = dim }
  }

  var panelUpdate: () -> Void = {}
  var collapse: () -> Void = {}
  var resize: () -> Void = {}
  var dismissFullscreenIfNeeded: () -> Void = {}

  var localPlayback: Playback?

  var seekWorker: Task<Void, Never>?
  var lastSeekDirection = 0
  var seekRevision = 0
  var seekStart = 0.0
  var lastSeek = 0.0
  var seekAccumulatedSec = 0

  private var noticeTask: Task<Void, Never>?
  private var hudTask: Task<Void, Never>?
  private var lastHUDAt = Date.distantPast
  private var suppressSkipHUDUntil = Date.distantPast
  private var ambientTask: Task<Void, Never>?
  private var lyricsTask: Task<Void, Never>?
  private var paletteCache = [URL: (Color, Color, Color)]()
  private var artworkImageCache = [URL: NSImage]()
  private var refreshTask: Task<Void, Never>?
  private var lastObservedEntry: Entry?
  private var lastObservedDuration = 0
  private var trackStartedAt: Date?
  private var trackAccumulatedMs = 0
  private var lastCommandAt = Date.distantPast
  private var artworkByURI = [String: URL]()
  private var isSyncing = false

  init() {
    spotifyRunning = spotify.isRunning
    spotify.onPushUpdate = { [weak self] event in
      self?.handlePush(event)
    }
    spotify.onRunningChanged = { [weak self] running in
      guard let self else { return }
      self.spotifyRunning = running
      if !running {
        resetPlayback()
      } else {
        Task { await self.update() }
      }
    }
    Task { @MainActor [weak self] in
      guard let self else { return }
      await self.reloadLocalCaches()
      if self.spotify.isRunning {
        await self.update()
      }
    }
  }

  func reloadLocalCaches() async {
    pinnedItems = await pinnedLibrary.all()
    listeningSummary = await listeningHistory.summary()
    lastPlayedTrack = await listeningHistory.recentEntries(limit: 1).first
    if expanded { mergeResults() }
  }

  func flashNotice(_ text: String, duration: TimeInterval = 2.0) {
    noticeTask?.cancel()
    transientNotice = text
    guard !text.isEmpty else { return }
    let ns = UInt64(max(0.4, duration) * 1_000_000_000)
    noticeTask = Task {
      try? await Task.sleep(nanoseconds: ns)
      guard !Task.isCancelled else { return }
      if transientNotice == text { transientNotice = "" }
    }
  }

  func triggerHUD(_ text: String, kind: PillHUDFlash.Kind, duration: TimeInterval = 0.78) {
    guard prefs.bool(forKey: "stripShowHUD") else { return }
    hudTask?.cancel()
    lastHUDAt = Date()
    let flash = PillHUDFlash(text: text, kind: kind)
    hudFlash = flash
    let ns = UInt64(max(0.35, duration) * 1_000_000_000)
    hudTask = Task {
      try? await Task.sleep(nanoseconds: ns)
      guard !Task.isCancelled else { return }
      if hudFlash?.id == flash.id { hudFlash = nil }
    }
  }

  private func flushListeningSession(now: Date = Date()) {
    if let started = trackStartedAt {
      trackAccumulatedMs += max(0, Int(now.timeIntervalSince(started) * 1000))
      trackStartedAt = nil
    }
    guard let prev = lastObservedEntry, prev.id.hasPrefix("spotify:track:") else {
      trackAccumulatedMs = 0
      return
    }
    let listened = trackAccumulatedMs
    let dur = lastObservedDuration
    trackAccumulatedMs = 0
    Task {
      await listeningHistory.recordSession(
        entry: prev, listenedMs: listened, durationMs: dur, now: now)
      let summary = await listeningHistory.summary()
      if listeningSummary != summary { listeningSummary = summary }
    }
  }

  private func syncListeningTimer(
    entry: Entry?, isPlaying: Bool, durationMs: Int, popularity: Int? = nil, now: Date = Date()
  ) {
    if entry?.id != lastObservedEntry?.id {
      flushListeningSession(now: now)
      lastObservedEntry = entry
      lastObservedDuration = durationMs
      trackStartedAt = isPlaying && entry != nil ? now : nil
      if let entry, entry.id.hasPrefix("spotify:track:") {
        lastPlayedTrack = entry
        Task {
          await listeningHistory.recordObserved(entry: entry, popularity: popularity, now: now)
          let summary = await listeningHistory.summary()
          if listeningSummary != summary { listeningSummary = summary }
        }
      }
      return
    }
    if durationMs > 0 { lastObservedDuration = durationMs }
    if isPlaying {
      if trackStartedAt == nil && entry != nil { trackStartedAt = now }
    } else if let started = trackStartedAt {
      trackAccumulatedMs += max(0, Int(now.timeIntervalSince(started) * 1000))
      trackStartedAt = nil
    }
  }

  private func resetPlayback() {
    refreshTask?.cancel()
    ambientTask?.cancel()
    flushListeningSession()
    playing = false
    shuffling = false
    repeating = false
    creditTask?.cancel()
    current = nil
    artworkImage = nil
    localPlayback = nil
    duration = 0
    position = 0
    ambientColor = .white
    ambientPalette = (.white, Color(white: 0.45), Color(white: 0.62))
    lyricsTask?.cancel()
    lyrics = .idle
    timeline.set(0, playing: false, discontinuity: true)
    if presentation == .fullscreen {
      dismissFullscreenIfNeeded()
    }
    resize()
    panelUpdate()
  }

  private func playbackStopped() {
    if playing { pausedAt = Date() }
    if playing { playing = false }
    if timeline.running || timeline.value() != 0 {
      timeline.set(0, playing: false, discontinuity: true)
    }
    panelUpdate()
  }

  private func handlePush(_ event: SpotifyPushEvent) {
    if !spotifyRunning { spotifyRunning = true }
    if event.stopped || event.trackURI.isEmpty {
      playbackStopped()
      return
    }

    let cachedArt =
      artworkByURI[event.trackURI] ?? (current?.id == event.trackURI ? current?.image : nil)
    let entry = Entry(
      id: event.trackURI,
      title: event.title.isEmpty ? "Spotify" : event.title,
      detail: event.artist,
      album: event.album,
      image: cachedArt,
      durationMs: event.durationMs
    )
    applyState(
      entry: entry,
      isPlaying: event.playing,
      positionMs: event.positionMs,
      popularity: event.popularity
    )

    refreshTask?.cancel()
    refreshTask = Task {
      try? await Task.sleep(nanoseconds: 140_000_000)
      guard !Task.isCancelled else { return }
      await update()
    }
  }

  func update() async {
    guard !isSyncing else { return }
    isSyncing = true
    defer { isSyncing = false }

    let snap = await spotify.snapshot()
    if spotifyRunning != snap.running { spotifyRunning = snap.running }
    guard snap.running else {
      if current != nil || playing || shuffling || repeating { resetPlayback() }
      return
    }

    if volume != snap.volume { volume = snap.volume }
    let withinOptimisticWindow = Date().timeIntervalSince(lastCommandAt) < 0.45
    if !withinOptimisticWindow {
      if shuffling != snap.shuffling { shuffling = snap.shuffling }
      if repeating != snap.repeating { repeating = snap.repeating }
    }

    if snap.stopped || snap.trackURI.isEmpty {
      playbackStopped()
      return
    }

    if let art = snap.artworkURL { artworkByURI[snap.trackURI] = art }
    let entry = Entry(
      id: snap.trackURI,
      title: snap.title.isEmpty ? "Spotify" : snap.title,
      detail: snap.artist,
      album: snap.album,
      image: snap.artworkURL ?? artworkByURI[snap.trackURI],
      durationMs: snap.durationMs
    )
    let effectivePlaying = withinOptimisticWindow ? playing : snap.playing
    applyState(
      entry: entry,
      isPlaying: effectivePlaying,
      positionMs: snap.positionMs
    )
  }

  private func applyState(
    entry: Entry, isPlaying: Bool, positionMs: Int, popularity: Int? = nil
  ) {
    let durationMs = entry.durationMs
    let hadTrack = current != nil
    let prevPos = max(position, timeline.value())
    let prevDur = duration
    let naturallyEnded = prevDur > 0 && prevPos >= prevDur - 3500
    let trackChanged = current?.id != entry.id
    let artArrived = current?.image == nil && entry.image != nil
    let changed = trackChanged || duration != durationMs
    if !isPlaying && (playing || trackChanged) {
      pausedAt = Date()
    }

    if trackChanged || current?.detail != entry.detail || current?.title != entry.title {
      updateCredit(entry)
    }
    if current != entry { current = entry }
    if playing != isPlaying { playing = isPlaying }
    let moved = position != positionMs
    if moved { position = positionMs }
    if duration != durationMs { duration = durationMs }
    localPlayback = Playback(
      device: "spotify-desktop",
      track: entry.id,
      playing: isPlaying,
      position: positionMs
    )

    if isPlaying || timeline.running || trackChanged || moved {
      timeline.set(positionMs, playing: isPlaying, discontinuity: trackChanged)
    }
    syncListeningTimer(
      entry: entry, isPlaying: isPlaying, durationMs: durationMs, popularity: popularity)

    if trackChanged {
      if hadTrack && !naturallyEnded && !expanded && !drawerOpen
        && Date() > suppressSkipHUDUntil && Date().timeIntervalSince(lastHUDAt) > 0.85
      {
        triggerHUD("NEXT", kind: .next)
      }
      resize()
      updateAmbientColor(for: entry.image)
      if presentation == .fullscreen || streamDisplayActive {
        loadLyricsIfNeeded()
      }
    } else if artArrived {
      updateAmbientColor(for: entry.image)
      if entry.id.hasPrefix("spotify:track:") {
        Task {
          await listeningHistory.recordObserved(entry: entry, popularity: popularity)
        }
      }
    } else if changed {
      resize()
    }
    panelUpdate()
  }

  private func launchInBackgroundAndPerform(_ action: @escaping @MainActor () -> Void) {
    flashNotice("Запускаю Spotify в фоне…", duration: 2.8)
    Task { @MainActor [weak self] in
      guard let self else { return }
      guard await self.spotify.launchInBackground() else {
        self.flashNotice("Spotify не найден", duration: 2.5)
        return
      }
      self.lastCommandAt = Date()
      action()
      try? await Task.sleep(nanoseconds: 350_000_000)
      await self.update()
    }
  }

  func control(_ action: String = "toggle") {
    autoPause.manual()
    seekWorker?.cancel()
    preview = nil
    lastCommandAt = Date()

    switch action {
    case "next":
      lastStep = 1
      flushListeningSession()
      if !spotify.isRunning {
        launchInBackgroundAndPerform { self.spotify.nextTrack() }
        return
      }
      spotify.nextTrack()
      triggerHUD("NEXT", kind: .next)
      panelUpdate()

    case "previous":
      lastStep = -1
      flushListeningSession()
      if !spotify.isRunning {
        launchInBackgroundAndPerform { self.spotify.previousTrack() }
        return
      }
      spotify.previousTrack()
      triggerHUD("PREV", kind: .prev)
      panelUpdate()

    default:
      if !spotify.isRunning {
        launchInBackgroundAndPerform { self.spotify.play() }
        return
      }
      setPlayback(!playing)
    }
  }

  private func setPlayback(_ play: Bool) {
    playing = play
    if !play { pausedAt = Date() }
    timeline.request(play)
    syncListeningTimer(entry: current, isPlaying: play, durationMs: duration)
    if play { spotify.play() } else { spotify.pause() }
    panelUpdate()
  }

  private func withSpotify(_ action: @escaping @MainActor () -> Void) {
    if spotify.isRunning {
      lastCommandAt = Date()
      action()
    } else {
      launchInBackgroundAndPerform(action)
    }
  }

  func toggleShuffle() {
    withSpotify {
      self.shuffling.toggle()
      self.spotify.setShuffling(self.shuffling)
      self.flashNotice(self.shuffling ? "Перемешивание вкл" : "Перемешивание выкл", duration: 1.5)
      self.resize()
      self.panelUpdate()
    }
  }

  func toggleRepeat() {
    withSpotify {
      self.repeating.toggle()
      self.spotify.setRepeating(self.repeating)
      self.flashNotice(self.repeating ? "Повтор вкл" : "Повтор выкл", duration: 1.5)
      self.panelUpdate()
    }
  }

  func performAutoPause(pause: Bool) async -> Bool {
    guard spotify.isRunning else { return false }
    lastCommandAt = Date()
    setPlayback(!pause)
    try? await Task.sleep(nanoseconds: 120_000_000)
    await update()
    return true
  }

  func adjustVolume(delta: Int) {
    guard spotify.isRunning, delta != 0 else { return }
    setVolume(to: volume + delta)
    flashNotice("Громкость \(volume)%", duration: 1.2)
  }

  func setVolume(to value: Int) {
    guard spotify.isRunning else { return }
    let next = max(0, min(100, value))
    guard next != volume else { return }
    volume = next
    spotify.setVolume(next)
  }

  func seek(toFraction fraction: Double) {
    guard duration > 0 else { return }
    let clamped = max(0, min(1, fraction))
    seek(toMs: Int(Double(duration) * clamped))
  }

  func seek(toMs ms: Int) {
    guard duration > 0, spotify.isRunning else { return }
    let target = max(0, min(duration - 1, ms))
    autoPause.manual()
    seekWorker?.cancel()
    preview = nil
    position = target
    timeline.set(target, playing: playing, discontinuity: true)
    spotify.setPosition(ms: target)
    panelUpdate()
  }

  func loadLyricsIfNeeded() {
    lyricsTask?.cancel()
    guard presentation == .fullscreen || streamDisplayActive,
      let track = current,
      !track.title.isEmpty,
      !track.detail.isEmpty
    else {
      lyrics = .idle
      return
    }
    let trackID = track.id
    let artist = track.detail
    let title = track.title
    let album = track.album
    let dur = duration
    lyrics = .loading
    lyricsTask = Task { [weak self] in
      guard let self else { return }
      let result = await self.lyricsService.fetch(
        artist: artist, title: title, album: album, durationMs: dur)
      guard !Task.isCancelled,
        self.presentation == .fullscreen || self.streamDisplayActive,
        self.current?.id == trackID
      else {
        return
      }
      self.lyrics = result
    }
  }

  func clearLyrics() {
    guard presentation != .fullscreen && !streamDisplayActive else { return }
    lyricsTask?.cancel()
    lyrics = .idle
  }

  func toggleLikeInSpotify() {
    guard let item = current, item.id.hasPrefix("spotify:") else {
      flashNotice("Нет активного трека", duration: 1.5)
      return
    }
    let trackID = item.id
    Task { @MainActor [weak self] in
      guard let self else { return }
      let result = await self.spotify.toggleLikeInSpotify()
      switch result {
      case .sent:
        if self.sessionLikedURIs.contains(trackID) {
          self.sessionLikedURIs.remove(trackID)
          self.triggerHUD("REMOVED", kind: .unliked, duration: 0.85)
        } else {
          self.sessionLikedURIs.insert(trackID)
          self.triggerHUD("LIKED", kind: .like, duration: 0.85)
        }
        self.resize()
        self.panelUpdate()
      case .needsAccessibility:
        self.flashNotice("Разреши Универсальный доступ →", duration: 3.0)
      case .spotifyNotRunning:
        self.flashNotice("Spotify не запущен", duration: 1.8)
      }
    }
  }

  func pinEntry(_ entry: Entry) {
    guard entry.id.hasPrefix("spotify:") else { return }
    let kind = entry.kind.isEmpty ? "track" : entry.kind
    let item = PinnedItem(
      id: entry.id,
      title: entry.title.isEmpty ? "Spotify" : entry.title,
      subtitle: entry.detail.isEmpty ? Self.kindLabel(kind) : entry.detail,
      imageURL: entry.image?.absoluteString,
      kind: kind,
      addedAt: Date()
    )
    if let existingIdx = pinnedItems.firstIndex(where: { $0.id == item.id }) {
      pinnedItems.remove(at: existingIdx)
    }
    pinnedItems.insert(item, at: 0)
    Task {
      await pinnedLibrary.add(item)
      pinnedItems = await pinnedLibrary.all()
      if expanded { mergeResults() }
    }
    flashNotice("Закреплено: \(item.title)", duration: 1.8)
  }

  private static func kindLabel(_ kind: String) -> String {
    switch kind {
    case "playlist": return "Плейлист"
    case "album": return "Альбом"
    case "artist": return "Артист"
    default: return "Трек"
    }
  }

  func pinParsedLink(_ parsed: (uri: String, kind: String, code: String)) {
    guard !pinningBusy else { return }
    pinningBusy = true
    searchIssue = ""
    Task {
      defer { pinningBusy = false }
      let meta = await SpotifyOEmbed.fetch(kind: parsed.kind, code: parsed.code)
      let label = Self.kindLabel(parsed.kind)
      let item = PinnedItem(
        id: parsed.uri,
        title: meta?.title ?? label,
        subtitle: label,
        imageURL: meta?.thumbnailURL,
        kind: parsed.kind,
        addedAt: Date()
      )
      await pinnedLibrary.add(item)
      pinnedItems = await pinnedLibrary.all()
      query = ""
      flashNotice("Закреплено: \(item.title)", duration: 2.0)
    }
  }

  func unpin(_ id: String) {
    pinnedItems.removeAll { $0.id == id }
    Task {
      await pinnedLibrary.remove(id: id)
      pinnedItems = await pinnedLibrary.all()
      if expanded { mergeResults() }
    }
  }

  func clearHistory() {
    lastObservedEntry = nil
    lastObservedDuration = 0
    trackStartedAt = nil
    trackAccumulatedMs = 0
    listeningSummary = ""
    lastPlayedTrack = nil
    Task {
      await listeningHistory.clear()
      await reloadLocalCaches()
    }
    flashNotice("История очищена", duration: 1.8)
  }

  func choose(_ row: Entry) {
    searchIssue = ""
    cancelPendingSubmit()
    if row.id.hasPrefix("pill:search:") {
      let q = String(row.id.dropFirst("pill:search:".count))
      spotify.openSearch(q)
      collapse()
      return
    }
    if row.id.hasPrefix("pill:pin:") {
      let uri = String(row.id.dropFirst("pill:pin:".count))
      if let parsed = SpotifyLinkParser.parseURI(from: uri) {
        pinParsedLink(parsed)
      }
      return
    }
    if row.id.hasPrefix("pill:playlink:") {
      let uri = String(row.id.dropFirst("pill:playlink:".count))
      suppressSkipHUDUntil = Date().addingTimeInterval(3.0)
      if !spotify.isRunning {
        flashNotice("Запускаю Spotify в фоне…", duration: 2.8)
      }
      spotify.playURI(uri)
      collapse()
      return
    }
    if let art = row.image {
      artworkByURI[row.id] = art
    }
    lastCommandAt = Date()
    suppressSkipHUDUntil = Date().addingTimeInterval(3.0)
    if !spotify.isRunning {
      flashNotice("Запускаю Spotify в фоне…", duration: 2.8)
    } else if row.kind == "artist" || row.kind == "album" {
      flashNotice("Включаю \(row.title)…", duration: 2.0)
    }
    spotify.playURI(row.id)
    collapse()
  }

  private func updateAmbientColor(for url: URL?) {
    ambientTask?.cancel()
    guard let url else {
      ambientColor = .white
      ambientPalette = (.white, Color(white: 0.45), Color(white: 0.62))
      artworkImage = nil
      return
    }
    if let cachedImg = artworkImageCache[url] {
      artworkImage = cachedImg
    }
    if let pal = paletteCache[url], artworkImageCache[url] != nil {
      ambientColor = pal.0
      ambientPalette = pal
      return
    }
    ambientTask = Task {
      do {
        let req = URLRequest(url: url, timeoutInterval: 10)
        let (data, _) = try await URLSession.shared.data(for: req)
        try Task.checkCancellation()
        let decodedImage = NSImage(data: data)
        let palette = await Task.detached(priority: .utility) {
          ArtworkPalette.extractPalette(from: data)
        }.value
        try Task.checkCancellation()
        if paletteCache.count >= 120 { paletteCache.removeAll() }
        paletteCache[url] = (palette.primary, palette.secondary, palette.highlight)
        if let decodedImage {
          if artworkImageCache.count >= 30 { artworkImageCache.removeAll() }
          artworkImageCache[url] = decodedImage
        }
        if current?.image == url {
          ambientColor = palette.primary
          ambientPalette = (palette.primary, palette.secondary, palette.highlight)
          if let decodedImage { artworkImage = decodedImage }
        }
      } catch {
        guard !Task.isCancelled else { return }
        if current?.image == url {
          ambientColor = .white
          ambientPalette = (.white, Color(white: 0.45), Color(white: 0.62))
        }
      }
    }
  }
}
