import Foundation

enum PlayingEffect: String, CaseIterable {
  case off
  case bottomBreath
  case centerPulse
  case auroraDrift
  case miniEQ
  case symmetryEQ
  case risingSparks
  case liquidProgress
  case textShimmer
  case splitEdge
  case ambientPool
  case bassKick
  case spinningVinyl
  case vinylBass
  case bassPunch

  var title: String {
    switch self {
    case .off: "Выкл"
    case .bottomBreath: "Дыхание дна"
    case .centerPulse: "Зеркальный импульс"
    case .auroraDrift: "Северное сияние"
    case .miniEQ: "Мини-эквалайзер"
    case .symmetryEQ: "Зеркальный EQ"
    case .risingSparks: "Звуковая пыль"
    case .liquidProgress: "Живой прогресс"
    case .textShimmer: "Блик по тексту"
    case .splitEdge: "Хроматическая грань"
    case .ambientPool: "Лужа света"
    case .bassKick: "Удар баса"
    case .spinningVinyl: "Вращение винила"
    case .vinylBass: "Винил + бас-кик"
    case .bassPunch: "Панч пилюли"
    }
  }

  var needsMeter: Bool {
    self != .off && self != .spinningVinyl
  }

  var isCircularCover: Bool {
    self == .spinningVinyl || self == .vinylBass
  }

  var eqWidth: CGFloat {
    switch self {
    case .miniEQ: 18
    case .symmetryEQ: 24
    default: 0
    }
  }
}

enum PlayingEffectColor: String, CaseIterable {
  case system
  case cover
  case white

  var title: String {
    switch self {
    case .system: "Системный"
    case .cover: "Цвет обложки"
    case .white: "Белый"
    }
  }
}

// Adaptive transient detector: extracts crisp kick spikes from real sub-bass without BPM.
struct BassKickDetector {
  private var slowAverage: Double = 0
  private(set) var kick: Double = 0

  mutating func step(bass: Double) -> Double {
    let clamped = min(max(bass, 0), 1)
    let delta = clamped - slowAverage
    slowAverage += delta * (clamped > slowAverage ? 0.08 : 0.04)
    let threshold = max(0.06, slowAverage * 0.14)
    if delta > threshold {
      let spike = min(1, (delta - threshold * 0.3) * 3.8 + clamped * 0.30)
      kick = max(kick, spike)
    } else {
      kick *= 0.76
      if kick < 0.01 { kick = 0 }
    }
    return kick
  }

  mutating func reset() {
    slowAverage = 0
    kick = 0
  }
}
