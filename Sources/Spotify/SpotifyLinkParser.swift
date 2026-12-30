import Foundation

enum SpotifyLinkParser {
  private static let allowedKinds: Set<String> = ["track", "album", "playlist", "artist"]

  static func parseURI(from raw: String) -> (uri: String, kind: String, code: String)? {
    let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty else { return nil }

    // spotify:track:4iV5W9uYEdYUVa79Axb7Rh
    if input.lowercased().hasPrefix("spotify:") {
      let parts = input.split(separator: ":")
      guard parts.count >= 3 else { return nil }
      let kind = String(parts[1]).lowercased()
      let code = String(parts[2]).split(separator: "?").first.map(String.init) ?? ""
      guard allowedKinds.contains(kind), isValidSpotifyID(code) else { return nil }
      return ("spotify:\(kind):\(code)", kind, code)
    }

    // https://open.spotify.com/(intl-xx/)?(track|album|playlist|artist)/<code>(?...)
    let normalized = input.hasPrefix("open.spotify.com/") ? "https://" + input : input
    guard let comps = URLComponents(string: normalized),
      let host = comps.host?.lowercased(),
      host == "open.spotify.com" || host == "play.spotify.com"
    else { return nil }

    var segments = comps.path.split(separator: "/").map(String.init)
    if let first = segments.first, first.lowercased().hasPrefix("intl-") {
      segments.removeFirst()
    }
    guard segments.count >= 2 else { return nil }
    let kind = segments[0].lowercased()
    let code = segments[1]
    guard allowedKinds.contains(kind), isValidSpotifyID(code) else { return nil }
    return ("spotify:\(kind):\(code)", kind, code)
  }

  private static func isValidSpotifyID(_ s: String) -> Bool {
    guard s.count >= 8 && s.count <= 64 else { return false }
    return s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
  }

  // Spotify's AppleScript dictionary documents duration as seconds, though clients report ms.
  static func normalizeDurationMs(_ raw: Int) -> Int {
    guard raw > 0 else { return 0 }
    return raw > 10_000 ? raw : raw * 1000
  }
}
