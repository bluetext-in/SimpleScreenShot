import SwiftUI
import Carbon

struct ShortcutRecorder: NSViewRepresentable {
    let action: ShortcutAction
    let manager: ShortcutManager

    func makeNSView(context: Context) -> ShortcutField {
        let field = ShortcutField()
        field.onRecord = { binding in
            manager.configure(binding, for: action)
            return manager.bindings[action]?.displayName ?? "Click to Record"
        }
        return field
    }

    func updateNSView(_ field: ShortcutField, context: Context) {
        field.previousValue = manager.bindings[action]?.displayName ?? "Click to Record"
        if field.window?.firstResponder !== field {
            field.stringValue = manager.bindings[action]?.displayName ?? "Click to Record"
        }
    }
}

final class ShortcutField: NSTextField {
    var onRecord: ((ShortcutBinding) -> String)?
    var previousValue = "Click to Record"
    override var acceptsFirstResponder: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isEditable = false
        isSelectable = false
        isBezeled = true
        alignment = .center
    }
    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        stringValue = "Press a shortcut…"
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            window?.makeFirstResponder(nil)
            stringValue = previousValue
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        var label = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); label += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); label += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); label += "⌘" }
        let key = event.charactersIgnoringModifiers?.uppercased() ?? "Key \(event.keyCode)"
        let value = onRecord?(ShortcutBinding(keyCode: UInt32(event.keyCode), modifiers: carbon, displayName: label + key))
        window?.makeFirstResponder(nil)
        stringValue = value ?? previousValue
    }
}
