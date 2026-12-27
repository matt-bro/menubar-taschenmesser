import XCTest
@testable import TaschenmesserCore

final class ActivityLogTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var folder: URL!
    var file: URL { folder.appendingPathComponent("activity.jsonl") }

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("activity-test-" + UUID().uuidString)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func log(_ texts: String...) -> ActivityLog {
        let log = ActivityLog()
        for (index, text) in texts.enumerated() { log.note(text, tool: .windows, date: start + Double(index)) }
        return log
    }
    func texts(_ log: ActivityLog) -> [String] { log.entries.map(\.text) }
    func reloaded(now: Date? = nil) -> ActivityLog {
        let log = ActivityLog()
        log.setFile(file, now: now ?? start)
        return log
    }

    func testStaysInMemoryUntilAFileIsSet() {
        let log = log("a", "b")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        log.setFile(file, now: start)
        log.note("c", date: start + 5)
        XCTAssertEqual(texts(reloaded()), ["a", "b", "c"])
        XCTAssertEqual(reloaded().entries, log.entries)
    }

    func testTurningTheFileOffErasesIt() {
        let log = log("a")
        log.setFile(file, now: start)
        log.setFile(nil)
        log.note("b", date: start + 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(texts(log), ["a", "b"])
    }

    func testOnlyTheUserCanReadTheFile() throws {
        let log = log("a")
        log.setFile(file, now: start)
        log.note("b", date: start + 1)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
    }

    func testOldEntriesAreDropped() {
        let log = log("old", "new")
        log.setFile(file, now: start)
        let week = Double(ActivityLog.keptDays) * 86400
        log.note("later", date: start + week + 0.5)
        XCTAssertEqual(texts(log), ["new", "later"])
        XCTAssertEqual(texts(reloaded(now: start + week + 0.5)), ["new", "later"])
        XCTAssertEqual(texts(reloaded(now: start + week + 2)), ["later"])
    }

    func testNumberOfEntriesIsLimited() {
        let log = ActivityLog()
        for index in 0...ActivityLog.maxEntries { log.note("\(index)", date: start) }
        XCTAssertLessThanOrEqual(log.entries.count, ActivityLog.maxEntries)
        XCTAssertEqual(log.entries.last?.text, "\(ActivityLog.maxEntries)")
    }

    func testClearingAlsoEmptiesTheFile() {
        let log = log("a")
        log.setFile(file, now: start)
        log.clear()
        XCTAssertTrue(log.entries.isEmpty)
        XCTAssertTrue(reloaded().entries.isEmpty)
    }

    func testDamagedLinesAreSkipped() throws {
        log("a").setFile(file, now: start)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"id\": broken".utf8))
        try handle.close()
        let log = reloaded()
        log.note("b", date: start + 1)
        XCTAssertEqual(texts(reloaded()), ["a", "b"])
    }

    func testScrollingIsSummedUpPerDevice() {
        var tally = ScrollTally()
        ["Mouse", "Trackpad", "Mouse"].forEach { tally.add($0) }
        XCTAssertEqual(tally.takeSummaries(), ["Adjusted 2 scroll events from Mouse", "Adjusted 1 scroll event from Trackpad"])
        XCTAssertEqual(tally.takeSummaries(), [])
    }
}
