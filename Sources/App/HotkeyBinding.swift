import Carbon.HIToolbox
import Foundation

struct HotkeyBinding: Equatable, Codable, Hashable {
  let keyCode: UInt32
  let modifiers: UInt32
  let displayString: String

  var comboKey: String { "\(modifiers):\(keyCode)" }
}

enum HotkeyAction: String, CaseIterable, Identifiable, Codable {
  case openSearch
  case seekForward
  case seekBackward
  case toggleFullscreen
  case nextTrack
  case previousTrack
  case toggleShuffle

  var id: String { rawValue }

  var isRepeatable: Bool {
    self == .seekForward || self == .seekBackward
  }

  var title: String {
    switch self {
    case .openSearch: return "Поиск (или запуск Spotify)"
    case .seekForward: return "Перемотка вперёд (+5с, удержание)"
    case .seekBackward: return "Перемотка назад (−5с, удержание)"
    case .toggleFullscreen: return "Полноэкранный плеер"
    case .nextTrack: return "Следующий трек"
    case .previousTrack: return "Предыдущий трек"
    case .toggleShuffle: return "Перемешать очередь"
    }
  }

  var defaultBinding: HotkeyBinding? {
    let opt = UInt32(optionKey)
    let ctrlOpt = UInt32(controlKey | optionKey)
    switch self {
    case .openSearch:
      return HotkeyBinding(keyCode: 49, modifiers: opt, displayString: "⌥Space")
    case .seekForward:
      return HotkeyBinding(keyCode: 124, modifiers: opt, displayString: "⌥→")
    case .seekBackward:
      return HotkeyBinding(keyCode: 123, modifiers: opt, displayString: "⌥←")
    case .toggleFullscreen:
      return HotkeyBinding(keyCode: 3, modifiers: ctrlOpt, displayString: "⌃⌥F")
    case .nextTrack, .previousTrack, .toggleShuffle:
      return nil
    }
  }
}
