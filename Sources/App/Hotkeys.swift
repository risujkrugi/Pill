import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

@MainActor final class Hotkeys: ObservableObject {
  nonisolated static let signature: OSType = 0x5049_4C4C
  private static let storageKey = "hotkeyBindings"

  @Published private(set) var bindings: [HotkeyAction: HotkeyBinding]
  @Published private(set) var registrationErrors: [HotkeyAction: OSStatus] = [:]
  var onTrigger: ((HotkeyAction, Bool) -> Void)?

  private nonisolated(unsafe) var refs: [EventHotKeyRef] = []
  private nonisolated(unsafe) var handlerRef: EventHandlerRef?
  private var actionByID: [UInt32: HotkeyAction] = [:]
  private var heldID: UInt32?
  private var repeatTask: Task<Void, Never>?

  private static func defaultBindingsMap() -> [HotkeyAction: HotkeyBinding] {
    var out = [HotkeyAction: HotkeyBinding]()
    for action in HotkeyAction.allCases {
      if let binding = action.defaultBinding {
        out[action] = binding
      }
    }
    return out
  }

  init() {
    if prefs.bool(forKey: "hotkeysMigratedV24"),
      let data = prefs.data(forKey: Self.storageKey),
      let decoded = try? JSONDecoder().decode([String: HotkeyBinding].self, from: data)
    {
      bindings = decoded.reduce(into: [:]) { out, pair in
        if let action = HotkeyAction(rawValue: pair.key) {
          out[action] = pair.value
        }
      }
    } else {
      bindings = Self.defaultBindingsMap()
      prefs.set(true, forKey: "hotkeysMigratedV24")
      save()
    }
  }

  deinit {
    if let handlerRef {
      RemoveEventHandler(handlerRef)
    }
    for ref in refs {
      UnregisterEventHotKey(ref)
    }
  }

  func registerAll() {
    unregisterAll()
    registrationErrors.removeAll()
    actionByID.removeAll()

    var installStatus: OSStatus = noErr
    if handlerRef == nil {
      let eventSpecs = [
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard),
          eventKind: UInt32(kEventHotKeyPressed)),
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard),
          eventKind: UInt32(kEventHotKeyReleased)),
      ]
      var installed: EventHandlerRef?
      installStatus = InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, userData in
          guard let userData, let event else { return OSStatus(eventNotHandledErr) }
          var hotKeyID = EventHotKeyID()
          let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID)
          guard status == noErr, hotKeyID.signature == Hotkeys.signature else {
            return OSStatus(eventNotHandledErr)
          }
          let manager = Unmanaged<Hotkeys>.fromOpaque(userData).takeUnretainedValue()
          let id = hotKeyID.id
          let kind = GetEventKind(event)
          MainActor.assumeIsolated {
            if kind == UInt32(kEventHotKeyReleased) {
              manager.handleHotKeyRelease(id: id)
            } else {
              manager.handleHotKeyPress(id: id)
            }
          }
          return noErr
        },
        eventSpecs.count,
        eventSpecs,
        Unmanaged.passUnretained(self).toOpaque(),
        &installed)
      if installStatus == noErr {
        handlerRef = installed
      }
    }

    for (index, action) in HotkeyAction.allCases.enumerated() {
      guard let binding = bindings[action] else { continue }
      guard installStatus == noErr else {
        registrationErrors[action] = installStatus
        continue
      }
      let id = UInt32(index + 1)
      var ref: EventHotKeyRef?
      let status = RegisterEventHotKey(
        binding.keyCode,
        binding.modifiers,
        EventHotKeyID(signature: Self.signature, id: id),
        GetApplicationEventTarget(),
        0,
        &ref)
      if status == noErr, let ref {
        refs.append(ref)
        actionByID[id] = action
      } else {
        registrationErrors[action] = status
      }
    }
  }

  func update(_ action: HotkeyAction, binding: HotkeyBinding?) {
    if let binding {
      for (other, existing) in bindings
      where other != action && existing.comboKey == binding.comboKey {
        bindings.removeValue(forKey: other)
        registrationErrors.removeValue(forKey: other)
      }
      bindings[action] = binding
    } else {
      bindings.removeValue(forKey: action)
    }
    registrationErrors.removeValue(forKey: action)
    save()
    registerAll()
  }

  func resetDefaults() {
    bindings = Self.defaultBindingsMap()
    save()
    registerAll()
  }

  func display(for action: HotkeyAction) -> String {
    bindings[action]?.displayString ?? "Не задано"
  }

  static func binding(from event: NSEvent) -> HotkeyBinding? {
    guard event.type == .keyDown else { return nil }
    let keyCode = UInt32(event.keyCode)
    guard !modifierKeyCodes.contains(Int(keyCode)) else { return nil }
    let mods = carbonModifiers(from: event.modifierFlags)
    guard mods != 0 || functionKeyCodes.contains(Int(keyCode)) else { return nil }
    let label = formatModifiers(mods) + formatKeyCode(keyCode)
    return HotkeyBinding(keyCode: keyCode, modifiers: mods, displayString: label)
  }

  static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
    var result: UInt32 = 0
    if flags.contains(.control) { result |= UInt32(controlKey) }
    if flags.contains(.option) { result |= UInt32(optionKey) }
    if flags.contains(.shift) { result |= UInt32(shiftKey) }
    if flags.contains(.command) { result |= UInt32(cmdKey) }
    return result
  }

  static func formatKeyCode(_ keyCode: UInt32) -> String {
    switch Int(keyCode) {
    case kVK_Space: return "Space"
    case kVK_LeftArrow: return "←"
    case kVK_RightArrow: return "→"
    case kVK_UpArrow: return "↑"
    case kVK_DownArrow: return "↓"
    case kVK_Return, kVK_ANSI_KeypadEnter: return "↩"
    case kVK_Delete: return "⌫"
    case kVK_ForwardDelete: return "⌦"
    case kVK_Tab: return "⇥"
    case kVK_Escape: return "⎋"
    case kVK_Home: return "↖"
    case kVK_End: return "↘"
    case kVK_PageUp: return "⇞"
    case kVK_PageDown: return "⇟"
    case kVK_F1: return "F1"
    case kVK_F2: return "F2"
    case kVK_F3: return "F3"
    case kVK_F4: return "F4"
    case kVK_F5: return "F5"
    case kVK_F6: return "F6"
    case kVK_F7: return "F7"
    case kVK_F8: return "F8"
    case kVK_F9: return "F9"
    case kVK_F10: return "F10"
    case kVK_F11: return "F11"
    case kVK_F12: return "F12"
    default: return keyLabels[Int(keyCode)] ?? "Key \(keyCode)"
    }
  }

  private func handleHotKeyPress(id: UInt32) {
    guard let action = actionByID[id] else { return }
    repeatTask?.cancel()
    heldID = nil
    onTrigger?(action, false)

    guard action.isRepeatable else { return }
    heldID = id
    repeatTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(280))
      while !Task.isCancelled {
        guard let self, self.heldID == id else { break }
        self.onTrigger?(action, true)
        try? await Task.sleep(for: .milliseconds(160))
      }
    }
  }

  private func handleHotKeyRelease(id: UInt32) {
    if heldID == id {
      heldID = nil
      repeatTask?.cancel()
      repeatTask = nil
    }
  }

  private func unregisterAll() {
    heldID = nil
    repeatTask?.cancel()
    repeatTask = nil
    for ref in refs {
      UnregisterEventHotKey(ref)
    }
    refs.removeAll()
  }

  private func save() {
    let raw = Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.rawValue, $0.value) })
    if let data = try? JSONEncoder().encode(raw) {
      prefs.set(data, forKey: Self.storageKey)
    }
  }

  private static func formatModifiers(_ mods: UInt32) -> String {
    var s = ""
    if mods & UInt32(controlKey) != 0 { s += "⌃" }
    if mods & UInt32(optionKey) != 0 { s += "⌥" }
    if mods & UInt32(shiftKey) != 0 { s += "⇧" }
    if mods & UInt32(cmdKey) != 0 { s += "⌘" }
    return s
  }

  private static let functionKeyCodes: Set<Int> = [
    kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
    kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
  ]

  private static let modifierKeyCodes: Set<Int> = [
    kVK_Shift, kVK_RightShift, kVK_Control, kVK_RightControl,
    kVK_Option, kVK_RightOption, kVK_Command, kVK_RightCommand,
    kVK_CapsLock, kVK_Function,
  ]

  private static let keyLabels: [Int: String] = [
    kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
    kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
    kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
    kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
    kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
    kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
    kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
    kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
    kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
    kVK_ANSI_8: "8", kVK_ANSI_9: "9",
    kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
    kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
    kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
    kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
    kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\",
    kVK_ANSI_Grave: "`",
  ]
}
