import Foundation
import Observation

public struct ActivityEntry: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let tool: Tool?
    public let text: String

    public init(_ text: String, tool: Tool?, date: Date) {
        id = UUID()
        self.date = date
        self.tool = tool
        self.text = text
    }
}

@Observable
public final class ActivityLog {
    public static let keptDays = 7
    public static let maxEntries = 5000

    public private(set) var entries: [ActivityEntry] = []
    @ObservationIgnored private var file: URL?

    public init() {}

    public func note(_ text: String, tool: Tool? = nil, date: Date = Date()) {
        let entry = ActivityEntry(text, tool: tool, date: date)
        entries.append(entry)
        if dropOld(now: date) { rewrite() } else { append(entry) }
    }

    public func clear() {
        entries = []
        rewrite()
    }

    public func setFile(_ newFile: URL?, now: Date = Date()) {
        guard newFile != file else { return }
        if newFile == nil, let file { Self.erase(file) }
        file = newFile
        guard let newFile else { return }
        let decoder = JSONDecoder()
        let known = Set(entries.map(\.id))
        let stored = ((try? Data(contentsOf: newFile)) ?? Data()).split(separator: UInt8(ascii: "\n"))
            .compactMap { try? decoder.decode(ActivityEntry.self, from: Data($0)) }
            .filter { !known.contains($0.id) }
        entries = (stored + entries).sorted { $0.date < $1.date }
        _ = dropOld(now: now)
        rewrite()
    }

    public static func erase(_ file: URL) { try? FileManager.default.removeItem(at: file) }

    private func dropOld(now: Date) -> Bool {
        let oldest = now.addingTimeInterval(-Double(Self.keptDays) * 86400)
        let count = entries.count
        if let first = entries.first, first.date < oldest { entries.removeAll { $0.date < oldest } }
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries * 9 / 10) }
        return entries.count != count
    }

    private static func line(_ entry: ActivityEntry) -> Data {
        ((try? JSONEncoder().encode(entry)) ?? Data()) + Data("\n".utf8)
    }

    private func append(_ entry: ActivityEntry) {
        guard let file else { return }
        guard let handle = try? FileHandle(forWritingTo: file) else { return rewrite() }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Self.line(entry))
    }

    private func rewrite() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? entries.reduce(into: Data()) { $0 += Self.line($1) }.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

public struct ScrollTally: Sendable {
    private var counts: [String: Int] = [:]

    public init() {}

    public mutating func add(_ name: String) { counts[name, default: 0] += 1 }

    public mutating func takeSummaries() -> [String] {
        defer { counts = [:] }
        return counts.sorted { $0.key < $1.key }.map { name, count in
            "Adjusted \(count) scroll \(count == 1 ? "event" : "events") from \(name)"
        }
    }
}
