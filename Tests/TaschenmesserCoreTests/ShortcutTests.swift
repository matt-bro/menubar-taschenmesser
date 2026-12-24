import XCTest
@testable import TaschenmesserCore

final class ShortcutTests: XCTestCase {
    func testDefaultsAreUniqueAndUsable() {
        let shortcuts = Command.all.compactMap(\.defaultShortcut)
        XCTAssertEqual(Set(shortcuts).count, shortcuts.count)
        XCTAssertTrue(shortcuts.allSatisfy(\.isUsable))
        XCTAssertEqual(Set(Command.all.map(\.id)).count, Command.all.count)
    }

    func testEveryWindowActionIsInAGroupOnce() {
        let grouped = WindowAction.groups.flatMap { $0 }
        XCTAssertEqual(grouped.count, WindowAction.allCases.count)
        XCTAssertEqual(Set(grouped), Set(WindowAction.allCases))
    }

    func testPlainTypingIsNotAShortcut() {
        XCTAssertFalse(Shortcut(8, []).isUsable)
        XCTAssertFalse(Shortcut(8, .shift).isUsable)
        XCTAssertTrue(Shortcut(122, []).isUsable, "F1")
        XCTAssertEqual(Shortcut(8, [.command, .shift, .control, .option]).modifierSymbols, "⌃⌥⇧⌘")
    }
}
