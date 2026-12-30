import Foundation

struct LyricLine: Identifiable, Equatable {
  let id: Int
  let timeMs: Int
  let text: String
}

enum LyricsState: Equatable {
  case idle
  case loading
  case synced([LyricLine])
  case plain([String])
  case unavailable
}

actor LyricsService {
  private static let maxCacheEntries = 80
  private var cache = [String: LyricsState]()

  func fetch(artist: String, title: String, album: String, durationMs: Int) async -> LyricsState {
    let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanArtist.isEmpty, !cleanTitle.isEmpty else { return .unavailable }

    let primaryArtist =
      cleanArtist.split(separator: ",").first.map {
        $0.trimmingCharacters(in: .whitespacesAndNewlines)
      } ?? cleanArtist
    let cacheKey = "\(primaryArtist.lowercased())|\(cleanTitle.lowercased())|\(durationMs / 1000)"
    if let hit = cache[cacheKey] { return hit }

    let durationSec = max(0, Int((Double(durationMs) / 1000.0).rounded()))
    var fallbackPlain: [String]?

    if let exact = await getExact(
      artist: primaryArtist, title: cleanTitle, album: album, durationSec: durationSec)
    {
      if let syncedRaw = exact["syncedLyrics"] as? String, !syncedRaw.isEmpty {
        let lines = Self.parseLRC(syncedRaw)
        if !lines.isEmpty {
          store(key: cacheKey, state: .synced(lines))
          return .synced(lines)
        }
      }
      if exact["instrumental"] as? Bool == true {
        store(key: cacheKey, state: .unavailable)
        return .unavailable
      }
      if let plainRaw = exact["plainLyrics"] as? String {
        let lines = Self.parsePlain(plainRaw)
        if !lines.isEmpty { fallbackPlain = lines }
      }
    }

    let searchResults = await search(artist: primaryArtist, title: cleanTitle)
    if let bestSynced =
      searchResults
      .filter({ ($0["syncedLyrics"] as? String)?.isEmpty == false })
      .min(by: { lhs, rhs in
        guard durationSec > 0 else { return false }
        let ld = abs((lhs["duration"] as? Double ?? Double(durationSec)) - Double(durationSec))
        let rd = abs((rhs["duration"] as? Double ?? Double(durationSec)) - Double(durationSec))
        return ld < rd
      }),
      let syncedRaw = bestSynced["syncedLyrics"] as? String
    {
      let lines = Self.parseLRC(syncedRaw)
      if !lines.isEmpty {
        store(key: cacheKey, state: .synced(lines))
        return .synced(lines)
      }
    }

    if let fallbackPlain, !fallbackPlain.isEmpty {
      store(key: cacheKey, state: .plain(fallbackPlain))
      return .plain(fallbackPlain)
    }

    if let bestPlain = searchResults.first(where: {
      ($0["plainLyrics"] as? String)?.isEmpty == false
    }),
      let plainRaw = bestPlain["plainLyrics"] as? String
    {
      let lines = Self.parsePlain(plainRaw)
      if !lines.isEmpty {
        store(key: cacheKey, state: .plain(lines))
        return .plain(lines)
      }
    }

    store(key: cacheKey, state: .unavailable)
    return .unavailable
  }

  private func store(key: String, state: LyricsState) {
    if cache.count >= Self.maxCacheEntries { cache.removeAll() }
    cache[key] = state
  }

  static func parseLRC(_ raw: String) -> [LyricLine] {
    guard
      let regex = try? NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#)
    else { return [] }

    var entries = [(timeMs: Int, text: String)]()
    for lineSub in raw.split(whereSeparator: \.isNewline) {
      let line = String(lineSub)
      let nsRange = NSRange(line.startIndex..., in: line)
      let matches = regex.matches(in: line, range: nsRange)
      guard let lastMatch = matches.last,
        let textStart = Range(lastMatch.range, in: line)?.upperBound
      else { continue }
      let text = String(line[textStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { continue }

      for match in matches {
        guard let minRange = Range(match.range(at: 1), in: line),
          let secRange = Range(match.range(at: 2), in: line),
          let mins = Int(line[minRange]),
          let secs = Int(line[secRange])
        else { continue }
        var fracMs = 0
        if match.range(at: 3).location != NSNotFound,
          let fracRange = Range(match.range(at: 3), in: line)
        {
          let rawFrac = String(line[fracRange])
          let padded = rawFrac.padding(toLength: 3, withPad: "0", startingAt: 0)
          fracMs = Int(padded.prefix(3)) ?? 0
        }
        entries.append((mins * 60_000 + secs * 1000 + fracMs, text))
      }
    }

    entries.sort { $0.timeMs < $1.timeMs }
    return entries.enumerated().map { idx, item in
      LyricLine(id: idx, timeMs: item.timeMs, text: item.text)
    }
  }

  static func parsePlain(_ raw: String) -> [String] {
    raw.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  static func activeIndex(in lines: [LyricLine], atMs ms: Int, leadMs: Int = 250) -> Int? {
    let target = ms + leadMs
    var active: Int?
    for (idx, line) in lines.enumerated() {
      if line.timeMs <= target {
        active = idx
      } else {
        break
      }
    }
    return active
  }

  private func getExact(artist: String, title: String, album: String, durationSec: Int) async
    -> [String:
    Any]?
  {
    var comps = URLComponents(string: "https://lrclib.net/api/get")
    var items = [
      URLQueryItem(name: "artist_name", value: artist),
      URLQueryItem(name: "track_name", value: title),
    ]
    if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
    if durationSec > 0 { items.append(URLQueryItem(name: "duration", value: String(durationSec))) }
    comps?.queryItems = items
    guard let url = comps?.url, let data = await fetchData(url: url) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
  }

  private func search(artist: String, title: String) async -> [[String: Any]] {
    var comps = URLComponents(string: "https://lrclib.net/api/search")
    comps?.queryItems = [
      URLQueryItem(name: "track_name", value: title),
      URLQueryItem(name: "artist_name", value: artist),
    ]
    guard let url = comps?.url, let data = await fetchData(url: url) else { return [] }
    return (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
  }

  private func fetchData(url: URL) async -> Data? {
    await HTTP.data(
      for: URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 5))
  }
}
