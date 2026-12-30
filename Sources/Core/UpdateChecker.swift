import AppKit
import Combine
import Foundation

@MainActor final class UpdateChecker: ObservableObject {
  struct ReleaseInfo: Equatable {
    let version: String
    let url: URL
  }

  enum State: Equatable {
    case idle
    case checking
    case noReleases
    case upToDate
    case available(ReleaseInfo)
    case failed
  }

  @Published private(set) var state: State = .idle

  private static let lastCheckKey = "lastUpdateCheckAt"
  private static let autoCheckKey = "checkUpdatesAutomatically"
  private static let checkInterval: TimeInterval = 86_400

  var statusText: String {
    switch state {
    case .idle:
      return "Версия \(AppInfo.version)"
    case .checking:
      return "Проверяю обновления…"
    case .noReleases:
      return "Публичных версий пока нет"
    case .upToDate:
      return "Установлена последняя версия (\(AppInfo.version))"
    case .available(let release):
      return "Доступна версия \(release.version)"
    case .failed:
      return "Не удалось проверить обновления"
    }
  }

  var availableRelease: ReleaseInfo? {
    if case .available(let info) = state { return info }
    return nil
  }

  func check(manual: Bool = false) {
    let repo = AppInfo.githubRepo
    guard AppInfo.updatesConfigured else { return }
    if !manual {
      guard prefs.bool(forKey: Self.autoCheckKey) else { return }
      if let last = prefs.object(forKey: Self.lastCheckKey) as? Date,
        Date().timeIntervalSince(last) < Self.checkInterval
      {
        return
      }
    }
    guard state != .checking,
      let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=100")
    else { return }

    state = .checking
    var request = URLRequest(url: url, timeoutInterval: 10)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

    Task { [weak self] in
      let data = await HTTP.data(for: request)
      guard let self else { return }
      guard let data else {
        self.state = .failed
        return
      }
      self.state = Self.releaseState(data, current: AppInfo.version)
      if self.state != .failed { prefs.set(Date(), forKey: Self.lastCheckKey) }
    }
  }

  func open(_ release: ReleaseInfo) {
    NSWorkspace.shared.open(release.url)
  }

  nonisolated static func isNewer(_ remote: String, than local: String) -> Bool {
    guard let r = parseVersion(remote), let l = parseVersion(local) else { return false }
    let count = max(r.count, l.count)
    for i in 0..<count {
      let rv = i < r.count ? r[i] : 0
      let lv = i < l.count ? l[i] : 0
      if rv != lv { return rv > lv }
    }
    return false
  }

  nonisolated private static func parseVersion(_ raw: String) -> [Int]? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let stripped =
      (trimmed.hasPrefix("v") || trimmed.hasPrefix("V")) ? String(trimmed.dropFirst()) : trimmed
    guard
      let core = stripped.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        .first
    else { return nil }
    let parts = core.split(separator: ".", omittingEmptySubsequences: false)
    guard !parts.isEmpty else { return nil }
    var nums: [Int] = []
    nums.reserveCapacity(parts.count)
    for part in parts {
      guard let n = Int(part), n >= 0 else { return nil }
      nums.append(n)
    }
    return nums
  }

  private struct GHRelease: Decodable {
    struct Asset: Decodable {
      let name: String
      let browserDownloadUrl: URL
    }
    let tagName: String
    let htmlUrl: URL
    let draft: Bool?
    let prerelease: Bool?
    let assets: [Asset]?
  }

  nonisolated static func releaseState(
    _ data: Data, current: String, repo: String = AppInfo.githubRepo
  ) -> State {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let releases = try? decoder.decode([GHRelease].self, from: data) else { return .failed }
    let stable = releases.filter { $0.draft != true && $0.prerelease != true }
    guard !stable.isEmpty else { return .noReleases }
    guard
      let release = stable.filter({ parseVersion($0.tagName) != nil }).max(by: {
        isNewer($1.tagName, than: $0.tagName)
      })
    else { return .failed }
    guard isNewer(release.tagName, than: current) else { return .upToDate }
    let prefix = "https://github.com/\(repo)/releases/"
    let dmg = release.assets?.first {
      $0.name.lowercased().hasSuffix(".dmg")
        && $0.browserDownloadUrl.absoluteString.hasPrefix(prefix + "download/")
    }
    let url = dmg?.browserDownloadUrl ?? release.htmlUrl
    guard url.absoluteString.hasPrefix(prefix) else { return .failed }
    let version = release.tagName
    return .available(
      ReleaseInfo(
        version: version.lowercased().hasPrefix("v") ? String(version.dropFirst()) : version,
        url: url))
  }
}
