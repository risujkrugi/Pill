import Foundation

actor CatalogSearch {
  struct Candidate: Equatable {
    let uri: String
    let kind: String
    let code: String
    let title: String
    let detail: String
  }

  private struct TrackCandidate {
    let title: String
    let artist: String
    let album: String
    let artworkURL: URL?
  }

  private struct ArtistCandidate {
    let name: String
    let artworkURL: URL?
  }

  private struct AlbumCandidate {
    let title: String
    let artist: String
    let artworkURL: URL?
  }

  private struct DeezerResults {
    var tracks = [TrackCandidate]()
    var albums = [AlbumCandidate]()
    var artists = [ArtistCandidate]()
  }

  private static let maxCacheEntries = 80
  private var cache = [String: [Entry]]()
  private var canonicalArtistCache = [String: String]()

  func cached(_ rawQuery: String) -> [Entry]? {
    let key = SearchRanking.normalize(rawQuery)
    guard !key.isEmpty else { return nil }
    return cache[key]
  }

  func search(_ rawQuery: String) async -> [Entry] {
    let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard query.count >= 2 else { return [] }
    let cacheKey = SearchRanking.normalize(query)
    if let hit = cache[cacheKey] { return hit }

    let isCyrillic = SearchRanking.hasCyrillic(query)

    // Stage 1: Deezer + Wikidata Cirrus (+ iTunes KZ for Cyrillic transliteration) in parallel.
    async let deezerTask = Self.searchDeezer(query: query)
    async let wikidataTask = Self.searchWikidataCirrus(query: query, preferRussian: isCyrillic)
    async let itunesTask: (artists: [ArtistCandidate], tracks: [TrackCandidate]) =
      isCyrillic ? Self.searchITunes(query: query) : ([], [])

    let deezer = await deezerTask
    var wikidata = await wikidataTask
    var itunes = await itunesTask

    if !isCyrillic && deezer.tracks.isEmpty && deezer.artists.isEmpty {
      itunes = await Self.searchITunes(query: query)
    }

    // Strict relevance filter on primary Wikidata hits so "kai angel" never keeps "Kacey Musgraves".
    wikidata = wikidata.filter {
      SearchRanking.isRelevant(query: query, title: $0.title, detail: "")
    }

    // Collect canonical artist aliases from Deezer/iTunes for Cyrillic queries or missing artist URIs.
    var artistNames = [String]()
    var artistArtwork = [String: URL]()
    for a in deezer.artists + itunes.artists {
      let norm = SearchRanking.normalize(a.name)
      guard !norm.isEmpty else { continue }
      if artistArtwork[norm] == nil, let art = a.artworkURL {
        artistArtwork[norm] = art
      }
      if !artistNames.contains(where: { SearchRanking.normalize($0) == norm }) {
        artistNames.append(a.name)
      }
    }

    // Fill missing artist URI via targeted Wikidata lookup using exact artist name.
    if !wikidata.contains(where: { $0.kind == "artist" }) {
      for name in artistNames.prefix(2) {
        let extra = await Self.searchWikidataCirrus(query: name, preferRussian: false)
        let verified = extra.filter {
          $0.kind == "artist"
            && (SearchRanking.isRelevant(query: name, title: $0.title, detail: "")
              || SearchRanking.isRelevant(query: query, title: $0.title, detail: ""))
        }
        if let first = verified.first {
          wikidata.append(first)
          break
        }
      }
    }

    // Cache Cyrillic -> canonical Spotify artist spelling (via Wikidata label or oEmbed).
    var latinAliases = [String: String]()
    for item in wikidata where item.kind == "artist" {
      let normTitle = SearchRanking.normalize(item.title)
      if isCyrillic {
        canonicalArtistCache[cacheKey] = item.title
        latinAliases[cacheKey] = item.title
      }
      if !normTitle.isEmpty {
        canonicalArtistCache[normTitle] = item.title
      }
    }
    if isCyrillic && latinAliases[cacheKey] == nil, let firstAlias = artistNames.first {
      latinAliases[cacheKey] = firstAlias
    }

    // Assemble artwork map from tracks/albums/artists.
    for t in deezer.tracks {
      let ak = SearchRanking.normalize(t.artist)
      if artistArtwork[ak] == nil, let art = t.artworkURL { artistArtwork[ak] = art }
    }
    for al in deezer.albums {
      let ak = SearchRanking.normalize(al.artist)
      if artistArtwork[ak] == nil, let art = al.artworkURL { artistArtwork[ak] = art }
    }

    var results = [Entry]()
    var seenURIs = Set<String>()

    for item in wikidata {
      guard seenURIs.insert(item.uri).inserted else { continue }
      let art = artistArtwork[SearchRanking.normalize(item.title)]
      let cleanDetail =
        item.kind == "album"
        ? (deezer.albums.first {
          SearchRanking.normalize($0.title) == SearchRanking.normalize(item.title)
        }?.artist ?? "")
        : (item.kind == "track"
          ? (deezer.tracks.first {
            SearchRanking.normalize($0.title) == SearchRanking.normalize(item.title)
          }?.artist ?? "")
          : "")
      results.append(
        Entry(
          id: item.uri,
          title: item.title,
          detail: cleanDetail,
          image: art,
          source: .catalog
        ))
    }

    // Best-effort oEmbed thumbnail only for resolved Wikidata items missing artwork (first 2).
    for i in results.indices where i < 2 && results[i].image == nil {
      let item = results[i]
      if let meta = await SpotifyOEmbed.fetch(kind: item.kind, code: item.code),
        let thumb = meta.thumbnailURL,
        let url = URL(string: thumb)
      {
        let canonical = item.kind == "artist" ? meta.title : item.title
        if item.kind == "artist" && isCyrillic && !meta.title.isEmpty {
          canonicalArtistCache[cacheKey] = meta.title
          latinAliases[cacheKey] = meta.title
        }
        results[i] = Entry(
          id: item.id,
          title: canonical,
          detail: item.detail,
          album: item.album,
          image: url,
          source: .catalog
        )
      }
    }

    // Stage 2: Build unique track candidates (promote Deezer album hit if /search/track missed, e.g. "фараон дико например").
    var trackPool = [TrackCandidate]()
    var seenTrackKeys = Set<String>()
    func appendTrack(_ tc: TrackCandidate) {
      let key = SearchRanking.normalize(tc.title) + "|" + SearchRanking.normalize(tc.artist)
      guard !key.hasPrefix("|"), seenTrackKeys.insert(key).inserted else { return }
      trackPool.append(tc)
    }
    for t in deezer.tracks { appendTrack(t) }
    for t in itunes.tracks { appendTrack(t) }
    if trackPool.isEmpty, let firstAlbum = deezer.albums.first {
      appendTrack(
        TrackCandidate(
          title: firstAlbum.title,
          artist: firstAlbum.artist,
          album: firstAlbum.title,
          artworkURL: firstAlbum.artworkURL
        ))
    }
    let topTracks = Array(trackPool.prefix(6))

    // Fan out Cyrillic artist + canonical Latin alias in one ListenBrainz Labs batch POST.
    if !topTracks.isEmpty {
      var batchPayload = [[String: String]]()
      var batchOwner = [Int]()
      for (idx, tc) in topTracks.enumerated() {
        batchPayload.append([
          "artist_name": tc.artist,
          "release_name": "",
          "track_name": tc.title,
        ])
        batchOwner.append(idx)

        let normArt = SearchRanking.normalize(tc.artist)
        var altArtist: String?
        if let cached = canonicalArtistCache[normArt],
          SearchRanking.normalize(cached) != normArt
        {
          altArtist = cached
        } else if isCyrillic, let alias = latinAliases[cacheKey],
          SearchRanking.normalize(alias) != normArt
        {
          altArtist = alias
        } else if SearchRanking.hasCyrillic(tc.artist) {
          let tr = SearchRanking.transliterateRU(tc.artist)
          if SearchRanking.normalize(tr) != normArt { altArtist = tr }
        }
        if let alt = altArtist, !alt.isEmpty {
          batchPayload.append([
            "artist_name": alt,
            "release_name": "",
            "track_name": tc.title,
          ])
          batchOwner.append(idx)
        }
      }

      let resolvedIDs = await Self.resolveListenBrainzTracks(payload: batchPayload)
      var trackSpotifyID = [Int: String]()
      for (i, sid) in resolvedIDs.enumerated() {
        guard let sid, !sid.isEmpty, i < batchOwner.count else { continue }
        let owner = batchOwner[i]
        if trackSpotifyID[owner] == nil {
          trackSpotifyID[owner] = sid
        }
      }

      for (idx, tc) in topTracks.enumerated() {
        if let sid = trackSpotifyID[idx] {
          let uri = "spotify:track:\(sid)"
          if seenURIs.insert(uri).inserted {
            results.append(
              Entry(
                id: uri,
                title: tc.title,
                detail: tc.artist,
                album: tc.album,
                image: tc.artworkURL,
                source: .catalog
              ))
          }
        }
      }

      // Only include unresolved fallback track rows if we got fewer than 3 real playable Spotify URIs.
      if results.count < 3 {
        for (idx, tc) in topTracks.prefix(3).enumerated() where trackSpotifyID[idx] == nil {
          let q = "\(tc.artist) \(tc.title)".trimmingCharacters(in: .whitespaces)
          results.append(
            Entry(
              id: "pill:search:\(q)",
              title: tc.title,
              detail: "\(tc.artist) · открыть в Spotify",
              album: tc.album,
              image: tc.artworkURL,
              source: .catalog
            ))
        }
      }
    }

    if cache.count >= Self.maxCacheEntries { cache.removeAll() }
    cache[cacheKey] = results
    return results
  }

  static func parseWikidataEntities(
    _ data: Data, orderedIDs: [String], preferRussian: Bool
  ) -> [Candidate] {
    guard
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let entities = root["entities"] as? [String: Any]
    else { return [] }

    var out = [Candidate]()
    for eid in orderedIDs {
      guard let entity = entities[eid] as? [String: Any],
        let claims = entity["claims"] as? [String: Any]
      else { continue }

      let match: (kind: String, code: String)? = {
        if let code = firstClaimString(in: claims, property: "P1902") {
          return ("artist", code)
        }
        if let code = firstClaimString(in: claims, property: "P2205") {
          return ("album", code)
        }
        if let code = firstClaimString(in: claims, property: "P2207") {
          return ("track", code)
        }
        return nil
      }()
      guard let match, !match.code.isEmpty else { continue }

      let labels = entity["labels"] as? [String: Any]
      let title =
        localizedValue(
          in: labels, first: preferRussian ? "ru" : "en", second: preferRussian ? "en" : "ru")
        ?? eid
      out.append(
        Candidate(
          uri: "spotify:\(match.kind):\(match.code)",
          kind: match.kind,
          code: match.code,
          title: title,
          detail: ""
        ))
    }
    return out
  }

  static func parseListenBrainzResponse(_ data: Data) -> [String?] {
    guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
      return []
    }
    return rows.map { row in
      guard let ids = row["spotify_track_ids"] as? [String], let first = ids.first, !first.isEmpty
      else {
        return nil
      }
      return first
    }
  }

  private static func firstClaimString(in claims: [String: Any], property: String) -> String? {
    guard let items = claims[property] as? [[String: Any]] else { return nil }
    for item in items {
      if let snak = item["mainsnak"] as? [String: Any],
        let datavalue = snak["datavalue"] as? [String: Any],
        let value = datavalue["value"] as? String,
        !value.isEmpty
      {
        return value
      }
    }
    return nil
  }

  private static func localizedValue(in dict: [String: Any]?, first: String, second: String)
    -> String?
  {
    guard let dict else { return nil }
    for lang in [first, second] {
      if let entry = dict[lang] as? [String: Any],
        let value = entry["value"] as? String,
        !value.isEmpty
      {
        return value
      }
    }
    return nil
  }

  private static func searchWikidataCirrus(query: String, preferRussian: Bool) async -> [Candidate]
  {
    let srsearch = "\(query) haswbstatement:P1902|P2205|P2207"
    guard
      let searchURL = HTTP.url(
        "https://www.wikidata.org/w/api.php",
        query: [
          ("action", "query"), ("list", "search"), ("srsearch", srsearch), ("srlimit", "6"),
          ("format", "json"),
        ]),
      let searchData = await fetchData(url: searchURL, timeout: 1.5),
      let root = try? JSONSerialization.jsonObject(with: searchData) as? [String: Any],
      let queryObj = root["query"] as? [String: Any],
      let items = queryObj["search"] as? [[String: Any]]
    else { return [] }

    let ids = items.compactMap { $0["title"] as? String }
    guard !ids.isEmpty else { return [] }
    let joined = ids.joined(separator: "|")
    guard
      let entitiesURL = HTTP.url(
        "https://www.wikidata.org/w/api.php",
        query: [
          ("action", "wbgetentities"), ("ids", joined), ("props", "labels|claims"),
          ("languages", "en|ru"), ("format", "json"),
        ]),
      let entitiesData = await fetchData(url: entitiesURL, timeout: 1.5)
    else { return [] }

    return parseWikidataEntities(entitiesData, orderedIDs: ids, preferRussian: preferRussian)
  }

  private static func searchDeezer(query: String) async -> DeezerResults {
    func endpoint(_ type: String, limit: Int) -> URL? {
      HTTP.url(
        "https://api.deezer.com/search/" + type, query: [("q", query), ("limit", String(limit))])
    }
    guard let tracks = endpoint("track", limit: 6), let albums = endpoint("album", limit: 4),
      let artists = endpoint("artist", limit: 3)
    else { return DeezerResults() }
    async let tracksData = fetchData(url: tracks, timeout: 1.4)
    async let albumsData = fetchData(url: albums, timeout: 1.4)
    async let artistsData = fetchData(url: artists, timeout: 1.4)

    var out = DeezerResults()
    if let data = await tracksData,
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let items = root["data"] as? [[String: Any]]
    {
      out.tracks = items.compactMap { item in
        guard let title = item["title"] as? String, !title.isEmpty,
          let artistObj = item["artist"] as? [String: Any],
          let artist = artistObj["name"] as? String, !artist.isEmpty
        else { return nil }
        let albumObj = item["album"] as? [String: Any]
        let album = albumObj?["title"] as? String ?? ""
        let art = (albumObj?["cover_medium"] as? String).flatMap(URL.init(string:))
        return TrackCandidate(title: title, artist: artist, album: album, artworkURL: art)
      }
    }
    if let data = await albumsData,
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let items = root["data"] as? [[String: Any]]
    {
      out.albums = items.compactMap { item in
        guard let title = item["title"] as? String, !title.isEmpty,
          let artistObj = item["artist"] as? [String: Any],
          let artist = artistObj["name"] as? String, !artist.isEmpty
        else { return nil }
        let art = (item["cover_medium"] as? String).flatMap(URL.init(string:))
        return AlbumCandidate(title: title, artist: artist, artworkURL: art)
      }
    }
    if let data = await artistsData,
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let items = root["data"] as? [[String: Any]]
    {
      out.artists = items.compactMap { item in
        guard let name = item["name"] as? String, !name.isEmpty else { return nil }
        let art = (item["picture_medium"] as? String).flatMap(URL.init(string:))
        return ArtistCandidate(name: name, artworkURL: art)
      }
    }
    return out
  }

  private static func searchITunes(query: String) async -> (
    artists: [ArtistCandidate], tracks: [TrackCandidate]
  ) {
    guard
      let url = HTTP.url(
        "https://itunes.apple.com/search",
        query: [
          ("term", query), ("country", "KZ"), ("media", "music"), ("entity", "song,musicArtist"),
          ("limit", "6"),
        ]),
      let data = await fetchData(url: url, timeout: 1.3),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let items = root["results"] as? [[String: Any]]
    else { return ([], []) }

    var artists = [ArtistCandidate]()
    var tracks = [TrackCandidate]()
    for item in items {
      let wrapper = item["wrapperType"] as? String ?? ""
      let artStr = (item["artworkUrl100"] as? String)?
        .replacingOccurrences(of: "100x100bb", with: "300x300bb")
      let art = artStr.flatMap(URL.init(string:))
      if wrapper == "artist", let name = item["artistName"] as? String, !name.isEmpty {
        artists.append(ArtistCandidate(name: name, artworkURL: art))
      } else if wrapper == "track",
        let title = item["trackName"] as? String, !title.isEmpty,
        let artist = item["artistName"] as? String, !artist.isEmpty
      {
        let album = item["collectionName"] as? String ?? ""
        tracks.append(TrackCandidate(title: title, artist: artist, album: album, artworkURL: art))
        artists.append(ArtistCandidate(name: artist, artworkURL: art))
      }
    }
    return (artists, tracks)
  }

  private static func resolveListenBrainzTracks(payload: [[String: String]]) async -> [String?] {
    guard !payload.isEmpty,
      let url = URL(string: "https://labs.api.listenbrainz.org/spotify-id-from-metadata/json"),
      let body = try? JSONSerialization.data(withJSONObject: payload)
    else { return [] }

    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2.5)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = body
    guard let data = await HTTP.data(for: req) else { return [] }
    return parseListenBrainzResponse(data)
  }

  private static func fetchData(url: URL, timeout: TimeInterval) async -> Data? {
    await HTTP.data(
      for: URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: timeout))
  }
}
