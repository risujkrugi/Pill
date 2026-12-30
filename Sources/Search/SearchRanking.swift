import Foundation

enum SearchRanking {
  private static let ruToLat: [Character: String] = [
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e",
    "ж": "zh", "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m",
    "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
    "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sch",
    "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
  ]

  static func normalize(_ s: String) -> String {
    let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
      .replacingOccurrences(of: "ё", with: "e")
    var out = ""
    var lastWasSpace = true
    for ch in folded {
      if ch.isLetter || ch.isNumber {
        out.append(ch)
        lastWasSpace = false
      } else if !lastWasSpace {
        out.append(" ")
        lastWasSpace = true
      }
    }
    return out.trimmingCharacters(in: .whitespaces)
  }

  static func hasCyrillic(_ s: String) -> Bool {
    s.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
  }

  static func transliterateRU(_ s: String) -> String {
    var out = ""
    for ch in s.lowercased() {
      if let mapped = ruToLat[ch] {
        out += mapped
      } else {
        out.append(ch)
      }
    }
    return out
  }

  // Phonetic RU->EN variant (e.g. "фараон" -> "pharaoh" / "faraon") for strict Cyrillic alias checks.
  private static func latinVariants(for query: String) -> [String] {
    let base = normalize(query)
    guard !base.isEmpty else { return [] }
    guard hasCyrillic(query) else { return [base] }
    let t = normalize(transliterateRU(base))
    var variants = [base]
    if !t.isEmpty && t != base { variants.append(t) }
    let ph = t.replacingOccurrences(of: "f", with: "ph")
    if !ph.isEmpty && ph != t { variants.append(ph) }
    let k = t.replacingOccurrences(of: "k", with: "c")
    if !k.isEmpty && k != t { variants.append(k) }
    return variants
  }

  static func matchesTokens(query: String, fields: [String]) -> Bool {
    let tokens = normalize(query).split(separator: " ").map(String.init)
    guard !tokens.isEmpty else { return false }
    let haystack = normalize(fields.joined(separator: " "))
    guard !haystack.isEmpty else { return false }
    return tokens.allSatisfy { haystack.contains($0) }
  }

  static func isRelevant(query: String, title: String, detail: String, album: String = "") -> Bool {
    let cleanQ = normalize(query)
    guard !cleanQ.isEmpty else { return false }
    let cleanTitle = normalize(title)
    let cleanDetail = normalize(detail)
    let cleanAlbum = normalize(album)
    let haystack = [cleanTitle, cleanDetail, cleanAlbum].filter { !$0.isEmpty }.joined(
      separator: " ")
    guard !haystack.isEmpty else { return false }
    let hayWords = haystack.split(separator: " ").map(String.init)

    for variant in latinVariants(for: query) {
      let qTokens = variant.split(separator: " ").map(String.init)
      guard !qTokens.isEmpty else { continue }
      if qTokens.allSatisfy({ haystack.contains($0) }) { return true }
      // For multi-word queries like "kai angel", require every token to match a word prefix cleanly.
      if qTokens.count >= 2 {
        let allPrefixes = qTokens.allSatisfy { tok in
          hayWords.contains { $0.hasPrefix(tok) || (tok.count >= 4 && $0.contains(tok)) }
        }
        if allPrefixes { return true }
      } else if let only = qTokens.first, only.count >= 3 {
        if hayWords.contains(where: { $0.hasPrefix(only) }) { return true }
        // Handle phonetic single-word Russian translit (e.g. "faraon" vs "pharaoh", "skriptonit" vs "skryptonite").
        if hasCyrillic(query),
          hayWords.contains(where: { phoneticSkeleton($0) == phoneticSkeleton(only) })
        {
          return true
        }
        if hasCyrillic(query),
          hayWords.contains(where: { editDistance($0, only) <= (only.count >= 6 ? 2 : 1) })
        {
          return true
        }
      }
    }
    return false
  }

  private static func phoneticSkeleton(_ s: String) -> String {
    normalize(s)
      .replacingOccurrences(of: "ph", with: "f")
      .replacingOccurrences(of: "y", with: "i")
      .replacingOccurrences(of: "c", with: "k")
      .replacingOccurrences(of: "oo", with: "u")
  }

  private static func editDistance(_ a: String, _ b: String) -> Int {
    let s1 = Array(a)
    let s2 = Array(b)
    if s1.isEmpty { return s2.count }
    if s2.isEmpty { return s1.count }
    if abs(s1.count - s2.count) > 2 { return 3 }
    var prev = Array(0...s2.count)
    for (i, c1) in s1.enumerated() {
      var curr = [i + 1]
      curr.reserveCapacity(s2.count + 1)
      for (j, c2) in s2.enumerated() {
        let cost = c1 == c2 ? 0 : 1
        curr.append(min(curr[j] + 1, prev[j + 1] + 1, prev[j] + cost))
      }
      prev = curr
    }
    return prev[s2.count]
  }

  static func mergeAndRank(
    query: String,
    pins: [Entry],
    history: [Entry],
    remote: [Entry],
    artistAffinities: [String: Double]
  ) -> [Entry] {
    let normQ = normalize(query)
    let qTokens = normQ.split(separator: " ").map(String.init)
    guard !normQ.isEmpty else { return pins + history }

    let filteredRemote = remote.filter { item in
      // Allow verified alias-resolved artist/track hits only if they pass strict relevance.
      isRelevant(query: query, title: item.title, detail: item.detail, album: item.album)
    }

    var byID = [String: Entry]()
    var orderedIDs = [String]()
    var localTrackKeys = Set<String>()

    func insertOrEnrich(_ entry: Entry) {
      if let existing = byID[entry.id] {
        let merged = Entry(
          id: existing.id,
          title: existing.title.isEmpty ? entry.title : existing.title,
          detail: existing.detail.isEmpty ? entry.detail : existing.detail,
          album: existing.album.isEmpty ? entry.album : existing.album,
          image: existing.image ?? entry.image,
          durationMs: existing.durationMs > 0 ? existing.durationMs : entry.durationMs,
          source: existing.source
        )
        byID[entry.id] = merged
        return
      }
      if entry.kind == "track" {
        let primaryArtist = normalize(
          entry.detail.split(separator: ",").first.map(String.init) ?? entry.detail)
        let key = normalize(entry.title) + "|" + primaryArtist
        if entry.source == .catalog && localTrackKeys.contains(key) { return }
        if entry.source == .local || entry.source == .pinned { localTrackKeys.insert(key) }
      }
      byID[entry.id] = entry
      orderedIDs.append(entry.id)
    }

    for e in pins { insertOrEnrich(e) }
    for e in history { insertOrEnrich(e) }
    for e in filteredRemote { insertOrEnrich(e) }

    func score(_ entry: Entry) -> Double {
      let title = normalize(entry.title)
      let detail = normalize(entry.detail)
      let album = normalize(entry.album)
      let combined = [title, detail, album].filter { !$0.isEmpty }.joined(separator: " ")

      var s = 0.0
      if title == normQ {
        s += 100
      } else if title.hasPrefix(normQ) {
        s += 75
      } else if title.split(separator: " ").contains(where: { $0.hasPrefix(normQ) }) {
        s += 60
      } else if detail == normQ {
        s += 55
      } else if title.contains(normQ) {
        s += 45
      } else if qTokens.count >= 2 && qTokens.allSatisfy({ combined.contains($0) }) {
        s += 50
      } else if !album.isEmpty && album.contains(normQ) {
        s += 40
      } else if combined.contains(normQ) {
        s += 20
      } else {
        // Cyrillic translit match
        s += 38
      }

      if entry.kind == "artist" && (title == normQ || hasCyrillic(query)) { s += 14 }
      if entry.kind == "album" && title == normQ { s += 10 }
      if entry.kind == "track" && qTokens.count >= 2
        && qTokens.allSatisfy({ combined.contains($0) })
      {
        s += 16
      }

      // Strongly prefer directly playable spotify:* URIs over unresolved fallback rows.
      if entry.id.hasPrefix("spotify:") {
        s += 22
      } else if entry.id.hasPrefix("pill:search:") {
        s -= 30
      }

      switch entry.source {
      case .pinned: s += 30
      case .local: s += 16
      case .catalog, .action: break
      }

      let artistKey =
        entry.kind == "artist"
        ? title
        : normalize(
          entry.detail.split(separator: ",").first.map(String.init) ?? entry.detail)
      if let aff = artistAffinities[artistKey], aff > 0 {
        s += min(15, aff * 1.5)
      }
      return s
    }

    let ranked = orderedIDs.compactMap { byID[$0] }.enumerated().sorted { lhs, rhs in
      let ls = score(lhs.element)
      let rs = score(rhs.element)
      if ls == rs { return lhs.offset < rhs.offset }
      return ls > rs
    }.map(\.element)

    return Array(ranked.prefix(10))
  }
}
