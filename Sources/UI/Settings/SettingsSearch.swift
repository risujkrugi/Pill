import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
  case general = "Основные"
  case audio = "Звук"
  case stream = "Стрим"
  case hotkeys = "Клавиши"

  var id: String { rawValue }

  var icon: String {
    switch self {
    case .general: return "square.grid.2x2.fill"
    case .audio: return "speaker.wave.2.fill"
    case .stream: return "tv.fill"
    case .hotkeys: return "keyboard.fill"
    }
  }

  var tint: Color {
    switch self {
    case .general: return Color(red: 0.44, green: 0.56, blue: 0.98)
    case .audio: return Color(red: 0.94, green: 0.38, blue: 0.54)
    case .stream: return Color(red: 0.28, green: 0.76, blue: 0.96)
    case .hotkeys: return Color(red: 0.96, green: 0.68, blue: 0.24)
    }
  }
}

struct SettingsSearchItem: Identifiable {
  let id: String
  let title: String
  let tab: SettingsTab
  let synonyms: String

  func score(for tokens: [String]) -> Int {
    let lowerTitle = title.lowercased()
    let haystack = "\(lowerTitle) \(tab.rawValue.lowercased()) \(synonyms.lowercased())"
    guard tokens.allSatisfy({ haystack.contains($0) }) else { return 0 }
    var pts = 1
    for t in tokens {
      if lowerTitle == t {
        pts += 20
      } else if lowerTitle.hasPrefix(t) {
        pts += 12
      } else if lowerTitle.contains(t) {
        pts += 8
      } else {
        pts += 3
      }
    }
    return pts
  }

  static let all: [SettingsSearchItem] = [
    .init(
      id: "s.placement", title: "Положение плеера", tab: .general,
      synonyms: "позиция карта местоположение угол верх низ строка меню notch челка чёлка"),
    .init(
      id: "s.margin", title: "Отступ от края", tab: .general,
      synonyms: "граница расстояние margin padding край экрана"),
    .init(
      id: "s.pinned", title: "Закрепить положение", tab: .general,
      synonyms: "заблокировать фиксация lock pin не двигать"),
    .init(
      id: "s.menuStyle", title: "Форма в строке меню", tab: .general,
      synonyms: "островок капсула notch island capsule стиль верх меню"),
    .init(
      id: "s.solidBlack", title: "Чёрный фон", tab: .general,
      synonyms: "черный рамка стекло прозрачный матовый фон"),
    .init(
      id: "s.titleMode", title: "Название трека", tab: .general,
      synonyms: "имя песни заголовок всегда при наведении выкл title"),
    .init(
      id: "s.artistMode", title: "Исполнитель", tab: .general,
      synonyms: "артист автор группа певец фит всегда при наведении выкл artist"),
    .init(
      id: "s.showTime", title: "Время трека", tab: .general,
      synonyms: "таймер минуты секунды длительность цифры clock time"),
    .init(
      id: "s.showShuffle", title: "Иконка перемешивания", tab: .general,
      synonyms: "шаффл shuffle рандом значок"),
    .init(
      id: "s.showLike", title: "Иконка лайка", tab: .general,
      synonyms: "сердце любимые избранное like heart"),
    .init(
      id: "s.playingEffect", title: "Эффект при игре", tab: .general,
      synonyms:
        "анимация бас кик винил эквалайзер спектр волна искры пыль сияние панч прогресс блик реакция звук визуализатор"
    ),
    .init(
      id: "s.effectColor", title: "Цвет анимации", tab: .general,
      synonyms: "системный обложка белый акцент оттенок color"),
    .init(
      id: "s.progressStyle", title: "Полоса прогресса", tab: .general,
      synonyms: "прогресс полоска бар заливка свечение progress line"),
    .init(
      id: "s.progressColor", title: "Цвет полосы прогресса", tab: .general,
      synonyms: "цвет полоски бар прогресс системный обложка белый приглушенный"),
    .init(
      id: "s.showHUD", title: "Анимация смены трека и статуса", tab: .general,
      synonyms: "вспышка hud плашка переключение перемотка"),
    .init(
      id: "s.showOnPlay", title: "Показывать при воспроизведении", tab: .general,
      synonyms: "видимость скрыть плеер автоматически"),
    .init(
      id: "s.menuBarIcon", title: "Значок в строке меню", tab: .general,
      synonyms: "иконка статус бар трее menubar"),
    .init(
      id: "s.hideFullscreen", title: "Скрывать в полноэкранном режиме", tab: .general,
      synonyms: "фуллскрин fullscreen видео фильмы игры прятать"),
    .init(
      id: "s.timeout", title: "После паузы", tab: .general,
      synonyms:
        "автоскрытие таймаут прятать через секунд минут тусклый приглушать затухание затемнение"),
    .init(
      id: "s.otherTimeout", title: "При другом звуке", tab: .general,
      synonyms: "автоскрытие таймаут чужое аудио видео браузер"),
    .init(
      id: "s.launchAtLogin", title: "Запускать при входе в macOS", tab: .general,
      synonyms: "автозапуск старт система login"),
    .init(
      id: "s.autoLaunchSpotify", title: "Запускать Spotify в фоне", tab: .general,
      synonyms: "спотифай фоновый автозапуск"),
    .init(
      id: "s.updates", title: "Обновления", tab: .general,
      synonyms: "версия проверить скачать github update"),
    .init(
      id: "s.history", title: "История прослушиваний", tab: .general,
      synonyms: "недавнее очистить треки кэш"),
    .init(
      id: "s.autoPause", title: "Пауза при другом звуке", tab: .audio,
      synonyms: "автопауза стоп тикток ютуб видео браузер telegram"),
    .init(
      id: "s.ignoreCalls", title: "Не прерывать на звонки", tab: .audio,
      synonyms: "discord дискорд zoom slack teams facetime войс созвон"),
    .init(
      id: "s.autoResume", title: "Возобновлять воспроизведение", tab: .audio,
      synonyms: "автопродолжение возврат после тишины play resume"),
    .init(
      id: "s.resumeDelay", title: "Задержка возврата", tab: .audio,
      synonyms: "таймер пауза секунды отклик"),
    .init(
      id: "s.audioSources", title: "Источники звука", tab: .audio,
      synonyms: "процессы приложения coreaudio исключения игнор"),
    .init(
      id: "s.streamDisplay", title: "Экран для Discord", tab: .stream,
      synonyms: "стрим трансляция виртуальный дисплей discord дискорд поделиться"),
    .init(
      id: "s.streamVolume", title: "Громкость музыки", tab: .stream,
      synonyms: "звук уровень громче тише volume стрим discord"),
    .init(
      id: "s.streamQuality", title: "Качество", tab: .stream,
      synonyms: "разрешение 480p 720p hd стрим"),
    .init(
      id: "s.hotkeys", title: "Сочетания клавиш", tab: .hotkeys,
      synonyms: "хоткеи горячие кнопки сбросить поиск перемотка фуллскрин перемешать"),
  ]
}
