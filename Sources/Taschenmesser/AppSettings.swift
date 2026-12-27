import ApplicationServices
import Foundation
import Observation
import TaschenmesserCore

enum SettingsPage: Hashable {
    case general, activity
    case tool(Tool)
}

@Observable
final class AppSettings {
    private let defaults = UserDefaults.standard
    @ObservationIgnored var onChange: () -> Void = {}

    @ObservationIgnored var onShowActivity: () -> Void = {}

    var page = SettingsPage.general
    private(set) var tools: Set<Tool>

    var isTrusted = Permissions.controlsEveryApp
    var isPartlyTrusted = Permissions.controlsOnlySomeApps

    var scrollCatalog: ScrollCatalog { didSet { save("scroll.catalog", try? JSONEncoder().encode(scrollCatalog)) } }
    private(set) var lastScrolled: String?
    var scrollEnabled: Bool { didSet { save("scroll.enabled", scrollEnabled) } }

    var clipboardLimit: Int { didSet { save("clipboard.limit", clipboardLimit) } }
    var clipboardOnDisk: Bool { didSet { save("clipboard.onDisk", clipboardOnDisk) } }
    var pasteOnReturn: Bool { didSet { save("clipboard.pasteOnReturn", pasteOnReturn) } }
    var ignoredApps: [String] { didSet { save("clipboard.ignoredApps", ignoredApps) } }

    var snapByDragging: Bool { didSet { save("windows.snap", snapByDragging) } }

    var awakeOnLaunch: Bool { didSet { save("awake.onLaunch", awakeOnLaunch) } }
    var allowDisplaySleep: Bool { didSet { save("awake.allowDisplaySleep", allowDisplaySleep) } }
    var batteryThreshold: Int { didSet { save("awake.batteryThreshold", batteryThreshold) } }

    var activityOnDisk: Bool { didSet { save("activity.onDisk", activityOnDisk) } }

    private var customShortcuts: [String: Shortcut?] {
        didSet { save("shortcuts", try? JSONEncoder().encode(customShortcuts)) }
    }

    init() {
        let stored = UserDefaults.standard
        func bool(_ key: String, _ fallback: Bool) -> Bool { stored.object(forKey: key) as? Bool ?? fallback }
        func int(_ key: String, _ fallback: Int) -> Int { stored.object(forKey: key) as? Int ?? fallback }

        scrollEnabled = bool("scroll.enabled", true)
        scrollCatalog = stored.data(forKey: "scroll.catalog")
            .flatMap { try? JSONDecoder().decode(ScrollCatalog.self, from: $0) } ?? ScrollCatalog()
        tools = Set(Tool.allCases.filter { bool("tool." + $0.rawValue, true) })
        clipboardLimit = max(1, int("clipboard.limit", 200))
        clipboardOnDisk = bool("clipboard.onDisk", true)
        pasteOnReturn = bool("clipboard.pasteOnReturn", false)
        ignoredApps = stored.stringArray(forKey: "clipboard.ignoredApps") ?? []
        snapByDragging = bool("windows.snap", true)
        awakeOnLaunch = bool("awake.onLaunch", false)
        allowDisplaySleep = bool("awake.allowDisplaySleep", false)
        batteryThreshold = int("awake.batteryThreshold", 0)
        activityOnDisk = bool("activity.onDisk", false)
        customShortcuts = stored.data(forKey: "shortcuts")
            .flatMap { try? JSONDecoder().decode([String: Shortcut?].self, from: $0) } ?? [:]
    }

    private func save(_ key: String, _ value: Any?) {
        defaults.set(value, forKey: key)
        onChange()
    }

    func setTool(_ tool: Tool, isOn: Bool) {
        if isOn { tools.insert(tool) } else { tools.remove(tool) }
        save("tool." + tool.rawValue, isOn)
    }

    var needsAccessibility: Bool { tools.contains(where: \.needsAccessibility) }

    func noteScrolling(of source: ScrollInput) {
        var catalog = scrollCatalog
        if catalog.note(source) { scrollCatalog = catalog }
        if lastScrolled != source.id { lastScrolled = source.id }
    }

    func shortcut(for command: Command) -> Shortcut? {
        if let custom = customShortcuts[command.id] { return custom }
        return command.defaultShortcut
    }

    func setShortcut(_ shortcut: Shortcut?, for command: Command) {
        var changed = customShortcuts
        if let shortcut {
            for other in Command.all where other != command && self.shortcut(for: other) == shortcut {
                changed.updateValue(nil, forKey: other.id)
            }
        }
        changed.updateValue(shortcut, forKey: command.id)
        customShortcuts = changed
    }

    func resetShortcuts() { customShortcuts = [:] }
}
