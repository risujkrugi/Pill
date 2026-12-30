import Foundation

let prefs = UserDefaults.standard

func clock(_ ms: Int) -> String {
  String(format: "%d:%02d", max(0, ms) / 60000, max(0, ms) / 1000 % 60)
}

enum EntrySource: String, Equatable, Hashable {
  case local
  case pinned
  case catalog
  case action
}

enum PlayerPresentation: Equatable {
  case strip
  case fullscreen
}

struct Entry: Identifiable, Equatable, Hashable {
  let id: String
  let title: String
  let detail: String
  let album: String
  let image: URL?
  let durationMs: Int
  let source: EntrySource

  var code: String { String(id.split(separator: ":").last ?? "") }

  var kind: String {
    let parts = id.split(separator: ":")
    guard parts.first == "spotify", parts.count >= 3 else { return String(parts.first ?? "") }
    return String(parts[1])
  }

  init(
    id: String,
    title: String,
    detail: String = "",
    album: String = "",
    image: URL? = nil,
    durationMs: Int = 0,
    source: EntrySource = .local
  ) {
    self.id = id
    self.title = title
    self.detail = detail
    self.album = album
    self.image = image
    self.durationMs = durationMs
    self.source = source
  }
}

struct PinnedItem: Identifiable, Codable, Equatable, Hashable {
  let id: String
  var title: String
  var subtitle: String
  var imageURL: String?
  var kind: String
  var addedAt: Date

  var asEntry: Entry {
    Entry(
      id: id,
      title: title,
      detail: subtitle,
      image: imageURL.flatMap(URL.init(string:)),
      source: .pinned
    )
  }
}

struct Playback: Equatable {
  let device: String
  let track: String
  let playing: Bool
  let position: Int

  func matchesHeld(_ other: Playback) -> Bool {
    device == other.device
      && track == other.track
      && !other.playing
      && abs(other.position - position) <= 2500
  }
}
