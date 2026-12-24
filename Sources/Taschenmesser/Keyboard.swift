import AppKit
import Carbon.HIToolbox
import Observation
import TaschenmesserCore

enum KeyboardLayout {
    private static let named: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20",
    ]

    static func label(for shortcut: Shortcut) -> String {
        let key = named[Int(shortcut.keyCode)] ?? character(for: UInt16(shortcut.keyCode))?.uppercased()
        return shortcut.modifierSymbols + (key ?? "Key \(shortcut.keyCode)")
    }

    static func keyCode(for character: String) -> UInt16? {
        (0..<UInt16(128)).first { self.character(for: $0) == character }
    }

    static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes -> OSStatus in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, buffer.count, &length, &buffer)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: buffer, count: length)
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : text
    }
}

extension Shortcut {
    init(event: NSEvent) {
        var modifiers: Modifiers = []
        let flags = event.modifierFlags
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        self.init(UInt32(event.keyCode), modifiers)
    }
}

@Observable
final class HotKeyCenter {
    @ObservationIgnored var onPress: (Command) -> Void = { _ in }
    private(set) var failed: Set<Command> = []
    @ObservationIgnored var isSuspended = false { didSet { if isSuspended != oldValue { register() } } }

    @ObservationIgnored private var wanted: [Command: Shortcut] = [:]
    @ObservationIgnored private var registered: [EventHotKeyRef] = []
    @ObservationIgnored private var commands: [UInt32: Command] = [:]
    private static let signature: OSType = 0x504B_4E46

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let context else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            let number = id.id
            MainActor.assumeIsolated {
                if let command = center.commands[number] { center.onPress(command) }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    func set(_ shortcuts: [Command: Shortcut]) {
        guard shortcuts != wanted else { return }
        wanted = shortcuts
        register()
    }

    private func register() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        commands = [:]
        failed = []
        guard !isSuspended else { return }
        for (index, entry) in wanted.enumerated() {
            let number = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(entry.value.keyCode, entry.value.modifiers.rawValue,
                                             EventHotKeyID(signature: Self.signature, id: number),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered.append(ref)
                commands[number] = entry.key
            } else {
                failed.insert(entry.key)
            }
        }
    }
}
