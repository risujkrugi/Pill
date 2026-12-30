import Foundation

struct ArtistAffinity: Codable, Equatable {
  let id: String
  var name: String
  var plays: Int
  var skips: Int
  var likes: Int
  var lastPlayedAt: Date

  var score: Double {
    max(0.1, Double(plays) * 1.5 + Double(likes) * 3.0 - Double(skips) * 0.7)
  }
}

struct TrackAffinity: Codable, Equatable {
  let uri: String
  var name: String
  var artistIds: [String]
  var artistNames: [String: String]
  var album: String
  // Retain the on-disk v1 fields so older builds can read updated history.
  var date: String
  var artworkURL: String?
  var durationMs: Int
  var popularity: Int
  var plays: Int
  var skips: Int
  var liked: Bool
  var lastPlayedAt: Date

  var entry: Entry {
    Entry(
      id: uri, title: name.isEmpty ? "Spotify" : name,
      detail: artistIds.compactMap { artistNames[$0] }.joined(separator: ", "),
      album: album, image: artworkURL.flatMap(URL.init(string:)), durationMs: durationMs)
  }

  var score: Double {
    max(0.1, Double(plays) * 1.4 + (liked ? 2.5 : 0) - Double(skips) * 0.8)
  }
}

struct ListeningSnapshot: Codable, Equatable {
  var artists: [String: ArtistAffinity]
  var tracks: [String: TrackAffinity]

  static let empty = ListeningSnapshot(artists: [:], tracks: [:])
}

actor ListeningHistory {
  static let maxTracks = 800
  static let maxArtists = 250

  private let file: JSONFile<ListeningSnapshot>
  private var loaded = false
  private var snapshot = ListeningSnapshot.empty

  init(url: URL = AppInfo.supportDirectory.appending(path: "listening_history_v1.json")) {
    file = JSONFile(url: url)
  }

  private func ensureLoaded() {
    guard !loaded else { return }
    loaded = true
    if let saved = file.read() { snapshot = saved }
  }

  private func persist() {
    trimIfNeeded()
    file.write(snapshot)
  }

  private func trimIfNeeded() {
    if snapshot.tracks.count > Self.maxTracks {
      let keep = snapshot.tracks.sorted {
        if $0.value.liked != $1.value.liked { return $0.value.liked }
        return $0.value.lastPlayedAt > $1.value.lastPlayedAt
      }.prefix(Self.maxTracks)
      snapshot.tracks = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }
    if snapshot.artists.count > Self.maxArtists {
      let keep = snapshot.artists.sorted {
        $0.value.score == $1.value.score
          ? $0.value.lastPlayedAt > $1.value.lastPlayedAt
          : $0.value.score > $1.value.score
      }.prefix(Self.maxArtists)
      snapshot.artists = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }
  }

  private func ensureTrack(_ entry: Entry, popularity: Int? = nil, now: Date) -> TrackAffinity {
    let name = entry.detail.trimmingCharacters(in: .whitespacesAndNewlines)
    var track =
      snapshot.tracks[entry.id]
      ?? TrackAffinity(
        uri: entry.id,
        name: entry.title,
        artistIds: [],
        artistNames: [:],
        album: entry.album,
        date: "",
        artworkURL: entry.image?.absoluteString,
        durationMs: entry.durationMs,
        popularity: popularity ?? 50,
        plays: 0,
        skips: 0,
        liked: false,
        lastPlayedAt: now
      )
    if !entry.title.isEmpty { track.name = entry.title }
    if !name.isEmpty {
      let key = name.lowercased()
      track.artistIds = [key]
      track.artistNames[key] = name
    }
    if !entry.album.isEmpty { track.album = entry.album }
    if let art = entry.image?.absoluteString, !art.isEmpty { track.artworkURL = art }
    if entry.durationMs > 0 { track.durationMs = entry.durationMs }
    if let pop = popularity { track.popularity = pop }
    track.lastPlayedAt = now
    return track
  }

  func recordObserved(entry: Entry, popularity: Int? = nil, now: Date = Date()) {
    guard entry.id.hasPrefix("spotify:track:") else { return }
    ensureLoaded()
    snapshot.tracks[entry.id] = ensureTrack(entry, popularity: popularity, now: now)
    recordArtist(entry, now: now)
    persist()
  }

  private func recordArtist(_ entry: Entry, play: Bool = false, skip: Bool = false, now: Date) {
    let name = entry.detail.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    let key = name.lowercased()
    var artist =
      snapshot.artists[key]
      ?? ArtistAffinity(
        id: key, name: name, plays: 0, skips: 0, likes: 0, lastPlayedAt: now)
    artist.name = name
    if play { artist.plays += 1 }
    if skip { artist.skips += 1 }
    artist.lastPlayedAt = now
    snapshot.artists[key] = artist
  }

  func recordSession(
    entry: Entry, listenedMs: Int, durationMs: Int, now: Date = Date()
  ) {
    guard entry.id.hasPrefix("spotify:track:") else { return }
    let countedPlay =
      listenedMs >= 25_000 || (durationMs > 0 && Double(listenedMs) / Double(durationMs) >= 0.35)
    let countedSkip =
      !countedPlay && durationMs >= 30_000 && listenedMs > 1_000 && listenedMs < 10_000
    guard countedPlay || countedSkip else { return }

    ensureLoaded()
    var track = ensureTrack(entry, now: now)
    if countedPlay { track.plays += 1 }
    if countedSkip { track.skips += 1 }
    snapshot.tracks[entry.id] = track

    recordArtist(entry, play: countedPlay, skip: countedSkip, now: now)
    persist()
  }

  func recentEntries(limit: Int = 20) -> [Entry] {
    ensureLoaded()
    return snapshot.tracks.values.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
      .prefix(max(0, limit)).map(\.entry)
  }

  func artistAffinities() -> [String: Double] {
    ensureLoaded()
    var map = [String: Double]()
    for artist in snapshot.artists.values {
      let key = SearchRanking.normalize(artist.name)
      guard !key.isEmpty else { continue }
      map[key] = max(map[key] ?? 0, artist.score)
    }
    return map
  }

  func search(_ query: String, limit: Int = 10) -> [Entry] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return recentEntries(limit: limit) }
    ensureLoaded()
    let matched = snapshot.tracks.values.filter { t in
      var fields = [t.name, t.album]
      fields.append(contentsOf: t.artistNames.values)
      return SearchRanking.matchesTokens(query: trimmed, fields: fields)
    }.sorted {
      $0.score == $1.score ? $0.lastPlayedAt > $1.lastPlayedAt : $0.score > $1.score
    }
    return matched.prefix(max(0, limit)).map(\.entry)
  }

  func summary() -> String {
    ensureLoaded()
    let tracks = snapshot.tracks.count
    guard tracks > 0 else { return "" }
    let word: String
    switch (tracks % 100, tracks % 10) {
    case (11...14, _): word = "треков"
    case (_, 1): word = "трек"
    case (_, 2...4): word = "трека"
    default: word = "треков"
    }
    return "\(tracks) \(word)"
  }

  func clear() {
    loaded = true
    snapshot = .empty
    file.remove()
  }
}
