import AppKit
import SwiftUI
import TaschenmesserCore

extension ActivityLog {
    static let shared = ActivityLog()
    static let storedFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Taschenmesser/activity.jsonl")

    static func appName(_ pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? "an unknown app"
    }
}

struct ActivityView: View {
    @Bindable var settings: AppSettings
    private let log = ActivityLog.shared
    @State private var filter: Tool?

    private var entries: [ActivityEntry] {
        log.entries.reversed().filter { filter == nil || $0.tool == filter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Show", selection: $filter) {
                    Text("Everything").tag(Tool?.none)
                    ForEach(Tool.allCases, id: \.self) { Text($0.title).tag(Tool?.some($0)) }
                }
                .fixedSize()
                Spacer()
                Button("Clear") {
                    log.clear()
                    log.note("Cleared this list")
                }
            }
            List(entries) { ActivityRow(entry: $0) }
                .overlay { if entries.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) } }
                .clipShape(.rect(cornerRadius: 10))
            Toggle("Keep the last \(ActivityLog.keptDays) days on this Mac", isOn: $settings.activityOnDisk)
            Text("Shows what Taschenmesser did, never what you copied or typed. Scrolling is summed up every few minutes and when you open this page. Looking up window positions while you drag is not listed. Without the switch above, the list is gone when you quit. Turning it off erases the stored copy.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .onAppear { settings.onShowActivity() }
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: entry.tool?.symbol ?? "gearshape").foregroundStyle(.secondary).frame(width: 20)
            Text(entry.text).textSelection(.enabled)
            Spacer(minLength: 8)
            Text(time).font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var time: String {
        let isToday = Calendar.current.isDateInToday(entry.date)
        return entry.date.formatted(date: isToday ? .omitted : .abbreviated, time: .standard)
    }
}

extension Tool {
    var symbol: String {
        switch self {
        case .scrolling: return "computermouse"
        case .clipboard: return "clipboard"
        case .windows: return "macwindow"
        case .awake: return "cup.and.saucer"
        }
    }
}
