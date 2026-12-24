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
        guard let items = pasteboard.pasteboardItems else { return }
        guard PasteboardTypes.mayRecord((pasteboard.types ?? []).map(\.rawValue)),
              items.allSatisfy({ PasteboardTypes.mayRecord($0.types.map(\.rawValue)) }) else { return }

        let app = NSWorkspace.shared.frontmostApplication
        if let id = app?.bundleIdentifier, ignoredApps.contains(id) { return }

        let contents = items.map { item in
            var data: [String: Data] = [:]
            for type in item.types where PasteboardTypes.kept.contains(type.rawValue) {
                if type == .tiff, item.types.contains(.png) { continue }
                data[type.rawValue] = item.data(forType: type)
            }
            return data
        }
        guard let clip = ClipItem(contents: contents, source: app?.localizedName) else { return }
        history.add(clip)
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
        onChange()
    }

    func pressPaste() {
        guard AXIsProcessTrusted() else { return Permissions.askForAccessibility() }
        cancelPaste()
        pendingPaste = Task {
            try await Task.sleep(for: .milliseconds(100))
            let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskShift, .maskControl]
            let limit = ContinuousClock.now + .seconds(2)
            while !CGEventSource.flagsState(.hidSystemState).isDisjoint(with: modifiers) {
                guard ContinuousClock.now < limit else { return NSSound.beep() }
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
        }
    }

    func cancelPaste() { pendingPaste?.cancel() }
}
