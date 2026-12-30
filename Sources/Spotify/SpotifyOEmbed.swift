import Foundation

enum SpotifyOEmbed {
  static func fetch(kind: String, code: String) async -> (title: String, thumbnailURL: String?)? {
    guard
      let url = HTTP.url(
        "https://open.spotify.com/oembed",
        query: [("url", "https://open.spotify.com/\(kind)/\(code)")]),
      let data = await HTTP.data(
        for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let title = json["title"] as? String, !title.isEmpty
    else { return nil }
    return (title, json["thumbnail_url"] as? String)
  }
}
