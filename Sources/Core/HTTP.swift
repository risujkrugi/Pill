import Foundation

enum HTTP {
  static func url(_ base: String, query: [(String, String)]) -> URL? {
    guard var components = URLComponents(string: base) else { return nil }
    components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
    // Form decoders interpret literal plus signs as spaces.
    components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    return components.url
  }

  static func data(for request: URLRequest) async -> Data? {
    var request = request
    request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        return nil
      }
      return data
    } catch {
      return nil
    }
  }
}
