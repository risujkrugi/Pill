import AppKit
import ServiceManagement
import SwiftUI

private let timeoutSteps = [0, 5, 10, 15, 30, 60, 120, 300]

// MARK: - SettingsView

struct SettingsView: View {
  @ObservedObject var p: Player
  let host: Host
  @ObservedObject private var sound: StreamSound
  @ObservedObject private var audio: AutoPause
  @ObservedObject private var shortcuts: Hotkeys
  @ObservedObject private var updater: UpdateChecker
  @ObservedObject private var dropdowns = DropdownCoordinator.shared

  init(p: Player, host: Host) {
    self.p = p
    self.host = host
    sound = host.streamSound
    audio = p.autoPause
    shortcuts = host.hotkeys
    updater = host.updater
  }

  @State private var tab: SettingsTab = .general
  @State private var hoveredTab: SettingsTab?
  @State private var hoveredSearchID: String?
  @State private var scrollRequest: (id: UUID, tab: SettingsTab)?
  @State private var firstVisible: SettingsTab? = .general
  @State private var atBottom = false
  @State private var spotifyHover = false
  @State private var query = ""
  @FocusState private var searchFocused: Bool
  @Namespace private var selection
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
  @AppStorage("panelInMenuBar") private var inMenuBar = true
  @AppStorage("stripMenuStyle") private var stripMenuStyle = "notch"
  @AppStorage("stripSolidBlack") private var stripSolidBlack = true
  @AppStorage("stripTitleMode") private var stripTitleMode = StripTextVisibility.always.rawValue
  @AppStorage("stripArtistMode") private var stripArtistMode = StripTextVisibility.always.rawValue
  @AppStorage("stripShowTime") private var stripShowTime = true
  @AppStorage("stripShowShuffle") private var stripShowShuffle = true
  @AppStorage("stripShowLike") private var stripShowLike = true
  @AppStorage("stripPlayingEffect") private var stripPlayingEffect = PlayingEffect.off.rawValue
  @AppStorage("stripEffectColor") private var stripEffectColor = PlayingEffectColor.system.rawValue
  @AppStorage("stripProgressStyle") private var stripProgressStyle = StripProgressStyle.line
    .rawValue
  @AppStorage("stripProgressColor") private var stripProgressColor = StripProgressColor.system
    .rawValue
  @AppStorage("stripShowHUD") private var stripShowHUD = true
  @State private var showOnPlay = true
  @State private var isPinned = false
  @AppStorage("panelPreset") private var position: Int = -2
  @State private var hideFullscreen = true
  @State private var autoLaunchSpotify = true
  @State private var launchAtLogin = false
  @State private var loginError = ""

  @AppStorage("pauseMode") private var pauseMode = PauseMode.hide
  @AppStorage("dimTimeout") private var dimTimeout = 300
  @AppStorage("timeout") private var timeout = 0
  @AppStorage("otherTimeout") private var otherTimeout = 5
  @AppStorage("autoPause") private var autoPause = true
  @AppStorage("autoResume") private var autoResume = true
  @AppStorage("autoPauseIgnoreCalls") private var ignoreCalls = true
  @AppStorage("checkUpdatesAutomatically") private var autoCheckUpdates = true
  @AppStorage("resumeDelay") private var resumeDelay = 0.55
  @AppStorage("panelMargin") private var margin = 6

  @State private var recordingAction: HotkeyAction?
  @State private var keyMonitor: Any?

  private static let spotifyAppIcon = PillBrand.spotifyIcon(size: 24)

  private func syncHostState() {
    showOnPlay = host.enabled
    isPinned = host.pinned
    hideFullscreen = host.hideInFullscreen
    autoLaunchSpotify = host.autoLaunchSpotify
    launchAtLogin = SMAppService.mainApp.status == .enabled
  }

  private func setLaunchAtLogin(_ enabled: Bool) {
    do {
      let service = SMAppService.mainApp
      if enabled {
        try service.register()
      } else {
        try service.unregister()
      }
      launchAtLogin = service.status == .enabled
      loginError = ""
    } catch {
      launchAtLogin = SMAppService.mainApp.status == .enabled
      loginError = error.localizedDescription
    }
  }

  private func startRecording(_ action: HotkeyAction) {
    DropdownCoordinator.shared.closeImmediate()
    stopRecording()
    searchFocused = false
    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.76)) {
      recordingAction = action
    }
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard event.window is PillSettingsWindow, let target = recordingAction else { return event }
      let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

      if event.keyCode == 53 && mods.isEmpty {
        stopRecording()
        return nil
      }

      if (event.keyCode == 51 || event.keyCode == 117) && mods.isEmpty {
        shortcuts.update(target, binding: nil)
        stopRecording()
        return nil
      }

      if let combo = Hotkeys.binding(from: event) {
        shortcuts.update(target, binding: combo)
        stopRecording()
        return nil
      }

      return nil
    }
  }

  private func stopRecording() {
    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78)) {
      recordingAction = nil
    }
    if let monitor = keyMonitor {
      NSEvent.removeMonitor(monitor)
      keyMonitor = nil
    }
  }

  private func conflict(for action: HotkeyAction) -> Bool {
    guard let mine = shortcuts.bindings[action] else { return false }
    return shortcuts.bindings.contains { other, binding in
      other != action && binding.comboKey == mine.comboKey
    }
  }

  private func timeoutLabel(_ seconds: Int) -> String {
    if seconds == 0 { return "Выкл" }
    if seconds < 60 { return "\(seconds) с" }
    return "\(seconds / 60) мин"
  }

  private func pauseSlider(_ title: String, _ seconds: Binding<Int>) -> some View {
    WideSliderRow(
      title: title, value: timeoutStepBinding(seconds),
      range: 0...Double(timeoutSteps.count - 1), step: 1, label: timeoutLabel(seconds.wrappedValue))
  }

  private func timeoutStepBinding(_ target: Binding<Int>) -> Binding<Double> {
    Binding(
      get: {
        let cur = target.wrappedValue
        if let idx = timeoutSteps.firstIndex(of: cur) { return Double(idx) }
        return Double(
          timeoutSteps.enumerated().min(by: { abs($0.1 - cur) < abs($1.1 - cur) })?.0 ?? 0)
      },
      set: { raw in
        let idx = max(0, min(timeoutSteps.count - 1, Int(raw.rounded())))
        let next = timeoutSteps[idx]
        if target.wrappedValue != next {
          target.wrappedValue = next
          host.pausePreferencesChanged()
        }
      }
    )
  }

  // MARK: - Sidebar

  private func navigate(_ item: SettingsTab) {
    DropdownCoordinator.shared.closeImmediate()
    stopRecording()
    searchFocused = false
    query = ""
    withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
      tab = item
    }
    scrollRequest = (UUID(), item)
  }

  private func jumpTo(_ setting: SettingsSearchItem) {
    DropdownCoordinator.shared.closeImmediate()
    stopRecording()
    searchFocused = false
    query = ""
    withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
      tab = setting.tab
    }
    scrollRequest = (UUID(), setting.tab)
  }

  private var searchResults: [SettingsSearchItem] {
    let tokens =
      query
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .split(separator: " ")
      .map(String.init)
    guard !tokens.isEmpty else { return [] }
    return SettingsSearchItem.all
      .filter { $0.id != "s.updates" || AppInfo.updatesConfigured }
      .compactMap { item -> (SettingsSearchItem, Int)? in
        let s = item.score(for: tokens)
        return s > 0 ? (item, s) : nil
      }
      .sorted { $0.1 > $1.1 }
      .prefix(8)
      .map(\.0)
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        Image(systemName: "magnifyingglass.circle.fill")
          .font(.system(size: 14, weight: .semibold, design: .rounded))
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(SettingsPalette.label.opacity(searchFocused ? 0.88 : 0.46))
        TextField("Поиск настроек…", text: $query)
          .textFieldStyle(.plain)
          .focused($searchFocused)
          .onSubmit {
            if let hit = searchResults.first { jumpTo(hit) }
          }
          .onExitCommand {
            query = ""
            searchFocused = false
          }
        if !query.isEmpty {
          Button {
            query = ""
            searchFocused = true
          } label: {
            Image(systemName: "xmark.circle.fill")
              .font(.system(size: 13, weight: .semibold, design: .rounded))
              .foregroundStyle(SettingsPalette.label.opacity(0.48))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Очистить поиск")
        }
      }
      .font(.system(size: 12))
      .padding(.horizontal, 10)
      .frame(height: 30)
      .background(
        searchFocused ? SettingsPalette.activeRow : SettingsPalette.cardBg,
        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
      )
      .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: searchFocused)

      let isSearching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      Text(isSearching ? (searchResults.isEmpty ? "Ничего не найдено" : "Настройки") : "Разделы")
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .foregroundStyle(SettingsPalette.label.opacity(0.38))
        .padding(.horizontal, 10)
        .padding(.top, 16)
        .padding(.bottom, 6)

      if isSearching {
        VStack(spacing: 2) {
          ForEach(searchResults) { hit in
            let isHover = hoveredSearchID == hit.id
            Button {
              jumpTo(hit)
            } label: {
              HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                  .fill(hit.tab.tint.opacity(0.18))
                  .frame(width: 22, height: 22)
                  .overlay {
                    Image(systemName: hit.tab.icon)
                      .font(.system(size: 10, weight: .semibold, design: .rounded))
                      .foregroundStyle(hit.tab.tint)
                  }
                VStack(alignment: .leading, spacing: 0.5) {
                  Text(hit.title)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(SettingsPalette.label.opacity(0.94))
                    .lineLimit(1)
                  Text(hit.tab.rawValue)
                    .font(.system(size: 10))
                    .foregroundStyle(SettingsPalette.label.opacity(0.42))
                }
                Spacer(minLength: 0)
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 5)
              .background(
                isHover ? SettingsPalette.activeRow : .clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
              )
              .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .focusEffectDisabled()
            .onHover { inside in
              if inside {
                hoveredSearchID = hit.id
              } else if hoveredSearchID == hit.id {
                hoveredSearchID = nil
              }
            }
          }
        }
      } else {
        VStack(spacing: 3) {
          ForEach(SettingsTab.allCases) { item in
            let active = tab == item
            let isHover = hoveredTab == item
            Button {
              navigate(item)
            } label: {
              HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                  .fill(item.tint.opacity(active ? 0.24 : (isHover ? 0.18 : 0.13)))
                  .frame(width: 24, height: 24)
                  .overlay {
                    Image(systemName: item.icon)
                      .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                      .foregroundStyle(item.tint.opacity(active ? 1.0 : 0.86))
                  }
                Text(item.rawValue)
                  .font(.system(size: 12.5, weight: active ? .semibold : .medium, design: .rounded))
                  .foregroundStyle(SettingsPalette.label.opacity(active ? 0.98 : 0.78))
                Spacer(minLength: 0)
              }
              .padding(.horizontal, 9)
              .frame(height: 34)
              .background {
                if active {
                  RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(SettingsPalette.activeRow)
                    .matchedGeometryEffect(id: "highlight", in: selection)
                } else if isHover {
                  RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(SettingsPalette.label.opacity(0.04))
                }
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .focusEffectDisabled()
            .accessibilityAddTraits(active ? .isSelected : [])
            .onHover { inside in
              withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                if inside { hoveredTab = item } else if hoveredTab == item { hoveredTab = nil }
              }
            }
          }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80), value: tab)
      }

      Spacer(minLength: 10)

      Button {
        p.openSpotify()
      } label: {
        HStack(spacing: 9) {
          Image(nsImage: Self.spotifyAppIcon)
            .resizable()
            .interpolation(.high)
            .frame(width: 24, height: 24)
          VStack(alignment: .leading, spacing: 1.5) {
            Text("Spotify")
              .font(.system(size: 12, weight: .semibold, design: .rounded))
              .foregroundStyle(SettingsPalette.label.opacity(0.92))
            Text(p.spotifyRunning ? "Активен" : "Не запущен")
              .font(.system(size: 10.5))
              .foregroundStyle(SettingsPalette.label.opacity(0.48))
          }
          Spacer()
          Image(systemName: "arrow.up.right.circle.fill")
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(SettingsPalette.label.opacity(spotifyHover ? 0.85 : 0.42))
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(
          spotifyHover ? SettingsPalette.activeRow : SettingsPalette.cardBg,
          in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(PressScaleStyle())
      .focusEffectDisabled()
      .help("Открыть Spotify")
      .onHover { spotifyHover = $0 }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: spotifyHover)

      Text("\(PillBrand.name) \(AppInfo.version)")
        .font(.system(size: 10, weight: .medium, design: .rounded))
        .foregroundStyle(SettingsPalette.label.opacity(0.28))
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 7)
    }
    .padding(.horizontal, 13)
    .padding(.top, 48)
    .padding(.bottom, 11)
    .frame(width: 208)
    .frame(maxHeight: .infinity, alignment: .top)
  }

  // MARK: - Section & Row Helpers

  private func section<Content: View>(
    _ title: String,
    help: String? = nil,
    elevated: Bool = false,
    @ViewBuilder _ content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 5) {
        Text(title)
          .font(.system(size: 12.5, weight: .semibold, design: .rounded))
          .foregroundStyle(SettingsPalette.label.opacity(0.90))
        if let help { SettingsHelp(text: help) }
      }
      .frame(height: 18)
      .padding(.leading, 3)

      VStack(alignment: .leading, spacing: 0) {
        content()
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        SettingsPalette.cardBg,
        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
      )
    }
    .zIndex(elevated ? 100 : 0)
  }

  private func row<Control: View>(
    _ title: String,
    subtitle: String? = nil,
    dropdownID: String? = nil,
    @ViewBuilder control: () -> Control
  ) -> some View {
    let activeDropdown = dropdownID != nil && dropdowns.activeID == dropdownID
    return HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1.5) {
        Text(title)
          .font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(SettingsPalette.label.opacity(0.92))
        if let subtitle {
          Text(subtitle)
            .font(.system(size: 11))
            .foregroundStyle(SettingsPalette.label.opacity(0.44))
        }
      }
      Spacer(minLength: 8)
      control()
    }
    .padding(.vertical, 7.5)
    .zIndex(activeDropdown ? 300 : 0)
  }

  private var rowDivider: some View {
    Rectangle()
      .fill(SettingsPalette.divider)
      .frame(height: 1)
  }

  // MARK: - Tabs

  private var placement: some View {
    section(
      "Положение плеера",
      help:
        "Нажми на центр строки меню сверху на схеме или выбери любую из 25 точек экрана. Плеер также можно свободно перетаскивать мышью."
    ) {
      PositionMap(
        p: p,
        inMenuBar: inMenuBar,
        menuStyle: stripMenuStyle,
        selected: position == -2 ? host.preset : position,
        margin: margin,
        selectMenuBar: { host.setInMenuBar(true) },
        selectGrid: { host.placePanel($0) }
      )
      .padding(.vertical, 11)

      if !inMenuBar {
        rowDivider
        row("Отступ от края") {
          SegmentedPills(
            options: [0, 6, 12, 24, 48].map { ($0, String($0)) },
            selection: $margin
          ) { _ in
            host.layout(true)
            host.peek()
          }
        }
        rowDivider
        row("Закрепить положение") {
          MonoSwitch(
            isOn: Binding(
              get: { isPinned },
              set: { value in
                if value != host.pinned { host.togglePinned() }
                isPinned = host.pinned
              }
            ))
        }
      }
    }
    .animation(
      reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: inMenuBar)
  }

  private var generalTab: some View {
    let styleHasDropdown =
      ["titleMode", "artistMode", "playingEffect", "effectColor", "progressStyle", "progressColor"]
      .contains(dropdowns.activeID ?? "")

    return VStack(spacing: 18) {
      placement

      section(
        "Стиль отображения",
        help:
          "«Островок» примыкает к верхнему краю экрана со скруглённым низом. Ширина и отступы автоматически подстраиваются под выбранные элементы.",
        elevated: styleHasDropdown
      ) {
        if inMenuBar {
          row("Форма в строке меню") {
            SegmentedPills(
              options: [("notch", "Островок"), ("capsule", "Капсула")],
              selection: $stripMenuStyle
            ) { _ in
              host.layout(true)
            }
          }
          rowDivider
        }
        row("Чёрный фон", subtitle: "Сливается с верхней рамкой экрана") {
          MonoSwitch(isOn: $stripSolidBlack)
        }
        rowDivider
        row("Название трека", dropdownID: "titleMode") {
          SmoothDropdown(
            id: "titleMode",
            options: StripTextVisibility.allCases.map { ($0.rawValue, $0.title) },
            selection: $stripTitleMode
          ) { _ in
            host.layout(true)
          }
        }
        rowDivider
        row("Исполнитель", dropdownID: "artistMode") {
          SmoothDropdown(
            id: "artistMode",
            options: StripTextVisibility.allCases.map { ($0.rawValue, $0.title) },
            selection: $stripArtistMode
          ) { _ in
            host.layout(true)
          }
        }
        rowDivider
        row("Время трека") {
          MonoSwitch(
            isOn: Binding(
              get: { stripShowTime },
              set: {
                stripShowTime = $0
                host.layout(true)
              }
            ))
        }
        rowDivider
        row("Иконка перемешивания") {
          MonoSwitch(
            isOn: Binding(
              get: { stripShowShuffle },
              set: {
                stripShowShuffle = $0
                host.layout(true)
              }
            ))
        }
        rowDivider
        row("Иконка лайка") {
          MonoSwitch(
            isOn: Binding(
              get: { stripShowLike },
              set: {
                stripShowLike = $0
                host.layout(true)
              }
            ))
        }
        rowDivider
        row(
          "Эффект при игре",
          subtitle: "Реагирует на живой звук и бас Spotify",
          dropdownID: "playingEffect"
        ) {
          SmoothDropdown(
            id: "playingEffect",
            options: PlayingEffect.allCases.map { ($0.rawValue, $0.title) },
            selection: $stripPlayingEffect
          ) { _ in
            host.layout(true)
            host.sync()
          }
        }
        rowDivider
        row("Цвет анимации", dropdownID: "effectColor") {
          SmoothDropdown(
            id: "effectColor",
            options: PlayingEffectColor.allCases.map { ($0.rawValue, $0.title) },
            selection: $stripEffectColor
          )
        }
        rowDivider
        row("Полоса прогресса", dropdownID: "progressStyle") {
          SmoothDropdown(
            id: "progressStyle",
            options: StripProgressStyle.allCases.map { ($0.rawValue, $0.title) },
            selection: $stripProgressStyle
          )
        }
        rowDivider
        row("Цвет полосы прогресса", dropdownID: "progressColor") {
          SmoothDropdown(
            id: "progressColor",
            options: StripProgressColor.allCases.map { ($0.rawValue, $0.title) },
            selection: $stripProgressColor
          )
        }
        rowDivider
        row("Анимация смены трека и статуса") {
          MonoSwitch(isOn: $stripShowHUD)
        }
      }
      .animation(
        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82), value: inMenuBar)

      section("Отображение") {
        row("Показывать при воспроизведении") {
          MonoSwitch(
            isOn: Binding(
              get: { showOnPlay },
              set: { value in
                if value != host.enabled { host.toggleEnabled() }
                showOnPlay = host.enabled
              }
            ))
        }
        rowDivider
        row("Значок в строке меню") {
          MonoSwitch(
            isOn: Binding(
              get: { showMenuBarIcon },
              set: { host.setMenuBarIconVisible($0) }
            ))
        }
        rowDivider
        row("Скрывать в полноэкранном режиме") {
          MonoSwitch(
            isOn: Binding(
              get: { hideFullscreen },
              set: { value in
                if value != host.hideInFullscreen { host.toggleHideInFullscreen() }
                hideFullscreen = host.hideInFullscreen
              }
            ))
        }
      }

      section(
        "После паузы",
        help:
          "При наведении плеер вернёт яркость. Другой звук запускает отдельный таймер скрытия. «Выкл» отключает выбранный таймер."
      ) {
        row("Плеер") {
          SegmentedPills(
            options: [(PauseMode.hide, "Скрывать"), (.dim, "Приглушать")],
            selection: $pauseMode, width: 186
          ) { _ in host.pausePreferencesChanged() }
        }
        rowDivider
        pauseSlider("Задержка", pauseMode == .dim ? $dimTimeout : $timeout)
        rowDivider
        pauseSlider("При другом звуке", $otherTimeout)
      }

      section("Запуск и история") {
        row("Запускать при входе в macOS") {
          MonoSwitch(isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
        }
        rowDivider
        row("Запускать Spotify в фоне") {
          MonoSwitch(
            isOn: Binding(
              get: { autoLaunchSpotify },
              set: { value in
                if value != host.autoLaunchSpotify { host.toggleAutoLaunchSpotify() }
                autoLaunchSpotify = host.autoLaunchSpotify
              }
            ))
        }
        if !loginError.isEmpty {
          rowDivider
          Text(loginError)
            .font(.system(size: 11))
            .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
            .padding(.vertical, 6)
        }
        if AppInfo.updatesConfigured {
          rowDivider
          row("Проверять обновления") {
            MonoSwitch(isOn: $autoCheckUpdates)
          }
          rowDivider
          row("Обновления", subtitle: updater.statusText) {
            if let release = updater.availableRelease {
              FlatButton(title: "Скачать \(release.version)", prominent: true) {
                updater.open(release)
              }
            } else {
              FlatButton(title: updater.state == .checking ? "Проверка…" : "Проверить") {
                updater.check(manual: true)
              }
              .disabled(updater.state == .checking)
            }
          }
        }
        rowDivider
        row(
          "История прослушиваний",
          subtitle: p.listeningSummary.isEmpty ? "Пока пуста" : p.listeningSummary
        ) {
          if !p.listeningSummary.isEmpty {
            FlatButton(title: "Очистить") { p.clearHistory() }
          }
        }
        if p.spotify.automationDenied {
          rowDivider
          row("Доступ к Spotify", subtitle: "Нужно разрешение macOS") {
            FlatButton(title: "Разрешить", prominent: true) { p.openAutomationSettings() }
          }
        }
      }
    }
  }

  private var audioTab: some View {
    let sortedIgnored = audio.ignoredApps.sorted()
    return VStack(spacing: 18) {
      section(
        "Автопауза",
        help:
          "Pill ставит Spotify на паузу, когда звучит другое приложение. Задержка отсчитывается с момента, когда звук стих."
      ) {
        row("Пауза при другом звуке") {
          MonoSwitch(
            isOn: Binding(
              get: { autoPause },
              set: {
                autoPause = $0
                audio.reset()
              }
            ))
        }
        rowDivider
        row("Не прерывать на звонки", subtitle: "Discord, Zoom, Slack, Teams, FaceTime") {
          MonoSwitch(
            isOn: Binding(
              get: { ignoreCalls },
              set: {
                ignoreCalls = $0
                audio.requestScan()
              }
            ))
        }
        rowDivider
        row("Возобновлять воспроизведение") {
          MonoSwitch(
            isOn: Binding(
              get: { autoResume },
              set: {
                autoResume = $0
                audio.reset()
              }
            ))
        }
        if autoResume {
          rowDivider
          WideSliderRow(
            title: "Задержка возврата",
            value: $resumeDelay,
            range: 0.2...3.0,
            step: 0.1,
            label: String(format: "%.1f с", resumeDelay)
          )
          .transition(.opacity.combined(with: .move(edge: .top)))
        }
        if !audio.status.isEmpty {
          rowDivider
          HStack(spacing: 7) {
            Image(systemName: "info.circle.fill")
              .font(.system(size: 12, weight: .semibold, design: .rounded))
              .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
            Text(audio.status)
              .font(.system(size: 11.5))
              .foregroundStyle(SettingsPalette.label.opacity(0.80))
          }
          .padding(.vertical, 8)
        }
      }
      .animation(
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: autoResume)

      section(
        "Источники звука",
        help: "Добавь приложение в исключения, чтобы его звук не прерывал музыку."
      ) {
        if audio.activeProcesses.isEmpty {
          Text("Нет активных источников")
            .font(.system(size: 12))
            .foregroundStyle(SettingsPalette.label.opacity(0.45))
            .padding(.vertical, 10)
        } else {
          ForEach(Array(audio.activeProcesses.enumerated()), id: \.element.id) { idx, proc in
            let autoSkippedCall = ignoreCalls && proc.isCallApp
            let ignored = proc.isIgnored || audio.ignoredApps.contains(proc.id)
            if idx > 0 { rowDivider }
            HStack(spacing: 9) {
              VStack(alignment: .leading, spacing: 1) {
                Text(proc.name)
                  .font(.system(size: 12.5, weight: .medium))
                  .foregroundStyle(SettingsPalette.label.opacity(ignored ? 0.45 : 0.92))
                  .help(proc.id)
                if autoSkippedCall {
                  Text("Звонок · пропускается")
                    .font(.system(size: 10.5))
                    .foregroundStyle(SettingsPalette.label.opacity(0.40))
                }
              }
              Spacer()
              if !proc.isSpotifyOrigin && !autoSkippedCall {
                FlatButton(title: ignored ? "Учитывать" : "Исключить", width: 112) {
                  withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80))
                  {
                    audio.toggleIgnore(proc.id)
                  }
                }
              }
            }
            .padding(.vertical, 7.5)
          }
        }
      }

      if !sortedIgnored.isEmpty {
        section("Исключения") {
          ForEach(Array(sortedIgnored.enumerated()), id: \.element) { idx, bundleID in
            if idx > 0 { rowDivider }
            row(
              NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?
                .deletingPathExtension().lastPathComponent ?? bundleID
            ) {
              FlatButton(title: "Убрать", width: 112) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80)) {
                  audio.toggleIgnore(bundleID)
                }
              }
            }
          }
        }
      }
    }
  }

  private var streamTab: some View {
    VStack(spacing: 18) {
      section(
        "Стрим",
        help:
          "При включении экрана звук Spotify подключается автоматически. В Discord выбери окно Pill Stream в приложениях и включи передачу звука."
      ) {
        row(
          "Экран для Discord",
          subtitle: p.streamDisplayActive && !sound.status.isEmpty ? sound.status : nil
        ) {
          MonoSwitch(
            isOn: Binding(
              get: { p.streamDisplayActive },
              set: { host.setStreamDisplayEnabled($0) }
            ))
        }
        rowDivider
        StreamVolume(sound: sound)
        rowDivider
        row("Качество") {
          StreamQuality(host: host)
        }
      }
      .animation(
        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82),
        value: p.streamDisplayActive
      )
    }
  }

  private var hotkeysTab: some View {
    VStack(spacing: 18) {
      section(
        "Сочетания клавиш",
        help: "Нажми на сочетание и введи новое. Esc отменяет ввод, Backspace очищает сочетание."
      ) {
        ForEach(Array(HotkeyAction.allCases.enumerated()), id: \.element.id) { idx, action in
          let isRecording = recordingAction == action
          let status = shortcuts.registrationErrors[action] ?? 0
          let hasConflict = conflict(for: action)

          if idx > 0 { rowDivider }

          HStack(spacing: 10) {
            Text(action.title)
              .font(.system(size: 12.5, weight: .medium))
              .foregroundStyle(SettingsPalette.label.opacity(0.90))
              .lineLimit(1)

            Spacer()

            if hasConflict {
              Text("Конфликт")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
            } else if status != 0 {
              Text("Занято")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
            }

            Button {
              if isRecording { stopRecording() } else { startRecording(action) }
            } label: {
              Text(isRecording ? "Нажми…" : shortcuts.display(for: action))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isRecording ? .white : SettingsPalette.label.opacity(0.90))
                .frame(width: SettingsPalette.controlWidth, height: SettingsPalette.controlHeight)
                .background(
                  isRecording ? PillTheme.accent : SettingsPalette.controlBg,
                  in: RoundedRectangle(
                    cornerRadius: SettingsPalette.controlRadius,
                    style: .continuous
                  )
                )
            }
            .buttonStyle(PressScaleStyle())
            .focusEffectDisabled()
          }
          .padding(.vertical, 7.5)
        }
      }

      HStack {
        Spacer()
        FlatButton(title: "Сбросить сочетания") {
          stopRecording()
          withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80)) {
            shortcuts.resetDefaults()
          }
        }
      }
      .padding(.horizontal, 2)
    }
  }

  @ViewBuilder private func page(_ item: SettingsTab) -> some View {
    switch item {
    case .general: generalTab
    case .audio: audioTab
    case .stream: streamTab
    case .hotkeys: hotkeysTab
    }
  }

  private func followScroll() {
    guard scrollRequest == nil else { return }
    if let active = atBottom ? SettingsTab.hotkeys : firstVisible, tab != active {
      withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82)) {
        tab = active
      }
      if tab != .hotkeys { stopRecording() }
    }
  }

  private var canvas: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(SettingsTab.allCases) { item in
            page(item)
              .padding(.top, 20)
              .id(item.rawValue)
              .zIndex(item == .general && dropdowns.activeID != nil ? 50 : 0)
          }
        }
        .scrollTargetLayout()
        .frame(maxWidth: 552, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, alignment: .top)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
      .scrollIndicators(.hidden)
      .scrollDisabled(dropdowns.activeID != nil)
      .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.12) { visible in
        firstVisible = SettingsTab.allCases.first(where: { visible.contains($0.rawValue) })
        followScroll()
      }
      .onScrollGeometryChange(for: Bool.self) { g in
        g.visibleRect.maxY >= g.contentSize.height - 4
      } action: { _, end in
        atBottom = end
        followScroll()
      }
      .onScrollPhaseChange { _, phase in
        if phase == .interacting && dropdowns.activeID == nil {
          scrollRequest = nil
          followScroll()
        }
      }
      .onChange(of: scrollRequest?.id) { _, _ in
        guard let request = scrollRequest else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.42)) {
          proxy.scrollTo(request.tab.rawValue, anchor: .top)
        } completion: {
          if scrollRequest?.id == request.id { scrollRequest = nil }
        }
      }
    }
    .background(
      SettingsPalette.contentBg,
      in: RoundedRectangle(cornerRadius: 15, style: .continuous)
    )
    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    .padding([.top, .bottom, .trailing], 9)
  }

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      canvas
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(SettingsPalette.sidebarBg)
    .ignoresSafeArea()
    .font(.system(size: 12.5))
    .foregroundStyle(SettingsPalette.label.opacity(0.94))
    .tint(PillTheme.accent)
    .focusEffectDisabled()
    .onAppear { syncHostState() }
    .onDisappear {
      DropdownCoordinator.shared.closeImmediate()
      stopRecording()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
      note in
      guard note.object is PillSettingsWindow else { return }
      syncHostState()
      searchFocused = false
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
      note in
      if note.object is PillSettingsWindow {
        DropdownCoordinator.shared.closeImmediate()
        stopRecording()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
      note in
      guard note.object is PillSettingsWindow else { return }
      DropdownCoordinator.shared.closeImmediate()
      stopRecording()
      searchFocused = false
    }
    .onReceive(NotificationCenter.default.publisher(for: .pillFindSettings)) { note in
      guard note.object is PillSettingsWindow else { return }
      DropdownCoordinator.shared.closeImmediate()
      stopRecording()
      searchFocused = true
    }
  }
}
