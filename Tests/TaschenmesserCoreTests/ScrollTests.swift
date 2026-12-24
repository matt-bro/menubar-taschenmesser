import XCTest
@testable import TaschenmesserCore

final class ScrollTests: XCTestCase {
    private func device(_ properties: [String: Any], isOnAnotherMac: Bool = false) -> ScrollDevice {
        ScrollDevice(isOnAnotherMac: isOnAnotherMac) { properties[$0] }
    }
    private func id(_ properties: [String: Any], isOnAnotherMac: Bool = false) -> String {
        device(properties, isOnAnotherMac: isOnAnotherMac).source(isNotched: false).id
    }

    func testNewNameKeepsTheID() {
        for stable: [String: Any] in [["SerialNumber": "F0T9123A"], ["PhysicalDeviceUniqueID": "6F1C-22"], ["VendorID": 1452, "ProductID": 613]] {
            XCTAssertEqual(id(stable.merging(["Product": "Mouse"]) { $1 }), id(stable.merging(["Product": "Anna's Mouse"]) { $1 }))
        }
        XCTAssertNotEqual(id(["Product": "A"]), id(["Product": "B"]), "nothing but the name to go by")
    }

    func testDevicesOfOneModelAreToldApart() {
        let model: [String: Any] = ["VendorID": 10, "ProductID": 1001]
        func with(_ more: [String: Any]) -> [String: Any] { model.merging(more) { $1 } }
        XCTAssertNotEqual(id(with(["SerialNumber": "AB12CD"])), id(with(["SerialNumber": "AB12CE"])))
        XCTAssertNotEqual(id(["VendorID": 1, "ProductID": 23]), id(["VendorID": 12, "ProductID": 3]))
        for filler in ["", " ", "1", "00000000", "123456789"] {
            XCTAssertNotEqual(id(with(["SerialNumber": filler, "PhysicalDeviceUniqueID": "x"])),
                              id(with(["SerialNumber": filler, "PhysicalDeviceUniqueID": "y"])), "'\(filler)' says nothing")
        }
    }

    func testTrackpadInsideAnotherMacIsNotOurs() {
        let builtIn: [String: Any] = ["VendorID": 1452, "ProductID": 1002, "Built-In": 1]
        XCTAssertNotEqual(id(builtIn), id(builtIn, isOnAnotherMac: true))
        let mouse: [String: Any] = ["VendorID": 1452, "ProductID": 613, "SerialNumber": "F0T9123A"]
        XCTAssertEqual(id(mouse), id(mouse, isOnAnotherMac: true), "the same mouse, now connected to the other Mac")
    }

    func testAwkwardCharactersDoNotMixUpSources() {
        XCTAssertNotEqual(ScrollInput(idParts: ["a/b", "c"], name: "", kind: .mouse).id, ScrollInput(idParts: ["a", "b/c"], name: "", kind: .mouse).id)
        XCTAssertNotEqual(id(["Product": "a/here"]), id(["Product": "a%2Fhere"]))
        XCTAssertNotEqual(id(["Product": "Maus 🐭"]), id(["Product": "Maus 🐹"]))
        XCTAssertNotEqual(ScrollInput.program(identity: "", name: "").id, ScrollInput.endedProgram.id)
    }

    func testWheelAndSurfaceOfOneDeviceAreSeparate() {
        let mouse = device(["Product": "Mouse", "SerialNumber": "F0T9123A"])
        XCTAssertNotEqual(mouse.source(isNotched: true).id, mouse.source(isNotched: false).id)
        XCTAssertEqual(mouse.source(isNotched: true).name, mouse.source(isNotched: false).name)
    }

    func testNames() {
        func name(_ properties: [String: Any], _ isOnAnotherMac: Bool = false) -> String {
            device(properties, isOnAnotherMac: isOnAnotherMac).source(isNotched: false).name
        }
        let trackpad = ["HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"]
        XCTAssertEqual(name(["Product": " Wheel Mouse\n"]), "Wheel Mouse")
        XCTAssertEqual(name(["Product": "Magic Mouse"], true), "Magic Mouse (another Mac)")
        XCTAssertEqual(name([:]), "Mouse")
        XCTAssertEqual(name(trackpad, true), "Trackpad (another Mac)")
        XCTAssertEqual(name(trackpad.merging(["Product": "Apple Internal Keyboard / Trackpad"]) { $1 }), "Apple Internal Keyboard / Trackpad")
        XCTAssertEqual(device(trackpad.merging(["Built-In": "1"]) { $1 }).source(isNotched: false).name, "Trackpad", "not a number")
        XCTAssertEqual(ScrollDevice(isOnAnotherMac: false) { ["Built-In": 1, "HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"][$0] }
            .source(isNotched: false).name, "Built-in Trackpad")
    }

    func testTrackpadDetection() {
        func kind(_ properties: [String: Any], isNotched: Bool = false) -> ScrollInput.Kind { device(properties).source(isNotched: isNotched).kind }
        let touchPadUsage = [["DeviceUsagePage": 1, "DeviceUsage": 2], ["DeviceUsagePage": 13, "DeviceUsage": 5]]
        XCTAssertEqual(kind(["HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"]), .trackpad)
        XCTAssertEqual(kind(["DeviceUsagePairs": touchPadUsage]), .trackpad)
        XCTAssertEqual(kind(["PrimaryUsagePage": 13, "PrimaryUsage": 5]), .trackpad)
        XCTAssertEqual(kind(["HIDScrollAccelerationType": "HIDMouseScrollAcceleration", "DeviceUsagePairs": touchPadUsage]), .mouse,
                       "a mouse with a touch surface")
        XCTAssertEqual(kind(["DeviceUsagePairs": [["DeviceUsagePage": 1, "DeviceUsage": 2]]]), .mouse)
        XCTAssertEqual(kind([:]), .mouse)
        XCTAssertEqual(kind(["HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"], isNotched: true), .mouse, "trackpads have no notches")
    }

    func testInitialSettings() {
        let mouse = device([:]), trackpad = device(["HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"])
        for isNatural in [true, false] {
            func turns(_ source: ScrollInput) -> ScrollFlips { ScrollRule.initial(for: source).flips(isNatural: isNatural) }
            let toNatural = ScrollFlips(vertical: !isNatural, sideways: !isNatural)
            let toTraditional = ScrollFlips(vertical: isNatural, sideways: isNatural)
            let nothing = ScrollFlips(vertical: false, sideways: false)
            XCTAssertEqual(turns(trackpad.source(isNotched: false)), toNatural)
            XCTAssertEqual(turns(mouse.source(isNotched: false)), toTraditional)
            XCTAssertEqual(turns(mouse.source(isNotched: true)), toTraditional)
            XCTAssertEqual(turns(.unidentified(isNotched: true)), toTraditional)
            XCTAssertEqual(turns(.unidentified(isNotched: false)), nothing)
            XCTAssertEqual(turns(.program(identity: "a", name: "A")), nothing)
        }
        XCTAssertEqual(ScrollRule.initial(for: mouse.source(isNotched: true)).linesPerNotch, 3)
        XCTAssertNil(ScrollRule.initial(for: mouse.source(isNotched: false)).linesPerNotch)
        XCTAssertNil(ScrollRule.initial(for: .program(identity: "a", name: "A")).linesPerNotch)
    }

    func testInitialSettingsCanBeChosen() {
        for source in [ScrollInput.program(identity: "a", name: "A"), .unidentified(isNotched: true), .unidentified(isNotched: false),
                       device([:]).source(isNotched: true), device(["PrimaryUsagePage": 13, "PrimaryUsage": 5]).source(isNotched: false)] {
            XCTAssertTrue(ScrollDirection.choices(for: source.kind).contains(ScrollRule.initial(for: source).direction))
        }
        XCTAssertEqual(ScrollDirection.choices(for: .program), [.unchanged, .reversed])
    }

    func testSidewaysOnItsOwn() {
        XCTAssertEqual(ScrollRule(direction: .reversed, sideways: .unchanged).flips(isNatural: true), ScrollFlips(vertical: true, sideways: false))
        XCTAssertEqual(ScrollRule(direction: .natural, sideways: .traditional).flips(isNatural: true), ScrollFlips(vertical: false, sideways: true))
        XCTAssertEqual(ScrollRule(direction: .reversed).flips(isNatural: false), ScrollFlips(vertical: true, sideways: true))
    }

    func testStep() {
        let rule = ScrollRule(direction: .unchanged, linesPerNotch: 3)
        XCTAssertEqual([1, -1, 2, 3, -3].map(rule.adjusted), [3, -3, 3, 3, -3])
        XCTAssertEqual([0, 4, -20, Int64.min].map(rule.adjusted), [nil, nil, nil, nil], "nothing to do, or already faster")
        XCTAssertNil(ScrollRule(direction: .unchanged).adjusted(lines: 1), "left to macOS")
        XCTAssertEqual(ScrollRule(direction: .unchanged, linesPerNotch: -2).adjusted(lines: 1), 1, "damaged settings")
    }

    func testCatalog() throws {
        var catalog = ScrollCatalog()
        let old = device(["SerialNumber": "F0T9123A", "Product": "Old"]).source(isNotched: true)
        let new = device(["SerialNumber": "F0T9123A", "Product": "New"]).source(isNotched: true)
        XCTAssertTrue(catalog.note(old))
        XCTAssertFalse(catalog.note(old))
        catalog.setRule(ScrollRule(direction: .natural, linesPerNotch: 5), for: old.id)
        XCTAssertTrue(catalog.note(new))
        XCTAssertEqual(catalog.entries.map(\.source.name), ["New"])
        XCTAssertEqual(catalog.rules, [new.id: ScrollRule(direction: .natural, linesPerNotch: 5)])
        XCTAssertEqual(try JSONDecoder().decode(ScrollCatalog.self, from: JSONEncoder().encode(catalog)), catalog)

        catalog.remove(new.id)
        XCTAssertTrue(catalog.entries.isEmpty)
        XCTAssertTrue(catalog.note(new))
        XCTAssertEqual(catalog.entries.first?.rule, .initial(for: new), "starts over")
    }

    func testStoredFormat() throws {
        let json = """
        {"entries": [{"source": {"id": "program/x", "name": "x", "kind": "program", "isNotched": false},
                      "rule": {"direction": "reversed", "sideways": "unchanged"}}]}
        """
        let catalog = try JSONDecoder().decode(ScrollCatalog.self, from: Data(json.utf8))
        XCTAssertEqual(catalog.rules["program/x"], ScrollRule(direction: .reversed, sideways: .unchanged))
        XCTAssertEqual(ScrollInput.program(identity: "x", name: "x"), catalog.entries.first?.source)
    }

    func testCoastingFollowsItsSwipe() {
        var swipes = SwipeMemory()
        let one = ScrollFlips(vertical: true, sideways: false), other = ScrollFlips(vertical: false, sideways: false)
        XCTAssertNil(swipes.flips(forCoastingFrom: .unknown))
        swipes.remember(one, for: .device(senderID: 1))
        swipes.remember(other, for: .device(senderID: 2))
        XCTAssertEqual(swipes.flips(forCoastingFrom: .device(senderID: 1)), one)
        XCTAssertEqual(swipes.flips(forCoastingFrom: .unknown), other, "the latest swipe")
        XCTAssertEqual(swipes.flips(forCoastingFrom: .program(processID: 1)), other)
    }

    func testReportsAreLimitedPerSource() {
        var reports = ReportLimiter()
        XCTAssertTrue(reports.shouldReport("a", at: 0))
        XCTAssertFalse(reports.shouldReport("a", at: 0.1))
        XCTAssertTrue(reports.shouldReport("b", at: 0.1), "a new source right away")
        XCTAssertFalse(reports.shouldReport("a", at: 0.4))
        XCTAssertTrue(reports.shouldReport("a", at: 0.6))
    }
}
