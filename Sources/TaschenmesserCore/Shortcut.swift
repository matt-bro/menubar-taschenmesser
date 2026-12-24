import Foundation

public struct Shortcut: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1 << 8)
        public static let shift = Modifiers(rawValue: 1 << 9)
        public static let option = Modifiers(rawValue: 1 << 11)
        public static let control = Modifiers(rawValue: 1 << 12)
    }

    public let keyCode: UInt32
    public let modifiers: Modifiers

    public init(_ keyCode: UInt32, _ modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    static let functionKeys: Set<UInt32> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
                                            105, 107, 113, 106, 64, 79, 80, 90]

    public var isUsable: Bool {
        Self.functionKeys.contains(keyCode) || !modifiers.isDisjoint(with: [.command, .control, .option])
    }

    public var modifierSymbols: String {
        [(Modifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .filter { modifiers.contains($0.0) }.map(\.1).joined()
    }
}

public enum Tool: String, CaseIterable, Codable, Sendable {
    case scrolling, clipboard, windows, awake

    public var title: String {
        switch self {
        case .scrolling: return "Scrolling"
        case .clipboard: return "Clipboard"
        case .windows: return "Windows"
        case .awake: return "Keep Awake"
        }
    }

    public var needsAccessibility: Bool { self == .scrolling || self == .windows }
}

public enum Command: Hashable, Sendable {
    case window(WindowAction)
    case showClipboard
    case toggleAwake

    public static let all: [Command] = [.showClipboard, .toggleAwake] + WindowAction.allCases.map(Command.window)

    public var tool: Tool {
        switch self {
        case .window: return .windows
        case .showClipboard: return .clipboard
        case .toggleAwake: return .awake
        }
    }

    public var id: String {
        switch self {
        case .window(let action): return "window." + action.rawValue
        case .showClipboard: return "clipboard.show"
        case .toggleAwake: return "awake.toggle"
        }
    }

    public var defaultShortcut: Shortcut? {
        let base: Shortcut.Modifiers = [.control, .option]
        switch self {
        case .showClipboard: return Shortcut(8, [.shift, .command])
        case .toggleAwake: return nil
        case .window(let action):
            switch action {
            case .leftHalf: return Shortcut(123, base)
            case .rightHalf: return Shortcut(124, base)
            case .bottomHalf: return Shortcut(125, base)
            case .topHalf: return Shortcut(126, base)
            case .topLeft: return Shortcut(32, base)
            case .topRight: return Shortcut(34, base)
            case .bottomLeft: return Shortcut(38, base)
            case .bottomRight: return Shortcut(40, base)
            case .firstThird: return Shortcut(2, base)
            case .centerThird: return Shortcut(3, base)
            case .lastThird: return Shortcut(5, base)
            case .firstTwoThirds: return Shortcut(14, base)
            case .centerTwoThirds: return Shortcut(15, base)
            case .lastTwoThirds: return Shortcut(17, base)
            case .maximize: return Shortcut(36, base)
            case .maximizeHeight: return Shortcut(126, [.control, .option, .shift])
            case .center: return Shortcut(8, base)
            case .larger: return Shortcut(24, base)
            case .smaller: return Shortcut(27, base)
            case .restore: return Shortcut(51, base)
            case .nextDisplay: return Shortcut(124, [.control, .option, .command])
            case .previousDisplay: return Shortcut(123, [.control, .option, .command])
            }
        }
    }
}
