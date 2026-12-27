import AppKit
import Carbon.HIToolbox
import TaschenmesserCore

final class ClipboardManager {
    let history = ClipboardHistory()
    var ignoredApps: Set<String> = []
    var onChange: () -> Void = {}

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Taschenmesser/Clipboard")

    private let pasteboard = NSPasteboard.general
    private var timer: Timer?
    private var lastChange = 0
    private var pendingPaste: Task<Void, Error>?

    func setEnabled(_ enabled: Bool) {
        if enabled, timer == nil {
            lastChange = pasteboard.changeCount
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !enabled {
            timer?.invalidate()
            timer = nil
        }
    }

    func setStoredOnDisk(_ onDisk: Bool) {
        history.setFolder(onDisk ? Self.folder : nil)
        if !onDisk { ClipboardHistory.erase(Self.folder) }
    }

    var isBlockedBySystem: Bool { pasteboard.accessBehavior == .alwaysDeny }

    private func poll() {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        guard let items = pasteboard.pasteboardItems else { return note("Could not read a copy") }
        guard PasteboardTypes.mayRecord((pasteboard.types ?? []).map(\.rawValue)),
              items.allSatisfy({ PasteboardTypes.mayRecord($0.types.map(\.rawValue)) }) else {
            return note("Skipped a copy marked as confidential or temporary")
        }

        let app = NSWorkspace.shared.frontmostApplication
        if let id = app?.bundleIdentifier, ignoredApps.contains(id) {
            return note("Skipped a copy from \(app?.localizedName ?? id), which you excluded")
        }

        let contents = items.map { item in
            var data: [String: Data] = [:]
            for type in item.types where PasteboardTypes.kept.contains(type.rawValue) {
                if type == .tiff, item.types.contains(.png) { continue }
                data[type.rawValue] = item.data(forType: type)
            }
            return data
        }
        guard let clip = ClipItem(contents: contents, source: app?.localizedName) else {
            return note("Skipped a copy without text, image or file")
        }
        guard clip.byteCount <= ClipboardHistory.maxItemBytes else { return note("Skipped a copy that is too large") }
        history.add(clip)
        note("Saved \(Self.kindName(clip)) copied in \(app?.localizedName ?? "an unknown app")")
        onChange()
    }

    func copy(_ clip: ClipItem, plainText: Bool = false) {
        pasteboard.clearContents()
        if plainText {
            pasteboard.setString(clip.text ?? clip.searchText, forType: .string)
        } else {
            pasteboard.writeObjects(clip.contents.map { content in
                let item = NSPasteboardItem()
                for (type, data) in content { item.setData(data, forType: .init(type)) }
                return item
            })
        }
        lastChange = pasteboard.changeCount
        history.touch(clip.id)
        note("Put \(Self.kindName(clip)) from the history on the clipboard" + (plainText ? " as plain text" : ""))
        onChange()
    }

    func delete(_ clip: ClipItem) {
        history.delete(clip.id)
        note("Deleted \(Self.kindName(clip)) from the history")
    }

    func clear() {
        history.clear()
        note("Cleared the history, except pinned entries")
    }

    private func note(_ text: String) { ActivityLog.shared.note(text, tool: .clipboard) }

    private static func kindName(_ clip: ClipItem) -> String {
        switch clip.kind {
        case .text: return "text"
        case .image: return "an image"
        case .files: return "files"
        }
    }

    func pressPaste() {
        guard AXIsProcessTrusted() else { return Permissions.askForControl() }
        cancelPaste()
        pendingPaste = Task {
            try await Task.sleep(for: .milliseconds(100))
            let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskShift, .maskControl]
            let limit = ContinuousClock.now + .seconds(2)
            while !CGEventSource.flagsState(.hidSystemState).isDisjoint(with: modifiers) {
                guard ContinuousClock.now < limit else {
                    note("Did not press ⌘V, because other keys were held down")
                    return NSSound.beep()
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            let key = KeyboardLayout.keyCode(for: "v") ?? UInt16(kVK_ANSI_V)
            let source = CGEventSource(stateID: .combinedSessionState)
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return }
            for event in [down, up] {
                event.flags = .maskCommand
                event.post(tap: .cgSessionEventTap)
            }
            note("Pressed ⌘V in \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "an unknown app")")
        }
    }

    func cancelPaste() { pendingPaste?.cancel() }
}
