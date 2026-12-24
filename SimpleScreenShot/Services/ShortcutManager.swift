import AppKit
import Carbon
import Observation

enum ShortcutAction: String, CaseIterable, Identifiable {
    // Raw values are stored in preferences ("shortcut.<rawValue>"); never rename them.
    case region, fullScreen, allDisplays, window, fullScreenToClipboard, clipboardHistory
    var id: String { rawValue }
    var title: String {
        switch self {
        case .region: "Capture Region"
        case .fullScreen: "Capture Full Screen"
        case .allDisplays: "Capture All Displays"
        case .window: "Capture Front Window"
        case .fullScreenToClipboard: "Full Screen to Clipboard"
        case .clipboardHistory: "Open Clipboard History"
        }
    }
    var hotKeyID: UInt32 {
        switch self {
        case .region: 1
        case .fullScreen: 2
        case .window: 3
        case .fullScreenToClipboard: 4
        case .clipboardHistory: 5
        case .allDisplays: 6
        }
    }
}

struct ShortcutBinding: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let displayName: String
}

@MainActor @Observable
final class ShortcutManager {
    private static var nextSignature: OSType = 0x53530000
    private(set) var bindings: [ShortcutAction: ShortcutBinding] = [:]
    private(set) var errorMessage: String?
    var onAction: ((ShortcutAction) -> Void)?
    @ObservationIgnored private var refs: [ShortcutAction: EventHotKeyRef] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?
    private let defaults: UserDefaults
    private let signature: OSType

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        signature = Self.nextSignature
        Self.nextSignature &+= 1
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr else { return status }
            let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()
            return MainActor.assumeIsolated {
                manager.handle(identifier) ? noErr : OSStatus(eventNotHandledErr)
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else {
            errorMessage = "Could not install the global shortcut handler (error \(result))."
            return
        }
        for action in ShortcutAction.allCases {
            guard let data = defaults.data(forKey: key(for: action)) else { continue }
            do {
                let binding = try JSONDecoder().decode(ShortcutBinding.self, from: data)
                try register(binding, for: action)
            } catch {
                errorMessage = "Could not restore \(action.title): \(error.localizedDescription)"
            }
        }
    }

    isolated deinit {
        for ref in refs.values {
            let status = UnregisterEventHotKey(ref)
            if status != noErr { NSLog("Could not unregister a shortcut: %d", status) }
        }
        if let handler {
            let status = RemoveEventHandler(handler)
            if status != noErr { NSLog("Could not remove shortcut handler: %d", status) }
        }
    }

    func configure(_ binding: ShortcutBinding, for action: ShortcutAction) {
        do {
            guard binding.modifiers & UInt32(cmdKey | controlKey | optionKey) != 0 else {
                throw ShortcutError.modifierRequired
            }
            guard !bindings.contains(where: { $0.key != action && $0.value.keyCode == binding.keyCode && $0.value.modifiers == binding.modifiers }) else {
                throw ShortcutError.duplicate
            }
            try checkSystemConflict(binding)
            let previous = bindings[action]
            if let ref = refs[action] {
                let status = UnregisterEventHotKey(ref)
                guard status == noErr else { throw ShortcutError.system(status) }
                refs.removeValue(forKey: action)
            }
            bindings.removeValue(forKey: action)
            do {
                try register(binding, for: action)
            } catch {
                if let previous {
                    do { try register(previous, for: action) }
                    catch {
                        defaults.removeObject(forKey: key(for: action))
                        throw ShortcutError.restoreFailed(error.localizedDescription)
                    }
                }
                throw error
            }
            defaults.set(try JSONEncoder().encode(binding), forKey: key(for: action))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clear(_ action: ShortcutAction) {
        if let ref = refs[action] {
            let status = UnregisterEventHotKey(ref)
            guard status == noErr else {
                errorMessage = ShortcutError.system(status).localizedDescription
                return
            }
        }
        refs.removeValue(forKey: action)
        bindings.removeValue(forKey: action)
        defaults.removeObject(forKey: key(for: action))
        errorMessage = nil
    }

    private func register(_ binding: ShortcutBinding, for action: ShortcutAction) throws {
        try checkSystemConflict(binding)
        guard handler != nil else { throw ShortcutError.handlerUnavailable }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(binding.keyCode, binding.modifiers,
                                         EventHotKeyID(signature: signature, id: action.hotKeyID),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { throw ShortcutError.system(status) }
        refs[action] = ref
        bindings[action] = binding
    }

    private func checkSystemConflict(_ binding: ShortcutBinding) throws {
        var keys: Unmanaged<CFArray>?
        let status = CopySymbolicHotKeys(&keys)
        guard status == noErr, let array = keys?.takeRetainedValue() as? [[String: Any]] else {
            throw ShortcutError.conflictCheckFailed(status)
        }
        let cocoaModifiers = Self.cocoaModifiers(binding.modifiers)
        let mask = NSEvent.ModifierFlags([.command, .shift, .option, .control]).rawValue
        let conflict = array.contains { item in
            guard item["kHISymbolicHotKeyEnabled"] as? Bool == true,
                  let code = item["kHISymbolicHotKeyCode"] as? UInt32,
                  let modifiers = item["kHISymbolicHotKeyModifiers"] as? UInt32,
                  code == binding.keyCode else { return false }
            return modifiers == binding.modifiers || (UInt(modifiers) & mask) == cocoaModifiers
        }
        if conflict { throw ShortcutError.systemConflict }
    }

    private static func cocoaModifiers(_ modifiers: UInt32) -> UInt {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        return flags.rawValue
    }

    private func key(for action: ShortcutAction) -> String { "shortcut.\(action.rawValue)" }
    private func handle(_ identifier: EventHotKeyID) -> Bool {
        guard identifier.signature == signature,
              let action = ShortcutAction.allCases.first(where: { $0.hotKeyID == identifier.id }) else { return false }
        onAction?(action)
        return true
    }
}

private enum ShortcutError: LocalizedError {
    case modifierRequired, duplicate, systemConflict, handlerUnavailable
    case conflictCheckFailed(OSStatus), system(OSStatus), restoreFailed(String)
    var errorDescription: String? {
        switch self {
        case .modifierRequired: "Include Command, Control, or Option in the shortcut."
        case .duplicate: "That shortcut is already assigned in this app."
        case .systemConflict: "That shortcut is used by macOS. Choose another shortcut."
        case .handlerUnavailable: "The global shortcut handler is unavailable."
        case .conflictCheckFailed(let status): "Could not check macOS shortcuts (error \(status)); the shortcut was not registered."
        case .system(let status): "macOS could not register the shortcut (error \(status))."
        case .restoreFailed(let reason): "The previous shortcut could not be restored: \(reason)"
        }
    }
}
