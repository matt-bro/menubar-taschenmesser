import AppKit
import TaschenmesserCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let hotKeys: HotKeyCenter
    static let size = CGSize(width: 520, height: 560)

    var body: some View {
        TabView(selection: $settings.page) {
            Tab("General", systemImage: "gearshape", value: SettingsPage.general) { GeneralSettings(settings: settings) }
            if settings.tools.contains(.scrolling) {
                Tab(Tool.scrolling.title, systemImage: Tool.scrolling.symbol, value: SettingsPage.tool(.scrolling)) { ScrollSettings(settings: settings) }
            }
            if settings.tools.contains(.clipboard) {
                Tab(Tool.clipboard.title, systemImage: Tool.clipboard.symbol, value: SettingsPage.tool(.clipboard)) {
                    ClipboardSettings(settings: settings, hotKeys: hotKeys)
                }
            }
            if settings.tools.contains(.windows) {
                Tab(Tool.windows.title, systemImage: Tool.windows.symbol, value: SettingsPage.tool(.windows)) { windows }
            }
            if settings.tools.contains(.awake) {
                Tab(Tool.awake.title, systemImage: Tool.awake.symbol, value: SettingsPage.tool(.awake)) { awake }
            }
            Tab("Activity", systemImage: "list.bullet.rectangle", value: SettingsPage.activity) { ActivityView(settings: settings) }
        }
        .id(settings.tools)
        .formStyle(.grouped)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var windows: some View {
        Form {
            Section {
                Toggle("Snap windows dragged to a screen edge", isOn: $settings.snapByDragging)
            } footer: {
                Footnote("If two previews appear while dragging, turn off tiling in System Settings › Desktop & Dock.")
            }
            ForEach(WindowAction.groups, id: \.self) { group in
                Section {
                    ForEach(group, id: \.self) { action in
                        ShortcutRow(title: action.title, command: .window(action), settings: settings, hotKeys: hotKeys)
                    }
                }
            }
            Section { Button("Reset All Shortcuts") { settings.resetShortcuts() } }
        }
    }

    private var awake: some View {
        Form {
            Section {
                ShortcutRow(title: "Turn on or off", command: .toggleAwake, settings: settings, hotKeys: hotKeys)
                Toggle("Turn on when Taschenmesser starts", isOn: $settings.awakeOnLaunch)
                Toggle("Let the display sleep", isOn: $settings.allowDisplaySleep)
                Picker("Turn off when the battery is below", selection: $settings.batteryThreshold) {
                    Text("Never").tag(0)
                    ForEach([10, 20, 30, 40, 50], id: \.self) { Text("\($0)%").tag($0) }
                }
            } footer: {
                Footnote("Right-click the menu bar icon to turn it on or off quickly. The blade is out while it is on. Closing the lid still puts a MacBook to sleep.")
            }
        }
    }
}

private struct ScrollSettings: View {
    @Bindable var settings: AppSettings
    @State private var expanded: Set<String> = []

    var body: some View {
        Form {
            Section {
                Toggle("Adjust scrolling", isOn: $settings.scrollEnabled)
            } footer: {
                Footnote("Off leaves all scrolling the way macOS does it. The same switch is in the menu bar menu.")
            }
            Section {
                if settings.scrollCatalog.entries.isEmpty {
                    Text(emptyNote).foregroundStyle(.secondary)
                }
                ForEach(settings.scrollCatalog.entries) { entry in
                    DisclosureGroup(isExpanded: isExpanded(entry.id)) {
                        ScrollRuleEditor(source: entry.source, rule: rule(of: entry))
                        LabeledContent("") {
                            Button("Remove from List") {
                                expanded.remove(entry.id)
                                settings.scrollCatalog.remove(entry.id)
                            }
                        }
                    } label: {
                        ScrollInputLabel(entry: entry, isLatest: entry.id == settings.lastScrolled)
                    }
                }
            } header: {
                Text("Devices and programs")
            } footer: {
                if !settings.scrollCatalog.entries.isEmpty {
                    Footnote("Natural: the content follows your fingers. Traditional: the other way round.\n\nScroll with a device to see which one it is. One that you remove comes back with its initial settings when it scrolls again.")
                }
            }
        }
    }

    private var emptyNote: String {
        if !settings.isTrusted { return "Allow \(Permissions.controlName) under General first. Then every device and program that scrolls appears here." }
        if !settings.scrollEnabled { return "Turn on the switch above. Then every device and program that scrolls appears here." }
        return "Nothing has scrolled yet. Scroll with each mouse and trackpad to add it to this list."
    }

    private func isExpanded(_ id: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
    }

    private func rule(of entry: ScrollCatalog.Entry) -> Binding<ScrollRule> {
        Binding(get: { entry.rule }, set: { settings.scrollCatalog.setRule($0, for: entry.id) })
    }
}

private struct ScrollInputLabel: View {
    let entry: ScrollCatalog.Entry
    let isLatest: Bool

    var body: some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading) {
                Text(entry.source.name).lineLimit(1).truncationMode(.middle).help(entry.source.name)
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if isLatest {
                Text("Scrolled last").font(.callout).foregroundStyle(.tint)
            }
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch entry.source.kind {
        case .trackpad: return "hand.draw"
        case .mouse: return "computermouse"
        case .program: return "macwindow.on.rectangle"
        case .unidentified: return "questionmark.circle"
        }
    }

    private var summary: String {
        let type: String
        switch entry.source.kind {
        case .trackpad: type = "Trackpad"
        case .program: type = "Program"
        case .mouse, .unidentified: type = entry.source.isNotched ? "Notched wheel" : "Smooth scrolling"
        }
        return type + " · " + entry.rule.direction.title(for: entry.source.kind)
    }
}

private struct ScrollRuleEditor: View {
    let source: ScrollInput
    @Binding var rule: ScrollRule

    var body: some View {
        Picker("Direction", selection: $rule.direction) { directions }
        Picker("Sideways", selection: $rule.sideways) {
            Text("Same as direction").tag(ScrollDirection?.none)
            Divider()
            directions
        }
        if source.isNotched {
            Picker("Each notch scrolls", selection: $rule.linesPerNotch) {
                Text("As macOS decides").tag(Int?.none)
                Divider()
                ForEach(ScrollRule.lineChoices, id: \.self) { Text($0 == 1 ? "1 line" : "\($0) lines").tag(Int?.some($0)) }
            }
        }
    }

    private var directions: some View {
        ForEach(ScrollDirection.choices(for: source.kind), id: \.self) { Text($0.title(for: source.kind)).tag($0) }
    }
}

private struct Footnote: View {
    private let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GeneralSettings: View {
    let settings: AppSettings
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            Section {
                ForEach(Tool.allCases, id: \.self) { tool in
                    Toggle(isOn: Binding(get: { settings.tools.contains(tool) }, set: { settings.setTool(tool, isOn: $0) })) {
                        Text(tool.title)
                        Text(Self.summary(of: tool))
                    }
                }
            } header: {
                Text("Tools")
            } footer: {
                Footnote("A tool that is off is not loaded. Its settings, and any stored clipboard history, are kept.")
            }
            Section {
                LabeledContent(Permissions.controlName) {
                    if settings.isTrusted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if settings.needsAccessibility {
                        Button("Allow…") { Permissions.askForControl() }
                    } else {
                        Text("Not needed")
                    }
                }
            } header: {
                Text("Permission")
            } footer: {
                Footnote(permissionNote)
            }
        }
    }

    private static func summary(of tool: Tool) -> String {
        switch tool {
        case .scrolling: return "Direction and wheel step for each device. Needs the permission below."
        case .clipboard: return "Searchable history. Needs the permission below only to paste for you."
        case .windows: return "Shortcuts and snapping. Needs the permission below."
        case .awake: return "Stops your Mac from sleeping. Needs no permission."
        }
    }

    private var permissionNote: String {
        if settings.needsAccessibility {
            if settings.isTrusted { return "Lets Taschenmesser change scrolling, move windows and paste." }
            let place = "System Settings › Privacy & Security › \(Permissions.controlName)"
            if settings.isPartlyTrusted {
                return "Allowed for some apps only. Scrolling and Windows need all of them: remove Taschenmesser under \(place), then add it again and choose Override System Protections."
            }
            return "Scrolling and Windows do nothing until this is allowed. Under \(place), click +, choose Taschenmesser, then Override System Protections. This lets it control your whole Mac."
        }
        if settings.isTrusted {
            return "No tool that is on depends on this. You can take it away under System Settings › Privacy & Security › \(Permissions.controlName). Clipboard then only copies, and you paste yourself."
        }
        return "No tool that is on depends on this."
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct ClipboardSettings: View {
    @Bindable var settings: AppSettings
    let hotKeys: HotKeyCenter

    var body: some View {
        Form {
            Section {
                ShortcutRow(title: "Show history", command: .showClipboard, settings: settings, hotKeys: hotKeys)
                Toggle("Return pastes right away", isOn: $settings.pasteOnReturn)
                Picker("Entries to keep", selection: $settings.clipboardLimit) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0)").tag($0) }
                }
            }
            Section {
                Toggle("Remember after quitting", isOn: $settings.clipboardOnDisk)
            } footer: {
                Footnote("Stored unencrypted in your Library folder, readable only by your user account. Turning this off erases the stored copy.")
            }
            Section {
                ForEach(settings.ignoredApps, id: \.self) { id in
                    HStack {
                        Text(Self.name(of: id))
                        Spacer()
                        Button("Remove") { settings.ignoredApps.removeAll { $0 == id } }
                    }
                }
                Button("Add App…", action: addApp)
            } header: {
                Text("Never record from")
            } footer: {
                Footnote("Passwords copied from password managers that mark them as confidential are always skipped.")
            }
        }
    }

    private static func name(of id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
              !settings.ignoredApps.contains(id) else { return }
        settings.ignoredApps.append(id)
    }
}

private struct ShortcutRow: View {
    let title: String
    let command: Command
    let settings: AppSettings
    let hotKeys: HotKeyCenter
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(title) {
            HStack {
                if monitor == nil, hotKeys.failed.contains(command) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                        .help("Another app already uses this shortcut")
                }
                Button(action: { monitor == nil ? record() : finish() }) {
                    Text(label).frame(minWidth: 90)
                }
            }
        }
        .onDisappear(perform: finish)
    }

    private var label: String {
        if monitor != nil { return "Press keys…" }
        return settings.shortcut(for: command).map(KeyboardLayout.label) ?? "None"
    }

    private func record() {
        guard !hotKeys.isSuspended else { return }
        hotKeys.isSuspended = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            if event.type == .leftMouseDown {
                Task { finish() }
                return event
            }
            let shortcut = Shortcut(event: event)
            if shortcut.modifiers.isEmpty, shortcut.keyCode == 53 {
                finish()
            } else if shortcut.modifiers.isEmpty, shortcut.keyCode == 51 {
                finish()
                settings.setShortcut(nil, for: command)
            } else if shortcut.isUsable {
                finish()
                settings.setShortcut(shortcut, for: command)
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func finish() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        hotKeys.isSuspended = false
    }
}
