import AppKit
import TaschenmesserCore
import SwiftUI

enum Permissions {
    static var controlName: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        return "Device Control and Data Access"
    }

    static var controlsEveryApp: Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionTargetBundleIdentifier": "*"] as CFDictionary)
    }

    static var controlsOnlySomeApps: Bool { AXIsProcessTrusted() && !controlsEveryApp }

    static var summary: String {
        controlsEveryApp ? "may control all apps" : controlsOnlySomeApps ? "may control some apps" : "may not control other apps"
    }

    static func askForControl() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        guard !controlsEveryApp,
              let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(page)
        ActivityLog.shared.note("Opened System Settings to ask for the permission")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings()
    private let hotKeys = HotKeyCenter()
    private var scroll: ScrollTap?
    private var clipboard: (manager: ClipboardManager, panel: ClipboardPanel)?
    private var windows: WindowManager?
    private var awake: AwakeManager?
    private var statusItem: NSStatusItem!
    private let activity = ActivityLog.shared
    private var lastScrollNote = Date()
    private var notedTools: Set<Tool>?
    private var notedScrolling: Bool?
    private lazy var settingsScene = NSHostingSceneRepresentation { [settings, hotKeys] in
        Settings { SettingsView(settings: settings, hotKeys: hotKeys) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editingMenu()
        NSApp.addSceneRepresentation(settingsScene)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        hotKeys.onPress = { [weak self] in self?.run($0) }
        settings.onShowActivity = { [weak self] in self?.noteScrolling() }
        settings.onChange = { [weak self] in self?.applySettings() }
        activity.note("Taschenmesser started. It \(Permissions.summary)")
        applySettings()
        if settings.awakeOnLaunch { awake?.start(for: nil) }

        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            if !settings.isTrusted { showSettings() }
        }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkRegularly() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        noteScrolling()
        awake?.stop(because: "Taschenmesser quits")
        activity.note("Taschenmesser quit")
    }

    private func noteScrolling() {
        lastScrollNote = Date()
        scroll?.noteActivity()
    }

    private func checkRegularly() {
        if Date().timeIntervalSince(lastScrollNote) >= 300 { noteScrolling() }
        checkPermission()
    }

    private func checkPermission() {
        let partly = Permissions.controlsOnlySomeApps
        let trusted = Permissions.controlsEveryApp
        if partly != settings.isPartlyTrusted || trusted != settings.isTrusted {
            activity.note("The permission changed. Taschenmesser \(Permissions.summary)")
        }
        if partly != settings.isPartlyTrusted { settings.isPartlyTrusted = partly }
        guard trusted != settings.isTrusted else { return }
        settings.isTrusted = trusted
        applySettings()
    }

    private func noteSwitches() {
        if let notedTools {
            for tool in Tool.allCases where notedTools.contains(tool) != settings.tools.contains(tool) {
                activity.note("\(tool.title) was turned " + (settings.tools.contains(tool) ? "on" : "off"), tool: tool)
            }
        }
        if let notedScrolling, notedScrolling != settings.scrollEnabled {
            activity.note("Adjusting scrolling was turned " + (settings.scrollEnabled ? "on" : "off"), tool: .scrolling)
        }
        notedTools = settings.tools
        notedScrolling = settings.scrollEnabled
    }

    private func applySettings() {
        activity.setFile(settings.activityOnDisk ? ActivityLog.storedFile : nil)
        if !settings.activityOnDisk { ActivityLog.erase(ActivityLog.storedFile) }
        noteSwitches()
        applyScrolling()
        applyClipboard()
        applyWindows()
        applyAwake()
        var shortcuts: [Command: Shortcut] = [:]
        for command in Command.all where settings.tools.contains(command.tool) {
            shortcuts[command] = settings.shortcut(for: command)
        }
        hotKeys.set(shortcuts)
        updateIcon()
    }

    private func applyScrolling() {
        guard settings.tools.contains(.scrolling) else {
            scroll?.apply(isActive: false, rules: [:])
            noteScrolling()
            scroll = nil
            return
        }
        if scroll == nil {
            let tap = ScrollTap()
            tap.onScroll = { [weak self] in self?.settings.noteScrolling(of: $0) }
            scroll = tap
        }
        scroll?.apply(isActive: settings.scrollEnabled && settings.isTrusted, rules: settings.scrollCatalog.rules)
    }

    private func applyClipboard() {
        guard settings.tools.contains(.clipboard) else {
            clipboard?.panel.close()
            clipboard?.manager.setEnabled(false)
            clipboard = nil
            return
        }
        if clipboard == nil {
            let manager = ClipboardManager(), panel = ClipboardPanel(manager: manager)
            manager.onChange = { [weak panel] in panel?.refresh() }
            clipboard = (manager, panel)
        }
        guard let clipboard else { return }
        clipboard.manager.history.limit = settings.clipboardLimit
        clipboard.manager.ignoredApps = Set(settings.ignoredApps)
        clipboard.manager.setStoredOnDisk(settings.clipboardOnDisk)
        clipboard.manager.setEnabled(true)
        clipboard.panel.pasteOnReturn = settings.pasteOnReturn
    }

    private func applyWindows() {
        guard settings.tools.contains(.windows) else {
            windows?.setSnapping(false)
            windows = nil
            return
        }
        if windows == nil { windows = WindowManager() }
        windows?.setSnapping(settings.snapByDragging && settings.isTrusted)
    }

    private func applyAwake() {
        guard settings.tools.contains(.awake) else {
            awake?.stop()
            awake = nil
            return
        }
        if awake == nil {
            let manager = AwakeManager()
            manager.onChange = { [weak self] in self?.updateIcon() }
            awake = manager
        }
        awake?.allowDisplaySleep = settings.allowDisplaySleep
        awake?.batteryThreshold = settings.batteryThreshold
    }

    private func run(_ command: Command) {
        switch command {
        case .showClipboard: clipboard?.panel.toggle()
        case .toggleAwake: awake?.toggle()
        case .window(let action):
            if settings.isTrusted { windows?.performOnFocusedWindow(action) } else { Permissions.askForControl() }
        }
    }

    private func updateIcon() {
        let isAwake = awake?.isActive == true
        statusItem.button?.image = isAwake ? MenuBarIcon.open : MenuBarIcon.folded
        statusItem.button?.toolTip = isAwake ? "Taschenmesser: keeping your Mac awake" : "Taschenmesser"
        statusItem.button?.setAccessibilityLabel(statusItem.button?.toolTip)
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseDown, let awake {
            awake.toggle()
            return
        }
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        if !settings.isTrusted, settings.needsAccessibility {
            menu.add("Allow \(Permissions.controlName)…", symbol: "exclamationmark.triangle") { Permissions.askForControl() }
            menu.addItem(.separator())
        }

        if let awake {
            menu.add(awakeTitle, symbol: "cup.and.saucer", checked: awake.isActive, shortcut: settings.shortcut(for: .toggleAwake)) { awake.toggle() }
            let durations = NSMenu()
            for (title, minutes) in [("10 Minutes", 10), ("30 Minutes", 30), ("1 Hour", 60), ("3 Hours", 180), ("8 Hours", 480)] {
                durations.add(title) { awake.start(for: TimeInterval(minutes * 60)) }
            }
            menu.add("Keep Awake For", symbol: "timer", submenu: durations)
            menu.addItem(.separator())
        }

        if scroll != nil {
            menu.add("Adjust Scrolling", symbol: "computermouse", checked: settings.scrollEnabled) { [settings] in settings.scrollEnabled.toggle() }
            menu.addItem(.separator())
        }

        if let clipboard {
            if clipboard.manager.isBlockedBySystem {
                menu.addItem(NSMenuItem(title: "macOS blocks reading the clipboard (see Privacy & Security)", action: nil, keyEquivalent: ""))
            }
            menu.add("Clipboard History", symbol: "clipboard", shortcut: settings.shortcut(for: .showClipboard)) { clipboard.panel.toggle() }
            menu.add("Clear Clipboard History…", symbol: "trash") { [weak self] in self?.confirmClearingHistory() }
            menu.addItem(.separator())
        }

        if windows != nil {
            let actions = NSMenu()
            for (index, group) in WindowAction.groups.enumerated() {
                if index > 0 { actions.addItem(.separator()) }
                for action in group {
                    actions.add(action.title, shortcut: settings.shortcut(for: .window(action))) { [weak self] in self?.run(.window(action)) }
                }
            }
            menu.add("Arrange Window", symbol: "macwindow", submenu: actions)
            menu.addItem(.separator())
        }

        menu.add("Activity…", symbol: "list.bullet.rectangle") { [weak self] in
            self?.settings.page = .activity
            self?.showSettings()
        }
        menu.add("Settings…", symbol: "gearshape") { [weak self] in self?.showSettings() }
        menu.add("Quit Taschenmesser") { NSApp.terminate(nil) }
        return menu
    }

    private var awakeTitle: String {
        guard let awake, awake.isActive, let end = awake.endDate else { return "Keep Awake" }
        return "Keep Awake until " + end.formatted(date: .omitted, time: .shortened)
    }

    private func confirmClearingHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear the clipboard history?"
        alert.informativeText = "Pinned entries are kept."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { clipboard?.manager.clear() }
    }

    private func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        settingsScene.environment.openSettings()
    }

    private static func editingMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let menu = NSMenu()
        menu.addItem(NSMenuItem())
        let item = NSMenuItem()
        item.submenu = edit
        menu.addItem(item)
        return menu
    }
}

private final class MenuAction: NSObject {
    private let work: () -> Void
    init(_ work: @escaping () -> Void) { self.work = work }
    @objc func run() { work() }
}

private extension NSMenu {
    func add(_ title: String, symbol: String? = nil, checked: Bool = false, shortcut: Shortcut? = nil, _ work: @escaping () -> Void) {
        let action = MenuAction(work)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        item.state = checked ? .on : .off
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if let shortcut {
            let text = NSMutableAttributedString(string: title + "   ", attributes: [.font: NSFont.menuFont(ofSize: 0)])
            text.append(NSAttributedString(string: KeyboardLayout.label(for: shortcut), attributes: [
                .font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor,
            ]))
            item.attributedTitle = text
        }
        addItem(item)
    }

    func add(_ title: String, symbol: String, submenu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.submenu = submenu
        addItem(item)
    }
}
