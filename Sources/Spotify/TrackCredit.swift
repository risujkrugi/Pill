import Foundation

struct TrackCredit {
  let title: String
  let names: String

  init(_ raw: String, _ artist: String, extra: [String] = []) {
    var label = raw
    var names = artist.components(separatedBy: ", ")
    if extra.count > 1
      && [", ", " & ", "; "].contains(where: {
        extra.joined(separator: $0).lowercased() == artist.lowercased()
      })
    {
      names = extra
    } else {
      names += extra
    }
    let pattern =
      #"(?i)\s+(?:[\[(](?:feat(?:uring)?|ft|фит|with)\.?\s+([^\])]+)[\])]|(?:feat(?:uring)?|ft|фит)\.?\s+(.+)$)"#
    if let regex = try? NSRegularExpression(pattern: pattern) {
      for match in regex.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).reversed() {
        let group = match.range(at: 1).location == NSNotFound ? 2 : 1
        if let range = Range(match.range(at: group), in: raw) {
          let guests = String(raw[range]).components(separatedBy: ", ")
          names += guests.filter { name in
            !name.components(separatedBy: " & ").allSatisfy { part in
              names.contains { $0.caseInsensitiveCompare(part) == .orderedSame }
            }
          }
          label = (label as NSString).replacingCharacters(in: match.range, with: "")
        }
      }
    }
    var seen = Set<String>()
    self.names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.joined(separator: ", ")
    title = label.isEmpty ? raw : label
  }

  static func parse(_ html: String, id: String) -> [String] {
    guard let start = html.range(of: #"id="__NEXT_DATA__""#),
      let body = html[start.upperBound...].firstIndex(of: ">"),
      let end = html[body...].range(of: "</script>"),
      let root = try? JSONSerialization.jsonObject(
        with: Data(html[html.index(after: body)..<end.lowerBound].utf8)) as? [String: Any],
      let entity = ["props", "pageProps", "state", "data", "entity"].reduce(
        Optional(root), { $0?[$1] as? [String: Any] }),
      entity["uri"] as? String == id
        || entity["id"] as? String == id.components(separatedBy: ":").last,
      let artists = entity["artists"] as? [[String: Any]]
    else { return [] }
    return artists.compactMap { $0["name"] as? String }
  }

  static func fetch(_ id: String) async -> [String] {
    guard let parsed = SpotifyLinkParser.parseURI(from: id), parsed.kind == "track",
      let url = URL(string: "https://open.spotify.com/embed/track/" + parsed.code)
    else { return [] }
    var request = URLRequest(url: url, timeoutInterval: 5)
    request.httpShouldHandleCookies = false
    guard let data = await HTTP.data(for: request),
      let html = String(data: data, encoding: .utf8)
    else { return [] }
    return parse(html, id: id)
  }
}
