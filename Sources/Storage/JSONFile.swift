import Foundation
import OSLog

/// Used only from the actor that owns the corresponding file.
struct JSONFile<Value: Codable> {
  let url: URL

  func read() -> Value? {
    do {
      return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    } catch {
      logFailure("read", error)
      return nil
    }
  }

  func write(_ value: Value) {
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(value).write(to: url, options: .atomic)
    } catch {
      logFailure("write", error)
    }
  }

  func remove() {
    do {
      try FileManager.default.removeItem(at: url)
    } catch CocoaError.fileNoSuchFile {
      return
    } catch {
      logFailure("remove", error)
    }
  }

  private func logFailure(_ operation: String, _ error: Error) {
    let log = Logger(subsystem: AppInfo.identifier, category: "Storage")
    log.error("JSON \(operation, privacy: .public) failed (code \((error as NSError).code))")
  }
}
