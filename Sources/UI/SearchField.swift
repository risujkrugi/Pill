import SwiftUI

final class QueryField: NSTextField {
  override var acceptsFirstResponder: Bool { true }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, let window = self.window else { return }
      window.makeFirstResponder(self)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let editor = currentEditor()
    {
      switch event.keyCode {
      case 0: editor.selectAll(nil)
      case 6: editor.undoManager?.undo()
      case 7: editor.cut(nil)
      case 8: editor.copy(nil)
      case 9: editor.paste(nil)
      default: return super.performKeyEquivalent(with: event)
      }
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}

struct SearchField: NSViewRepresentable {
  let player: Player

  @MainActor final class Handler: NSObject, NSTextFieldDelegate {
    let p: Player
    init(_ p: Player) { self.p = p }

    func controlTextDidChange(_ note: Notification) {
      guard let field = note.object as? NSTextField,
        (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
      else { return }
      if p.query != field.stringValue { p.query = field.stringValue }
    }
  }

  func makeCoordinator() -> Handler { Handler(player) }

  func makeNSView(context: Context) -> QueryField {
    let f = QueryField()
    f.isBordered = false
    f.drawsBackground = false
    f.focusRingType = .none
    f.isEditable = true
    f.isSelectable = true
    f.usesSingleLineMode = true
    f.cell?.isScrollable = true
    f.font = .systemFont(ofSize: 13)
    f.textColor = .white
    f.placeholderAttributedString = NSAttributedString(
      string: "Поиск",
      attributes: [
        .foregroundColor: NSColor.white.withAlphaComponent(0.45),
        .font: NSFont.systemFont(ofSize: 12.5),
      ]
    )
    f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    player.fieldRef = f
    f.delegate = context.coordinator
    f.setAccessibilityLabel("Поиск")
    f.stringValue = player.query
    return f
  }

  func updateNSView(_ f: QueryField, context: Context) {
    if (f.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
    if player.query != f.stringValue {
      f.stringValue = player.query
      if player.query.isEmpty {
        f.currentEditor()?.string = ""
        f.window?.makeFirstResponder(f)
      }
    }
  }
}
