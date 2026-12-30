import Carbon.HIToolbox
import SwiftUI

final class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.24 }
}

final class FullscreenWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

final class StreamModalPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@main @MainActor final class Host: NSObject, NSApplicationDelegate {
  static func main() {
    let app = NSApplication.shared
    let delegate = Host()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }

  private var statusItem: NSStatusItem?
  private var settingsWindow: NSWindow?
  private var streamModalWindow: NSWindow?
  private var fullscreenWin: FullscreenWindow?
  private var virtualDisplay: PillVirtualDisplay?
  private var streamWin: NSWindow?
  let streamSound = StreamSound()
  let meter = MusicReactive()
  private var hoverMonitor: Any?
  private var lastHoverCheck: TimeInterval = 0
  private var hideHoverTask: Task<Void, Never>?
  private var streamSetupTask: Task<Void, Never>?
  private var resizeTask: Task<Void, Never>?
  private var winRevision = 0
  private var utilityWindowRevision = 0
  private var fullscreenRevision = 0
  private var lastScrollAt = Date.distantPast
  private var fullscreenAppActive = false
  private var fullscreenCheckTask: Task<Void, Never>?
  private var maintenanceTimer: Timer?
  private var nextFullscreenCheck = Date.distantPast

  let p = Player()
  let hotkeys = Hotkeys()
  let updater = UpdateChecker()
  let win = Panel(
    contentRect: NSMakeRect(0, 0, PanelSize.maxStripWidth, Strip.height),
    styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered, defer: false)
  let drawer = Panel(
    contentRect: NSMakeRect(0, 0, PanelSize.drawerWidth, PanelSize.maxDrawerHeight),
    styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered, defer: false)

  private var menuOpen = false
  var drawerRevision = 0
  var closingUntil = Date.distantPast
  var peekUntil = Date.distantPast
  private var outside: Date? {
    didSet {
      if outside == nil {
        hideHoverTask?.cancel()
        hideHoverTask = nil
      }
    }
  }
  var prior: NSRunningApplication?
  var keyboard = false, dragging = false
  var anchor: NSPoint?
  var preset: Int { prefs.object(forKey: "panelPreset") as? Int ?? (anchor == nil ? 1 : -1) }
  var inMenuBar: Bool {
    prefs.object(forKey: "panelInMenuBar") == nil ? true : prefs.bool(forKey: "panelInMenuBar")
  }
  private func hardwareNotchRect(on screen: NSScreen) -> NSRect? {
    PanelPlacement.notchRect(
      fullScreen: screen.frame,
      visibleFrame: screen.visibleFrame,
      leftAux: screen.auxiliaryTopLeftArea,
      rightAux: screen.auxiliaryTopRightArea)
  }
  private func activeHardwareNotch() -> NSRect? {
    guard inMenuBar, let screen = targetScreen() else { return nil }
    return hardwareNotchRect(on: screen)
  }
  private func canUseMenuBar(on screen: NSScreen) -> Bool {
    screen.frame.maxY - screen.visibleFrame.maxY >= 22
  }
  func setInMenuBar(_ enabled: Bool) {
    prefs.set(enabled, forKey: "panelInMenuBar")
    applyWindowLevel()
    layout(false)
    peek()
  }
  private func applyWindowLevel() {
    let level: NSWindow.Level =
      inMenuBar && targetScreen().map(canUseMenuBar(on:)) == true ? .statusBar : .floating
    win.level = level
    drawer.level = level
  }
  func placePanel(_ position: Int) {
    guard PanelGrid.cell(position) != nil else { return }
    let screen = targetScreen()
    prefs.set(false, forKey: "panelInMenuBar")
    prefs.set(position, forKey: "panelPreset")
    if let screen {
      saveAnchor(NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY), screen: screen)
    }
    applyWindowLevel()
    layout(false)
    peek()
  }
  private func saveAnchor(_ point: NSPoint, screen: NSScreen) {
    anchor = point
    prefs.set(NSStringFromPoint(point), forKey: "anchor")
    let f = screen.visibleFrame
    let relative = NSPoint(
      x: (point.x - f.minX) / max(1, f.width), y: (point.y - f.minY) / max(1, f.height))
    prefs.set(NSStringFromPoint(relative), forKey: "panelRelative")
    if let id = screenNumber(of: screen) { prefs.set(Int(id), forKey: "panelDisplay") }
  }
  private func resolvedAnchor(on screen: NSScreen) -> NSPoint? {
    guard let raw = prefs.string(forKey: "panelRelative") else { return anchor }
    let r = NSPointFromString(raw)
    let f = screen.visibleFrame
    return NSPoint(x: f.minX + r.x * f.width, y: f.minY + r.y * f.height)
  }
  var nextPoll = Date.distantPast

  var enabled: Bool { !prefs.bool(forKey: "hidden") }
  var pinned: Bool { prefs.bool(forKey: "pinned") }
  var hideInFullscreen: Bool {
    prefs.object(forKey: "hideInFullscreen") == nil ? true : prefs.bool(forKey: "hideInFullscreen")
  }
  var autoLaunchSpotify: Bool {
    prefs.object(forKey: "autoLaunchSpotify") == nil
      ? true : prefs.bool(forKey: "autoLaunchSpotify")
  }
  var streamResolution: String {
    prefs.string(forKey: "streamResolution") ?? "480p"
  }

  func applicationWillTerminate(_ notification: Notification) {
    teardownStreamDisplay()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let id = Bundle.main.bundleIdentifier else { return }
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter {
      $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated
    }
    if !others.isEmpty {
      let installed = Bundle.main.bundlePath == "/Applications/Pill.app"
      if !installed && others.contains(where: { $0.bundleURL?.path == "/Applications/Pill.app" }) {
        NSApp.terminate(nil)
        return
      }
      for other in others { other.terminate() }
      Task {
        for _ in 0..<40 {
          if others.allSatisfy({ $0.isTerminated }) { break }
          try? await Task.sleep(nanoseconds: 100_000_000)
        }
        startPanel()
      }
    } else {
      startPanel()
    }
  }

  private func startPanel() {
    prefs.register(defaults: [
      "panelInMenuBar": true,
      "stripMenuStyle": "notch",
      "stripSolidBlack": true,
      "panelMargin": 6,
      "showMenuBarIcon": true,
      "stripTitleMode": StripTextVisibility.always.rawValue,
      "stripArtistMode": StripTextVisibility.always.rawValue,
      "stripShowTime": true,
      "stripShowShuffle": true,
      "stripShowLike": true,
      "stripShowHUD": true,
      "stripPlayingEffect": PlayingEffect.off.rawValue,
      "stripEffectColor": PlayingEffectColor.system.rawValue,
      "stripProgressStyle": StripProgressStyle.line.rawValue,
      "stripProgressColor": StripProgressColor.system.rawValue,
      "timeout": 0,
      "dimTimeout": 300,
      "otherTimeout": 5,
      "autoPause": true,
      "autoPauseIgnoreCalls": true,
      "autoResume": true,
      "resumeDelay": 0.55,
      "hideInFullscreen": true,
      "autoLaunchSpotify": true,
      "checkUpdatesAutomatically": true,
    ])
    if !prefs.bool(forKey: "panelMenuBarMigratedV1") {
      prefs.set(true, forKey: "panelInMenuBar")
      prefs.set(true, forKey: "panelMenuBarMigratedV1")
    }
    if !prefs.bool(forKey: "stripUnifiedMigratedV1") {
      if prefs.bool(forKey: "stripCompact") {
        for suffix in ["ShowTitle", "ShowArtist", "ShowTime", "ShowShuffle", "ShowLike"] {
          let oldKey = "stripCompact\(suffix)"
          if prefs.object(forKey: oldKey) != nil {
            prefs.set(prefs.bool(forKey: oldKey), forKey: "strip\(suffix)")
          }
        }
      }
      for key in [
        "stripCompact", "stripCompactShowTitle", "stripCompactShowArtist",
        "stripCompactShowTime", "stripCompactShowShuffle", "stripCompactShowLike",
      ] {
        prefs.removeObject(forKey: key)
      }
      prefs.set(true, forKey: "stripUnifiedMigratedV1")
    }
    if !prefs.bool(forKey: "stripTextModeMigratedV1") {
      if prefs.object(forKey: "stripShowTitle") != nil {
        prefs.set(
          (prefs.bool(forKey: "stripShowTitle")
            ? StripTextVisibility.always : .off).rawValue,
          forKey: "stripTitleMode")
        prefs.removeObject(forKey: "stripShowTitle")
      }
      if prefs.object(forKey: "stripShowArtist") != nil {
        prefs.set(
          (prefs.bool(forKey: "stripShowArtist")
            ? StripTextVisibility.always : .off).rawValue,
          forKey: "stripArtistMode")
        prefs.removeObject(forKey: "stripShowArtist")
      }
      prefs.set(true, forKey: "stripTextModeMigratedV1")
    }

    win.acceptsMouseMovedEvents = true
    win.isOpaque = false
    win.backgroundColor = .clear
    win.level = .floating
    win.hidesOnDeactivate = false
    win.isReleasedWhenClosed = false
    win.hasShadow = false
    win.autorecalculatesKeyViewLoop = false
    let view = NSHostingView(rootView: PillRootView(p: p, host: self, mode: .surface))
    view.sizingOptions = []
    win.contentView = view

    drawer.isOpaque = false
    drawer.backgroundColor = .clear
    drawer.level = .floating
    drawer.hidesOnDeactivate = false
    drawer.isReleasedWhenClosed = false
    drawer.hasShadow = false
    drawer.animationBehavior = .none
    drawer.autorecalculatesKeyViewLoop = false
    let drawerView = NSHostingView(rootView: PillRootView(p: p, host: self, mode: .drawer))
    drawerView.sizingOptions = []
    drawer.contentView = drawerView

    applyCollectionBehavior()
    applyWindowLevel()

    if let saved = prefs.string(forKey: "anchor") { anchor = NSPointFromString(saved) }
    p.resize = { [weak self] in self?.scheduleLayout() }
    p.collapse = { [weak self] in self?.hideTools() }
    p.panelUpdate = { [weak self] in self?.sync() }
    p.dismissFullscreenIfNeeded = { [weak self] in self?.dismissFullscreen(restorePrior: false) }
    p.autoPause.reset()

    hotkeys.onTrigger = { [weak self] action, isRepeat in
      self?.handleHotkey(action, isRepeat: isRepeat)
    }
    hotkeys.registerAll()

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    item.isVisible = prefs.bool(forKey: "showMenuBarIcon")
    if let button = item.button {
      button.image = PillBrand.mark
      button.imageScaling = .scaleProportionallyDown
      button.toolTip = PillBrand.name
      button.setAccessibilityLabel(PillBrand.name)
      button.target = self
      button.action = #selector(openMenu)
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    let menu = NSMenu()
    let edit = NSMenu()
    let root = menu.addItem(withTitle: "Правка", action: nil, keyEquivalent: "")
    root.submenu = edit
    for (name, sel, key) in [
      ("Вставить", "paste:", "v"), ("Копировать", "copy:", "c"), ("Выбрать всё", "selectAll:", "a"),
      ("Вырезать", "cut:", "x"), ("Закрыть Pill", "terminate:", "q"),
    ] { edit.addItem(withTitle: name, action: NSSelectorFromString(sel), keyEquivalent: key) }
    NSApp.mainMenu = menu

    NSEvent.addLocalMonitorForEvents(
      matching: [.keyDown, .rightMouseDown, .leftMouseDown, .scrollWheel]
    ) { [weak self] e in
      guard let self else { return e }
      if e.window === settingsWindow {
        if e.type == .keyDown && handleSettingsShortcut(e) { return nil }
        return e
      }
      if e.window === streamModalWindow {
        if e.type == .keyDown {
          let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
          if e.keyCode == UInt16(kVK_Escape)
            || (mods == .command && e.keyCode == UInt16(kVK_ANSI_W))
          {
            closeStreamModal()
            return nil
          }
        }
        return e
      }
      if e.window === fullscreenWin {
        if e.type == .keyDown { return key(e) ? nil : e }
        if e.type == .scrollWheel {
          handleScrollVolume(e)
          return nil
        }
        return e
      }
      guard e.window === win || e.window === drawer else { return e }
      if e.type == .keyDown { return key(e) ? nil : e }
      if e.type == .scrollWheel, e.window === win, !p.expanded {
        handleScrollVolume(e)
        return nil
      }
      guard e.window === win else { return e }
      if e.type == .rightMouseDown
        || (e.type == .leftMouseDown && e.modifierFlags.contains(.control))
      {
        let point = win.convertPoint(toScreen: e.locationInWindow)
        guard visibleStripFrame().contains(point), !menuOpen else { return nil }
        menuOpen = true
        DispatchQueue.main.async { [weak self] in self?.showStripMenu(at: point) }
        return nil
      }

      let stripLeft = (win.frame.width - p.stripWidth) / 2 + p.stripOffset
      let controlsStart = stripLeft + p.stripWidth - Strip.controlsWidth - 4
      if !pinned, e.locationInWindow.y > 10,
        e.locationInWindow.y < p.stripHeight + 8,
        e.locationInWindow.x >= stripLeft + 32,
        e.locationInWindow.x < controlsStart
      {
        dragging = true
        win.performDrag(with: e)
        let current = visibleStripFrame()
        let point = NSPoint(x: current.midX, y: current.midY)
        let physical = NSScreen.screens.filter {
          self.screenNumber(of: $0) != self.virtualDisplay?.displayID
        }
        if let screen = physical.first(where: { $0.frame.contains(point) }) ?? targetScreen() {
          let bounds = screen.visibleFrame
          if canUseMenuBar(on: screen), current.maxY >= bounds.maxY - 2 {
            prefs.set(true, forKey: "panelInMenuBar")
          } else {
            prefs.set(false, forKey: "panelInMenuBar")
            var x = current.midX
            if current.minX <= bounds.minX + 10 {
              x = bounds.minX + 6
            } else if current.maxX >= bounds.maxX - 10 {
              x = bounds.maxX - 6
            }
            prefs.set(-1, forKey: "panelPreset")
            saveAnchor(
              NSPoint(
                x: x, y: min(bounds.maxY - 6, max(bounds.minY + 6 + Strip.height, current.maxY))),
              screen: screen)
          }
        }
        dragging = false
        applyWindowLevel()
        layout(false)
        return nil
      }
      return e
    }

    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in
      guard let self, p.active, !dragging, !menuOpen else { return }
      prior = nil
      hideTools()
    }

    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.invalidateFullscreen()
        self?.applyWindowLevel()
        self?.layout(false)
        self?.sync()
        if let fs = self?.fullscreenWin, fs.isVisible,
          let screen = self?.targetScreen()
        {
          fs.setFrame(screen.frame, display: true)
        }
      }
    }

    NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.p.presentation == .fullscreen else { return }
        self.dismissFullscreen(restorePrior: false)
      }
    }

    NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
      self?.hoverTick()
      return event
    }
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
    ] {
      workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.invalidateFullscreen() }
      }
    }
    p.autoPause.wake = { [weak self] in self?.scheduleTick(after: 0.05) }
    scheduleTick(after: 0.25)

    layout(false)
    if !p.spotifyRunning && autoLaunchSpotify {
      Task {
        if await p.spotify.launchInBackground() {
          await p.update()
        }
      }
    }
    sync()
    guard AppInfo.updatesConfigured && prefs.bool(forKey: "checkUpdatesAutomatically") else {
      return
    }
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(8))
      self?.updater.check(manual: false)
    }
  }

  private func screenNumber(of screen: NSScreen) -> CGDirectDisplayID? {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
      .map { CGDirectDisplayID($0.uint32Value) }
  }

  private func targetScreen() -> NSScreen? {
    let vID = virtualDisplay?.displayID
    let physical = NSScreen.screens.filter { screenNumber(of: $0) != vID }
    if let saved = prefs.object(forKey: "panelDisplay") as? Int,
      let match = physical.first(where: { screenNumber(of: $0).map(Int.init) == saved })
    {
      return match
    }
    return physical.first(where: { $0.frame.contains(anchor ?? .init(x: -99999, y: -99999)) })
      ?? (win.screen.flatMap { screenNumber(of: $0) == vID ? nil : $0 })
      ?? physical.first
      ?? NSScreen.main
  }

  func setStreamResolution(_ preset: String) {
    let clean = preset == "720p" ? "720p" : "480p"
    prefs.set(clean, forKey: "streamResolution")
    if p.streamDisplayActive || virtualDisplay != nil {
      setStreamDisplayEnabled(false)
      setStreamDisplayEnabled(true)
    }
  }

  func setStreamDisplayEnabled(_ enabled: Bool) {
    streamSetupTask?.cancel()
    streamSetupTask = nil

    guard enabled else {
      teardownStreamDisplay()
      return
    }
    guard virtualDisplay == nil else { return }

    let is720 = streamResolution == "720p"
    let w: UInt32 = is720 ? 1280 : 854
    let h: UInt32 = is720 ? 720 : 480
    guard let vd = PillVirtualDisplay(name: "Pill Stream", width: w, height: h, refreshRate: 30.0)
    else {
      p.flashNotice("Не удалось создать виртуальный экран", duration: 2.5)
      p.streamDisplayActive = false
      return
    }
    virtualDisplay = vd
    PillVirtualDisplay.park(inCorner: vd.displayID)

    let targetID = vd.displayID
    streamSetupTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var matched: NSScreen?
      for _ in 0..<25 {
        guard !Task.isCancelled, self.virtualDisplay?.displayID == targetID else { return }
        if let screen = NSScreen.screens.first(where: { self.screenNumber(of: $0) == targetID }) {
          matched = screen
          break
        }
        try? await Task.sleep(for: .milliseconds(80))
      }
      guard !Task.isCancelled, let screen = matched, self.virtualDisplay?.displayID == targetID
      else {
        if !Task.isCancelled && self.virtualDisplay?.displayID == targetID {
          self.teardownStreamDisplay()
        }
        return
      }

      let panel = NSWindow(
        contentRect: screen.frame,
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
      )
      panel.title = "Pill Stream"
      panel.isOpaque = true
      panel.backgroundColor = .black
      panel.hasShadow = false
      panel.animationBehavior = .none
      panel.isReleasedWhenClosed = false
      panel.level = .normal
      panel.ignoresMouseEvents = true
      panel.hidesOnDeactivate = false
      panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

      self.p.streamDisplayActive = true
      self.p.autoPause.requestScan()
      let hostView = NSHostingView(rootView: PillRootView(p: self.p, host: self, mode: .stream))
      hostView.sizingOptions = []
      panel.contentView = hostView
      panel.setFrame(screen.frame, display: true)
      panel.orderFrontRegardless()
      self.streamWin = panel
      self.streamSound.start()
      self.p.loadLyricsIfNeeded()
    }
  }

  func teardownStreamDisplay() {
    streamSound.stop()
    p.autoPause.requestScan()
    streamSetupTask?.cancel()
    streamSetupTask = nil
    p.streamDisplayActive = false
    if let sw = streamWin {
      sw.orderOut(nil)
      sw.contentView = nil
      streamWin = nil
    }
    virtualDisplay = nil
    p.clearLyrics()
  }

  func applyCollectionBehavior() {
    let behavior: NSWindow.CollectionBehavior =
      hideInFullscreen
      ? [.canJoinAllSpaces, .ignoresCycle]
      : [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    win.collectionBehavior = behavior
    drawer.collectionBehavior = behavior
  }

  func toggleHideInFullscreen() {
    prefs.set(!hideInFullscreen, forKey: "hideInFullscreen")
    applyCollectionBehavior()
    applyWindowLevel()
    invalidateFullscreen()
  }

  func toggleAutoLaunchSpotify() {
    prefs.set(!autoLaunchSpotify, forKey: "autoLaunchSpotify")
  }

  private func handleScrollVolume(_ e: NSEvent) {
    let dy = e.scrollingDeltaY
    guard abs(dy) > 0.25 else { return }
    let now = Date()
    guard now.timeIntervalSince(lastScrollAt) >= 0.05 else { return }
    lastScrollAt = now
    let step = Int(max(2, min(8, abs(dy) * (e.hasPreciseScrollingDeltas ? 0.55 : 2.5))))
    p.adjustVolume(delta: dy > 0 ? step : -step)
  }

  private func handleHotkey(_ action: HotkeyAction, isRepeat: Bool) {
    switch action {
    case .seekForward:
      p.jump(1, repeatKey: isRepeat)
      peek(1.6)
    case .seekBackward:
      p.jump(-1, repeatKey: isRepeat)
      peek(1.6)
    case .nextTrack:
      p.control("next")
      peek()
    case .previousTrack:
      p.control("previous")
      peek()
    case .toggleShuffle:
      p.toggleShuffle()
      peek()
    case .openSearch:
      if p.presentation == .fullscreen {
        dismissFullscreen(restorePrior: false)
      }
      if !p.spotifyRunning {
        p.control("toggle")
        peek(2.8)
      } else if p.drawerOpen {
        hideTools()
      } else {
        show(true)
      }
    case .toggleFullscreen:
      toggleFullscreen()
    }
  }

  func toggleFullscreen() {
    if p.presentation == .fullscreen {
      dismissFullscreen()
    } else {
      openFullscreen()
    }
  }

  func openFullscreen() {
    guard p.presentation != .fullscreen else { return }
    if p.expanded || p.drawerOpen || drawer.isVisible {
      p.expanded = false
      setDrawer(false)
    }
    if let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier
    {
      prior = front
    }

    fullscreenRevision += 1
    let ticket = fullscreenRevision
    let screenFrame = targetScreen()?.frame ?? NSScreen.main?.frame ?? NSMakeRect(0, 0, 1440, 900)

    if fullscreenWin == nil {
      let window = FullscreenWindow(
        contentRect: screenFrame,
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
      )
      window.isOpaque = false
      window.backgroundColor = .clear
      window.hasShadow = false
      window.animationBehavior = .none
      window.isReleasedWhenClosed = false
      window.level = .statusBar
      window.autorecalculatesKeyViewLoop = false
      window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
      let fsView = NSHostingView(rootView: PillRootView(p: p, host: self, mode: .fullscreen))
      fsView.sizingOptions = []
      window.contentView = fsView
      fullscreenWin = window
    }

    guard let fs = fullscreenWin else { return }
    let stripMidX = win.frame.width > 0 ? visibleStripFrame().midX : (anchor?.x ?? screenFrame.midX)
    let stripMidY = win.frame.height > 0 ? win.frame.midY : (anchor?.y ?? (screenFrame.maxY - 24))
    let ax = min(max((stripMidX - screenFrame.minX) / max(screenFrame.width, 1), 0.05), 0.95)
    let ay = min(max(1.0 - (stripMidY - screenFrame.minY) / max(screenFrame.height, 1), 0.02), 0.98)
    p.fullscreenAnchor = UnitPoint(x: ax, y: ay)

    fs.setFrame(screenFrame, display: false)
    win.orderOut(nil)
    monitorHover(false)
    p.presentation = .fullscreen
    p.fullscreenOpen = false
    p.loadLyricsIfNeeded()
    NSApp.activate()
    fs.makeKeyAndOrderFront(nil)

    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if reduce {
      p.fullscreenOpen = true
    } else {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.fullscreenRevision == ticket else { return }
        self.p.fullscreenOpen = true
      }
    }
  }

  func dismissFullscreen(restorePrior: Bool = true) {
    guard p.presentation == .fullscreen || fullscreenWin?.isVisible == true else { return }
    fullscreenRevision += 1
    let ticket = fullscreenRevision
    let savedPrior = prior
    prior = nil
    p.fullscreenOpen = false

    let finish: @MainActor () -> Void = { [weak self] in
      guard let self, self.fullscreenRevision == ticket else { return }
      self.fullscreenWin?.orderOut(nil)
      self.fullscreenWin?.contentView = nil
      self.fullscreenWin = nil
      self.p.clearLyrics()
      self.p.presentation = .strip
      self.layout(false)
      let inOtherFullscreen = self.hideInFullscreen && self.detectFrontmostFullscreen()
      self.fullscreenAppActive = inOtherFullscreen
      self.nextFullscreenCheck = Date().addingTimeInterval(2.0)
      if !inOtherFullscreen && (self.p.playing || (self.enabled && self.p.shown)) {
        self.peek(2.6)
        self.p.stripSheenTick += 1
      } else {
        self.sync()
      }
      if restorePrior, let savedPrior, !savedPrior.isTerminated {
        savedPrior.activate()
      }
    }

    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      finish()
    } else {
      Task { @MainActor in
        try? await Task.sleep(nanoseconds: 340_000_000)
        finish()
      }
    }
  }

  func scheduleLayout() {
    resizeTask?.cancel()
    resizeTask = Task {
      await Task.yield()
      guard !Task.isCancelled, !dragging else { return }
      layout()
    }
  }

  private func updateDrawerOrigin(stripFrame: NSRect, drawerFrame: NSRect) {
    let searchCenterX = stripFrame.midX + p.stripWidth / 2 - 20
    let nx = (searchCenterX - drawerFrame.minX) / max(drawerFrame.width, 1)
    let ny: CGFloat = drawerFrame.minY > stripFrame.maxY ? 1.0 : 0.0
    let origin = UnitPoint(x: min(max(nx, 0), 1), y: ny)
    if p.drawerOrigin != origin { p.drawerOrigin = origin }
  }

  func layout(_ animate: Bool = true) {
    guard !menuOpen, p.presentation != .fullscreen else { return }
    guard let screen = targetScreen() else { return }
    let f = screen.visibleFrame

    let isActive = p.active || p.expanded
    let titleMode =
      StripTextVisibility(rawValue: prefs.string(forKey: "stripTitleMode") ?? "") ?? .always
    let artistMode =
      StripTextVisibility(rawValue: prefs.string(forKey: "stripArtistMode") ?? "") ?? .always
    let showTitle = titleMode.visible(active: isActive)
    let showArtist = artistMode.visible(active: isActive)
    let showTime = prefs.bool(forKey: "stripShowTime")
    let showShuffle = prefs.bool(forKey: "stripShowShuffle")
    let showLike = prefs.bool(forKey: "stripShowLike")
    let notchArea = inMenuBar ? hardwareNotchRect(on: screen) : nil
    let isNotchStyle = prefs.string(forKey: "stripMenuStyle") == "notch"
    let isNotch = notchArea != nil || (inMenuBar && canUseMenuBar(on: screen) && isNotchStyle)
    let compactBar = !isNotch && inMenuBar && canUseMenuBar(on: screen)
    // Measure the cleaned credit strings that PillStripView actually renders.
    let measuredItem = p.current.map {
      Entry(
        id: $0.id, title: p.credit.title, detail: p.credit.names, album: $0.album,
        image: $0.image, source: $0.source)
    }
    let size = PanelSize.measure(
      item: measuredItem,
      duration: p.duration,
      expanded: p.expanded,
      query: p.query,
      rows: p.matches,
      hasMessage: !p.searchIssue.isEmpty,
      shuffling: p.shuffling,
      isFavorited: p.isCurrentLiked,
      searching: p.searchState == .searching,
      showSpotifyFooter: p.searchState == .settled,
      active: isActive,
      showTitle: showTitle,
      showArtist: showArtist,
      showTime: showTime,
      showShuffle: showShuffle,
      showLike: showLike,
      isNotch: isNotch,
      compactBar: compactBar,
      eqExtra: isActive ? 0 : playingEffect.eqWidth
    )

    let desiredWidth = p.expanded ? PanelSize.drawerWidth : size.width
    let plan: PanelPlacement
    if let notchArea {
      plan = PanelPlacement.hardwareNotch(
        fullScreen: screen.frame, visibleFrame: f, notch: notchArea, width: desiredWidth)
    } else if inMenuBar && canUseMenuBar(on: screen) {
      plan = PanelPlacement.menuBar(
        fullScreen: screen.frame, visibleFrame: f, width: desiredWidth, notch: isNotchStyle)
    } else {
      plan = PanelPlacement(
        screen: f, anchor: resolvedAnchor(on: screen), preset: preset, width: desiredWidth,
        margin: CGFloat(prefs.integer(forKey: "panelMargin")))
    }
    let target = plan.envelope
    let changes = {
      if self.p.stripWidth != plan.strip.width { self.p.stripWidth = plan.strip.width }
      if self.p.stripHeight != plan.stripHeight { self.p.stripHeight = plan.stripHeight }
      if self.p.notchTopInset != plan.topInset { self.p.notchTopInset = plan.topInset }
      if self.p.stripOffset != plan.offset { self.p.stripOffset = plan.offset }
    }
    if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      withAnimation(PillMotion.morph) { changes() }
    } else {
      changes()
    }
    // Leave 8pt transparent space below the pill so bassPunch bounce never clips against win bounds.
    let bleed: CGFloat = 8
    let winTarget = NSRect(
      x: target.minX, y: target.minY - bleed, width: target.width, height: target.height + bleed)
    if win.frame != winTarget { win.setFrame(winTarget, display: true) }
    if p.expanded {
      if drawer.frame != plan.drawer { drawer.setFrame(plan.drawer, display: false) }
      if p.drawerHeight != plan.drawer.height { p.drawerHeight = plan.drawer.height }
      updateDrawerOrigin(stripFrame: plan.strip, drawerFrame: plan.drawer)
    }
  }

  private func visibleStripFrame() -> NSRect {
    let bleed: CGFloat = 8
    return NSRect(
      x: win.frame.midX + p.stripOffset - p.stripWidth / 2, y: win.frame.minY + bleed,
      width: p.stripWidth, height: max(0, win.frame.height - bleed))
  }

  private func detectFrontmostFullscreen() -> Bool {
    guard let screen = targetScreen(),
      let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      front.bundleIdentifier != "com.apple.finder"
    else { return false }
    // CGWindowBounds uses top-left origin anchored at the primary screen's top edge.
    let primaryHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
    let screenCG = CGRect(
      x: screen.frame.minX,
      y: primaryHeight - screen.frame.maxY,
      width: screen.frame.width,
      height: screen.frame.height
    )
    guard
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return false }
    let pid = front.processIdentifier
    for info in list {
      guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid,
        (info[kCGWindowLayer as String] as? Int ?? 0) == 0,
        (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
        let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: boundsDict)
      else { continue }
      let overlap = rect.intersection(screenCG)
      if !overlap.isNull
        && overlap.width >= screenCG.width * 0.97
        && overlap.height >= screenCG.height * 0.97
      {
        return true
      }
    }
    return false
  }

  func peek(_ seconds: TimeInterval = 2.2) {
    guard p.presentation == .strip else { return }
    peekUntil = Date().addingTimeInterval(seconds)
    sync()
  }

  private func refreshFullscreenState(force: Bool = false) {
    guard hideInFullscreen else {
      fullscreenAppActive = false
      nextFullscreenCheck = .distantFuture
      return
    }
    if force || Date() >= nextFullscreenCheck {
      fullscreenAppActive = detectFrontmostFullscreen()
      nextFullscreenCheck = Date().addingTimeInterval(2.0)
    }
  }

  private func invalidateFullscreen() {
    nextFullscreenCheck = .distantPast
    fullscreenCheckTask?.cancel()
    guard p.presentation == .strip else { return }
    // Re-check twice across macOS Space / HTML5 fullscreen transitions (~0.5s).
    fullscreenCheckTask = Task { @MainActor [weak self] in
      for delay in [120, 520] {
        try? await Task.sleep(for: .milliseconds(delay))
        guard !Task.isCancelled, let self, self.p.presentation == .strip else { return }
        let wasActive = self.fullscreenAppActive
        self.refreshFullscreenState(force: true)
        if wasActive != self.fullscreenAppActive {
          self.sync()
        }
      }
    }
  }

  private var playingEffect: PlayingEffect {
    PlayingEffect(rawValue: prefs.string(forKey: "stripPlayingEffect") ?? "") ?? .off
  }

  private func syncMeter(visible: Bool) {
    let active =
      visible && p.playing && p.presentation == .strip
      && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    meter.sync(effect: active ? playingEffect : .off)
  }

  func pausePreferencesChanged() {
    p.visibility.resetHidden()
    sync()
  }

  private func wantsStrip(notch: Bool) -> Bool {
    let appearance = p.pauseAppearance
    let peeking = Date() < peekUntil
    p.updateDimming(peeking ? .normal : appearance)
    return p.active || peeking || (!notch && enabled && appearance != .hidden)
  }

  func sync() {
    scheduleTick(after: 0.25)
    guard p.presentation != .fullscreen else { return }
    let notchMode = activeHardwareNotch() != nil
    let baseWanted = wantsStrip(notch: notchMode)
    if baseWanted {
      refreshFullscreenState()
    }
    let hiddenByFullscreen = hideInFullscreen && fullscreenAppActive && !p.expanded
    guard !menuOpen else { return }
    let visible = !hiddenByFullscreen && baseWanted
    if !visible && !p.playing && p.current != nil && !p.shown {
      p.visibility.markHidden(pausedAt: p.pausedAt)
    }
    // Keep the hover sensor alive on notched MacBooks so moving over the cutout unfolds Pill.
    monitorHover(visible || (notchMode && enabled && !hiddenByFullscreen))
    syncMeter(visible: visible)
    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    if visible && (!win.isVisible || !p.stripVisible) {
      winRevision += 1
      let ticket = winRevision
      layout(false)
      if !win.isVisible {
        p.stripVisible = false
        win.alphaValue = 1
        win.orderFrontRegardless()
        if reduce {
          p.stripVisible = true
        } else {
          DispatchQueue.main.async { [weak self] in
            guard let self, self.winRevision == ticket else { return }
            self.p.stripVisible = true
          }
        }
      } else {
        p.stripVisible = true
      }
    } else if !visible && win.isVisible && p.stripVisible {
      winRevision += 1
      let ticket = winRevision
      p.stripVisible = false
      if reduce || hiddenByFullscreen {
        win.orderOut(nil)
      } else {
        Task { @MainActor [weak self] in
          try? await Task.sleep(for: .milliseconds(480))
          guard let self, self.winRevision == ticket, !self.p.stripVisible else { return }
          self.win.orderOut(nil)
        }
      }
    }
    guard visible else { return }
    let pass = !visibleStripFrame().contains(NSEvent.mouseLocation) && !dragging
    if win.ignoresMouseEvents != pass { win.ignoresMouseEvents = pass }
  }

  private func scheduleTick(after delay: TimeInterval) {
    let interval = max(0.04, delay)
    if let timer = maintenanceTimer, timer.fireDate.timeIntervalSinceNow <= interval { return }
    maintenanceTimer?.invalidate()
    let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.maintenanceTimer = nil
        self?.tick()
      }
    }
    timer.tolerance = min(0.12, interval * 0.1)
    maintenanceTimer = timer
  }

  private func tick() {
    defer {
      var delay = p.autoPause.nextCheck.timeIntervalSinceNow
      if p.spotifyRunning && p.preview == nil { delay = min(delay, nextPoll.timeIntervalSinceNow) }
      if streamSound.enabled || p.active || dragging
        || closingUntil > Date().addingTimeInterval(-0.3) || peekUntil > Date()
        || (p.stripVisible && hoverMonitor == nil)
      {
        delay = min(delay, 0.25)
      } else if p.stripVisible && !p.playing {
        delay = min(delay, 1)
      }
      scheduleTick(after: delay)
    }
    p.autoPause.tick(p)
    syncMeter(visible: p.stripVisible)
    if streamSound.enabled || streamSound.waitingForSource {
      streamSound.update(playing: p.playing, running: p.spotifyRunning)
    }
    // A play notification can arrive during the long paused fallback interval.
    if p.playing { nextPoll = min(nextPoll, Date().addingTimeInterval(2.5)) }
    if p.spotifyRunning && p.preview == nil && Date() >= nextPoll {
      nextPoll = Date().addingTimeInterval(p.playing ? 2.5 : (p.active ? 8 : 20))
      Task { await p.update() }
    }
    guard !dragging, !menuOpen, p.presentation == .strip else { return }
    let notchMode = activeHardwareNotch() != nil
    let wanted = wantsStrip(notch: notchMode)
    if !wanted {
      if p.stripVisible { sync() }
      if !notchMode { nextFullscreenCheck = .distantPast }
      return
    }
    refreshFullscreenState()
    let visible = !hideInFullscreen || !fullscreenAppActive || p.expanded
    if visible != p.stripVisible { sync() }
    if p.stripVisible
      && (p.active || hoverMonitor == nil || closingUntil > Date().addingTimeInterval(-0.3))
    {
      hoverTick()
    }
  }

  private func monitorHover(_ enabled: Bool) {
    if enabled && hoverMonitor == nil {
      hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
        guard let self else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastHoverCheck > 1.0 / 60 else { return }
        lastHoverCheck = now
        hoverTick()
      }
    } else if !enabled, let monitor = hoverMonitor {
      NSEvent.removeMonitor(monitor)
      hoverMonitor = nil
      outside = nil
    }
  }

  private func hoverTick() {
    guard !dragging, !menuOpen, p.presentation == .strip else { return }
    guard closingUntil <= Date() else { return }
    let mouse = NSEvent.mouseLocation
    if let notch = activeHardwareNotch(), !p.stripVisible || !win.isVisible {
      guard enabled else { return }
      if notch.insetBy(dx: -8, dy: -2).contains(mouse) {
        refreshFullscreenState()
        guard !(hideInFullscreen && fullscreenAppActive) else { return }
        show(false, manual: false)
      }
      return
    }
    guard p.stripVisible, win.isVisible else { return }
    let inside = visibleStripFrame().contains(mouse)
    if win.ignoresMouseEvents == inside { win.ignoresMouseEvents = !inside }
    if inside {
      outside = nil
      guard !p.expanded, !keyboard else { return }
      if !p.active { show(false, manual: false) }
    } else if p.active && !keyboard && !p.expanded && outside == nil {
      outside = Date()
      hideHoverTask = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled, let self else { return }
        self.outside = nil
        guard self.p.active, !self.keyboard, !self.p.expanded, !self.dragging, !self.menuOpen,
          !self.visibleStripFrame().contains(NSEvent.mouseLocation)
        else { return }
        self.hideTools()
      }
    }
  }

  func setDrawer(_ open: Bool, restorePrior: NSRunningApplication? = nil) {
    drawerRevision += 1
    let ticket = drawerRevision
    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    if open {
      p.selection = nil
      p.drawerOpen = false
      updateDrawerOrigin(stripFrame: visibleStripFrame(), drawerFrame: drawer.frame)
      drawer.ignoresMouseEvents = false
      drawer.alphaValue = 1
      if drawer.parent == nil { win.addChildWindow(drawer, ordered: .above) }
      drawer.makeKeyAndOrderFront(nil)
      drawer.contentView?.layoutSubtreeIfNeeded()
      if let field = p.fieldRef { drawer.makeFirstResponder(field) }
      if reduce {
        p.drawerOpen = true
      } else {
        DispatchQueue.main.async { [weak self] in
          guard let self, self.drawerRevision == ticket else { return }
          self.p.drawerOpen = true
        }
      }
    } else if drawer.isVisible || p.drawerOpen {
      p.cancelPendingSubmit()
      p.drawerOpen = false
      drawer.ignoresMouseEvents = true
      drawer.makeFirstResponder(nil)
      if drawer.isKeyWindow { drawer.resignKey() }
      let finish: @MainActor () -> Void = { [weak self] in
        guard let self, self.drawerRevision == ticket else { return }
        self.win.removeChildWindow(self.drawer)
        self.drawer.orderOut(nil)
        if !self.p.query.isEmpty { self.p.query = "" }
        if NSApp.isActive, self.settingsWindow?.isVisible != true,
          self.p.presentation != .fullscreen,
          let app = restorePrior, !app.isTerminated,
          app.bundleIdentifier != SpotifyBridge.bundleID
        {
          app.activate()
        }
      }
      if reduce {
        finish()
      } else {
        Task { @MainActor in
          try? await Task.sleep(nanoseconds: 360_000_000)
          finish()
        }
      }
    }
  }

  func show(_ search: Bool, manual: Bool = true) {
    if p.expanded && !search { closingUntil = Date().addingTimeInterval(0.32) }
    if search { closingUntil = .distantPast }
    if manual, let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      front.bundleIdentifier != SpotifyBridge.bundleID
    {
      prior = front
    }
    outside = nil
    keyboard = manual

    if !p.active { withAnimation(PillMotion.morph) { p.active = true } }
    let wasOpen = p.expanded
    p.expanded = search
    if search {
      if !wasOpen && !p.query.isEmpty { p.query = "" }
      p.mergeResults()
    }
    layout(true)
    sync()
    if manual { NSApp.activate() }
    if search != wasOpen || (!search && p.drawerOpen) { setDrawer(search) }
    if manual && !search { win.makeKeyAndOrderFront(nil) }
    if manual { nextPoll = Date() }
  }

  func hideTools() {
    p.cancelPendingSubmit()
    keyboard = false
    outside = nil
    let savedPrior = prior
    prior = nil
    let hadDrawer = p.expanded || p.drawerOpen || drawer.isVisible
    if p.expanded || p.drawerOpen { closingUntil = Date().addingTimeInterval(0.38) }
    if hadDrawer {
      p.expanded = false
      setDrawer(false, restorePrior: savedPrior)
    }
    withAnimation(PillMotion.morph) { p.active = false }
    if win.isKeyWindow {
      win.makeFirstResponder(nil)
      win.resignKey()
    }
    if !hadDrawer, NSApp.isActive, settingsWindow?.isVisible != true,
      p.presentation != .fullscreen,
      let savedPrior, !savedPrior.isTerminated,
      savedPrior.bundleIdentifier != SpotifyBridge.bundleID
    {
      savedPrior.activate()
    }
    layout()
    sync()
  }

  private func activePhysicalScreen() -> NSScreen? {
    let vID = virtualDisplay?.displayID
    let physical = NSScreen.screens.filter { screenNumber(of: $0) != vID }
    let mouse = NSEvent.mouseLocation
    return physical.first(where: { $0.frame.contains(mouse) })
      ?? targetScreen()
      ?? physical.first
      ?? NSScreen.main
  }

  private func centeredWindowFrame(size: NSSize, on screen: NSScreen) -> NSRect {
    let area = screen.visibleFrame.insetBy(dx: 16, dy: 20)
    let w = min(size.width, max(240, area.width))
    let h = min(size.height, max(160, area.height))
    let x = round(area.midX - w / 2)
    let rawY = round(area.midY - h / 2 + area.height * 0.03)
    let y = min(max(rawY, area.minY), max(area.minY, area.maxY - h))
    return NSRect(x: x, y: y, width: w, height: h)
  }

  private func presentUtilityWindow(_ window: NSWindow, targetFrame: NSRect) {
    utilityWindowRevision += 1
    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let alreadyVisible = window.isVisible && window.alphaValue > 0.9
    if alreadyVisible {
      NSApp.activate()
      window.makeKeyAndOrderFront(nil)
      window.orderFrontRegardless()
      return
    }
    if reduce {
      window.alphaValue = 1
      window.setFrame(targetFrame, display: true)
      NSApp.activate()
      window.makeKeyAndOrderFront(nil)
      window.orderFrontRegardless()
      return
    }
    var startFrame = targetFrame
    startFrame.origin.y -= 10
    window.alphaValue = 0
    window.setFrame(startFrame, display: true)
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.22
      ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.30, 1.0)
      window.animator().alphaValue = 1
      window.animator().setFrame(targetFrame, display: true)
    }
  }

  private func dismissUtilityWindow(_ window: NSWindow?) {
    DropdownCoordinator.shared.closeImmediate()
    guard let window, window.isVisible else { return }
    utilityWindowRevision += 1
    let ticket = utilityWindowRevision
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      window.orderOut(nil)
      return
    }
    var endFrame = window.frame
    endFrame.origin.y -= 6
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.15
      ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      window.animator().alphaValue = 0
      window.animator().setFrame(endFrame, display: false)
    } completionHandler: {
      Task { @MainActor [weak self] in
        guard let self, self.utilityWindowRevision == ticket else { return }
        window.orderOut(nil)
        window.alphaValue = 1
      }
    }
  }

  func openSettings() {
    prior = nil
    if p.presentation == .fullscreen { dismissFullscreen(restorePrior: false) }
    if p.active { hideTools() }
    if settingsWindow == nil {
      let window = PillSettingsWindow(
        contentRect: NSMakeRect(0, 0, 756, 564),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      window.title = "Настройки Pill"
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.titlebarSeparatorStyle = .none
      window.isRestorable = false
      window.isReleasedWhenClosed = false
      window.isMovableByWindowBackground = false
      window.animationBehavior = .none
      window.tabbingMode = .disallowed
      window.collectionBehavior = [.fullScreenNone, .moveToActiveSpace]
      window.backgroundColor = SettingsPalette.windowNS
      let view = NSHostingView(rootView: SettingsView(p: p, host: self))
      view.sizingOptions = []
      window.contentView = view
      window.contentMinSize = NSSize(width: 664, height: 448)
      settingsWindow = window
    }
    guard let window = settingsWindow else { return }
    if window.isMiniaturized {
      window.deminiaturize(nil)
      NSApp.activate()
      window.makeKeyAndOrderFront(nil)
      return
    }
    let size = window.isVisible ? window.frame.size : NSSize(width: 756, height: 564)
    let target =
      activePhysicalScreen().map { centeredWindowFrame(size: size, on: $0) } ?? window.frame
    presentUtilityWindow(window, targetFrame: window.isVisible ? window.frame : target)
  }

  func closeSettings() {
    dismissUtilityWindow(settingsWindow)
  }

  func openStreamModal() {
    prior = nil
    if p.presentation == .fullscreen { dismissFullscreen(restorePrior: false) }
    if p.active { hideTools() }
    if streamModalWindow == nil {
      let window = StreamModalPanel(
        contentRect: NSMakeRect(0, 0, 344, 214),
        styleMask: [.borderless],
        backing: .buffered, defer: false)
      window.title = "Стрим"
      window.isOpaque = false
      window.backgroundColor = .clear
      window.hasShadow = true
      window.hidesOnDeactivate = false
      window.isMovableByWindowBackground = true
      window.isRestorable = false
      window.isReleasedWhenClosed = false
      window.animationBehavior = .none
      window.tabbingMode = .disallowed
      window.autorecalculatesKeyViewLoop = false
      window.level = .floating
      window.collectionBehavior = [.fullScreenNone, .moveToActiveSpace]
      window.appearance = NSAppearance(named: .darkAqua)
      let hostView = NSHostingView(
        rootView: StreamModalView(p: p, sound: streamSound, host: self))
      hostView.sizingOptions = []
      window.contentView = hostView
      streamModalWindow = window
    }
    guard let window = streamModalWindow else { return }
    window.contentView?.layoutSubtreeIfNeeded()
    let fitH = max(206, ceil(window.contentView?.fittingSize.height ?? 214))
    let size = NSSize(width: 344, height: fitH)
    let target =
      activePhysicalScreen().map { centeredWindowFrame(size: size, on: $0) }
      ?? NSRect(origin: window.frame.origin, size: size)
    presentUtilityWindow(window, targetFrame: window.isVisible ? window.frame : target)
  }

  func closeStreamModal() {
    dismissUtilityWindow(streamModalWindow)
  }

  func toggleEnabled() {
    prefs.set(enabled, forKey: "hidden")
    if enabled { sync() } else { hideTools() }
  }

  func togglePinned() {
    prefs.set(!pinned, forKey: "pinned")
  }

  func setMenuBarIconVisible(_ visible: Bool) {
    prefs.set(visible, forKey: "showMenuBarIcon")
    statusItem?.isVisible = visible
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if statusItem?.isVisible == false {
      openSettings()
    } else {
      show(false)
    }
    return false
  }

  func selectRow() {
    p.submitSelection()
  }

  private func handleSettingsShortcut(_ e: NSEvent) -> Bool {
    let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
    guard mods == .command else { return false }
    if e.keyCode == UInt16(kVK_ANSI_F) {
      NotificationCenter.default.post(name: .pillFindSettings, object: settingsWindow)
      return true
    }
    if e.keyCode == UInt16(kVK_ANSI_W) {
      closeSettings()
      return true
    }
    if e.keyCode == UInt16(kVK_ANSI_Comma) {
      openSettings()
      return true
    }
    return false
  }

  func key(_ e: NSEvent) -> Bool {
    if e.keyCode == UInt16(kVK_Tab) { return true }
    let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
    if mods == .command {
      if e.keyCode == UInt16(kVK_ANSI_Comma) {
        openSettings()
        return true
      }
      if e.keyCode == UInt16(kVK_ANSI_W), e.window === settingsWindow {
        closeSettings()
        return true
      }
      if e.keyCode == UInt16(kVK_Return), p.expanded, !p.home {
        p.openQueryInSpotify()
        return true
      }
    }

    if p.presentation == .fullscreen {
      if e.keyCode == UInt16(kVK_Escape) || e.keyCode == UInt16(kVK_ANSI_F) {
        dismissFullscreen()
        return true
      }
      if mods == .option, [UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow)].contains(e.keyCode) {
        p.jump(e.keyCode == UInt16(kVK_LeftArrow) ? -1 : 1, repeatKey: e.isARepeat)
        return true
      }
      guard mods.isEmpty else { return false }
      switch Int(e.keyCode) {
      case kVK_Space: p.control("toggle")
      case kVK_LeftArrow: p.control("previous")
      case kVK_RightArrow: p.control("next")
      case kVK_UpArrow: p.adjustVolume(delta: 6)
      case kVK_DownArrow: p.adjustVolume(delta: -6)
      case kVK_ANSI_S: p.toggleShuffle()
      case kVK_ANSI_R: p.toggleRepeat()
      case kVK_ANSI_L: p.toggleLikeInSpotify()
      case kVK_ANSI_T:
        withAnimation(PillMotion.expoOut(0.54)) { p.showLyrics.toggle() }
      default: return false
      }
      return true
    }

    if e.keyCode == UInt16(kVK_Escape) {
      hideTools()
      return true
    }
    if p.active && !p.expanded
      && [UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow)].contains(e.keyCode)
      && mods == .option
    {
      p.jump(e.keyCode == UInt16(kVK_LeftArrow) ? -1 : 1, repeatKey: e.isARepeat)
      return true
    }
    guard p.active, e.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
      return false
    }
    if p.expanded {
      if (drawer.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
      if [UInt16(kVK_DownArrow), UInt16(kVK_UpArrow)].contains(e.keyCode) {
        let hasFooter = p.searchState == .settled && !p.home && !p.matches.isEmpty
        let maxIndex = hasFooter ? p.matches.count : p.matches.count - 1
        guard maxIndex >= 0 else { return true }
        let down = e.keyCode == UInt16(kVK_DownArrow)
        if let cur = p.selection {
          if !down && cur == 0 {
            p.selection = nil
          } else {
            p.selection = min(maxIndex, max(0, cur + (down ? 1 : -1)))
          }
        } else {
          p.selection = down ? 0 : maxIndex
        }
        p.keyboardScrollTick += 1
        return true
      }
      if e.keyCode == UInt16(kVK_Return) {
        selectRow()
        return true
      }
      return false
    }
    switch Int(e.keyCode) {
    case kVK_Space: p.control("toggle")
    case kVK_LeftArrow: p.control("previous")
    case kVK_RightArrow: p.control("next")
    case kVK_Return: show(true)
    default: return false
    }
    return true
  }

  private func showStripMenu(at click: NSPoint) {
    defer {
      menuOpen = false
      outside = nil
      layout()
      sync()
    }
    guard win.isVisible, let screen = win.screen ?? targetScreen() else { return }
    let menu = options()
    menu.update()
    let origin = PanelPlacement.menuTopLeft(
      menu.size, strip: visibleStripFrame(), screen: screen.visibleFrame, clickX: click.x,
      avoid: p.expanded ? drawer.frame : nil)
    menu.popUp(positioning: nil, at: origin, in: nil)
  }

  @objc private func openMenu() {
    guard let item = statusItem, let button = item.button else { return }
    options().popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 3), in: button)
  }
}
