import Foundation

enum AppInfo {
  static let identifier = Bundle.main.bundleIdentifier ?? "ge.risujkrugi.Pill"
  static let version =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  static let githubRepo =
    (Bundle.main.object(forInfoDictionaryKey: "PillGitHubRepo") as? String ?? "")
    .trimmingCharacters(in: .whitespacesAndNewlines)
  static let updatesConfigured = githubRepo.split(separator: "/").count == 2
  static let supportDirectory = URL.applicationSupportDirectory.appending(path: identifier)
  static let userAgent = "Pill/" + version
}
