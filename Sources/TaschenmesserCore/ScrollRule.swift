import Foundation

public enum ScrollDirection: String, Codable, Sendable {
    case natural
    case traditional
    case unchanged
    case reversed

    public static func choices(for kind: ScrollInput.Kind) -> [ScrollDirection] {
        kind == .program ? [.unchanged, .reversed] : [.natural, .traditional, .unchanged]
    }

    public func title(for kind: ScrollInput.Kind) -> String {
        switch self {
        case .natural: return "Natural"
        case .traditional: return "Traditional"
        case .unchanged: return kind == .program ? "Unchanged" : "As in System Settings"
        case .reversed: return "Reversed"
        }
    }

    func flips(isNatural: Bool) -> Bool {
        switch self {
        case .natural: return !isNatural
        case .traditional: return isNatural
        case .unchanged: return false
        case .reversed: return true
        }
    }
}

public struct ScrollFlips: Equatable, Sendable {
    public let vertical, sideways: Bool
    public init(vertical: Bool, sideways: Bool) {
        self.vertical = vertical
        self.sideways = sideways
    }
}

public struct ScrollRule: Codable, Equatable, Sendable {
    public var direction: ScrollDirection
    public var sideways: ScrollDirection?
    public var linesPerNotch: Int?

    public static let lineChoices = 1...10

    public init(direction: ScrollDirection, sideways: ScrollDirection? = nil, linesPerNotch: Int? = nil) {
        self.direction = direction
        self.sideways = sideways
        self.linesPerNotch = linesPerNotch
    }

    public static func initial(for source: ScrollInput) -> ScrollRule {
        if source.isNotched { return ScrollRule(direction: .traditional, linesPerNotch: 3) }
        switch source.kind {
        case .trackpad: return ScrollRule(direction: .natural)
        case .mouse: return ScrollRule(direction: .traditional)
        case .program, .unidentified: return ScrollRule(direction: .unchanged)
        }
    }

    public func flips(isNatural: Bool) -> ScrollFlips {
        ScrollFlips(vertical: direction.flips(isNatural: isNatural), sideways: (sideways ?? direction).flips(isNatural: isNatural))
    }

    public func adjusted(lines: Int64) -> Int64? {
        guard let linesPerNotch, lines != 0, lines.magnitude <= UInt64(max(1, linesPerNotch)) else { return nil }
        return Int64(max(1, linesPerNotch)) * lines.signum()
    }
}

public struct ScrollCatalog: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public fileprivate(set) var source: ScrollInput
        public var rule: ScrollRule
        public var id: String { source.id }
    }
    public private(set) var entries: [Entry] = []

    public init() {}

    public mutating func note(_ source: ScrollInput) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == source.id }) else {
            entries.append(Entry(source: source, rule: .initial(for: source)))
            return true
        }
        guard entries[index].source != source else { return false }
        entries[index].source = source
        return true
    }

    public mutating func setRule(_ rule: ScrollRule, for id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].rule = rule
    }

    public mutating func remove(_ id: String) { entries.removeAll { $0.id == id } }

    public var rules: [String: ScrollRule] {
        Dictionary(entries.map { ($0.id, $0.rule) }, uniquingKeysWith: { first, _ in first })
    }
}
