import Foundation

actor PinnedLibrary {
  private let file: JSONFile<[PinnedItem]>
  private var loaded = false
  private var items = [PinnedItem]()

  init(url: URL = AppInfo.supportDirectory.appending(path: "pinned_v1.json")) {
    file = JSONFile(url: url)
  }

  private func ensureLoaded() {
    guard !loaded else { return }
    loaded = true
    if let saved = file.read() { items = saved }
  }

  private func persist() {
    file.write(items)
  }

  func all() -> [PinnedItem] {
    ensureLoaded()
    return items.sorted { $0.addedAt > $1.addedAt }
  }

  func add(_ item: PinnedItem) {
    ensureLoaded()
    items.removeAll { $0.id == item.id }
    items.insert(item, at: 0)
    persist()
  }

  func remove(id: String) {
    ensureLoaded()
    items.removeAll { $0.id == id }
    persist()
  }

  func clear() {
    loaded = true
    items = []
    file.remove()
  }
}
