import XCTest
@testable import TaschenmesserCore

final class WindowGeometryTests: XCTestCase {
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let window = CGRect(x: 100, y: 100, width: 600, height: 400)

    func frame(_ action: WindowAction, step: Int = 0) -> CGRect {
        WindowGeometry.frame(for: action, window: window, screen: screen, step: step)!
    }

    func testHalvesTileTheScreen() {
        XCTAssertEqual(frame(.leftHalf), CGRect(x: 0, y: 25, width: 720, height: 875))
        XCTAssertEqual(frame(.rightHalf), CGRect(x: 720, y: 25, width: 720, height: 875))
        XCTAssertEqual(frame(.topHalf).maxY, frame(.bottomHalf).minY)
        XCTAssertEqual(frame(.bottomHalf).maxY, screen.maxY)
    }

    func testRepeatingAHalfCyclesAndStaysAtItsEdge() {
        XCTAssertEqual((0...3).map { frame(.leftHalf, step: $0).width }, [720, 960, 480, 720])
        for step in 0...3 {
            XCTAssertEqual(frame(.leftHalf, step: step).minX, screen.minX)
            XCTAssertEqual(frame(.rightHalf, step: step).maxX, screen.maxX)
            XCTAssertEqual(frame(.bottomHalf, step: step).maxY, screen.maxY)
        }
    }

    func testThirdsShareEdgesOnAnAwkwardWidth() {
        let odd = CGRect(x: -1367, y: 25, width: 1367, height: 743)
        let parts = [WindowAction.firstThird, .centerThird, .lastThird]
            .map { WindowGeometry.frame(for: $0, window: window, screen: odd)! }
        XCTAssertEqual(parts[0].minX, odd.minX)
        XCTAssertEqual(parts[0].maxX, parts[1].minX)
        XCTAssertEqual(parts[1].maxX, parts[2].minX)
        XCTAssertEqual(parts[2].maxX, odd.maxX)
    }

    func testThirdsStackOnAPortraitDisplay() {
        let portrait = CGRect(x: 0, y: 0, width: 900, height: 1500)
        XCTAssertEqual(WindowGeometry.frame(for: .lastThird, window: window, screen: portrait),
                       CGRect(x: 0, y: 1000, width: 900, height: 500))
    }

    func testEveryPlacementStaysOnTheScreen() {
        for action in WindowAction.allCases {
            guard let result = WindowGeometry.frame(for: action, window: window, screen: screen) else { continue }
            XCTAssertTrue(screen.contains(result), "\(action): \(result)")
        }
    }

    func testCenterKeepsSizeUnlessTooBig() {
        XCTAssertEqual(frame(.center).size, window.size)
        XCTAssertEqual(frame(.center).midX, screen.midX)
        let huge = CGRect(x: 0, y: 0, width: 3000, height: 3000)
        XCTAssertEqual(WindowGeometry.frame(for: .center, window: huge, screen: screen), screen)
    }

    func testLargerAndSmaller() {
        XCTAssertEqual(frame(.larger).size, CGSize(width: 630, height: 430))
        XCTAssertEqual(frame(.smaller).size, CGSize(width: 570, height: 370))
        let tiny = CGRect(x: 10, y: 30, width: 150, height: 100)
        XCTAssertEqual(WindowGeometry.frame(for: .smaller, window: tiny, screen: screen)?.size, tiny.size)
        XCTAssertEqual(WindowGeometry.frame(for: .larger, window: screen, screen: screen), screen)
    }

    func testStubbornWindowStaysAtItsEdge() {
        let right = frame(.rightHalf)
        XCTAssertEqual(WindowGeometry.aligned(actual: CGSize(width: 800, height: 870), target: right, screen: screen),
                       CGPoint(x: 640, y: 25))
        let bottomRight = frame(.bottomRight)
        let origin = WindowGeometry.aligned(actual: CGSize(width: 700, height: 420), target: bottomRight, screen: screen)
        XCTAssertEqual(origin, CGPoint(x: 740, y: 480))
        let tooWide = WindowGeometry.aligned(actual: CGSize(width: 2000, height: 300), target: right, screen: screen)
        XCTAssertEqual(tooWide.x, screen.minX)
    }

    func testMovingATiledWindowKeepsItsShare() {
        let other = CGRect(x: 1440, y: 0, width: 2560, height: 1415)
        XCTAssertEqual(WindowGeometry.moved(frame(.rightHalf), from: screen, to: other, tiled: true),
                       CGRect(x: 2720, y: 0, width: 1280, height: 1415))
        XCTAssertEqual(WindowGeometry.moved(screen, from: screen, to: other, tiled: true), other)
    }

    func testMovingAFreeWindowKeepsItsSize() {
        let other = CGRect(x: -1000, y: 0, width: 1000, height: 700)
        let result = WindowGeometry.moved(window, from: screen, to: other, tiled: false)
        XCTAssertEqual(result.size, window.size)
        XCTAssertTrue(other.contains(result))
        XCTAssertEqual(WindowGeometry.moved(screen, from: screen, to: other, tiled: false), other)
    }

    func testFlippingTwiceGivesTheOriginal() {
        let cocoa = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let flipped = WindowGeometry.flipped(cocoa, primaryHeight: 900)
        XCTAssertEqual(flipped, CGRect(x: 0, y: 25, width: 1440, height: 805))
        XCTAssertEqual(WindowGeometry.flipped(flipped, primaryHeight: 900), cocoa)
    }

    func testScreenWithMostOverlapWins() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        XCTAssertEqual(WindowGeometry.screenIndex(for: CGRect(x: 700, y: 0, width: 400, height: 300), in: screens), 0)
        XCTAssertEqual(WindowGeometry.screenIndex(for: CGRect(x: 900, y: 0, width: 400, height: 300), in: screens), 1)
        XCTAssertEqual(WindowGeometry.screenIndex(for: CGRect(x: 2500, y: 0, width: 400, height: 300), in: screens), 1)
        XCTAssertNil(WindowGeometry.screenIndex(for: window, in: []))
    }

    func testSnapZones() {
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        func at(_ x: CGFloat, _ y: CGFloat) -> WindowAction? {
            SnapZones.action(at: CGPoint(x: x, y: y), screen: display)
        }
        XCTAssertNil(at(700, 400))
        XCTAssertNil(at(50, 50), "close to a corner but not touching an edge")
        XCTAssertNil(at(-20, 400), "on another display")
        XCTAssertEqual(at(0, 400), .leftHalf)
        XCTAssertEqual(at(1440, 400), .rightHalf)
        XCTAssertEqual(at(700, 0), .maximize)
        XCTAssertEqual(at(0, 0), .topLeft)
        XCTAssertEqual(at(1440, 30), .topRight)
        XCTAssertEqual(at(30, 900), .bottomLeft)
        XCTAssertEqual(at(1440, 900), .bottomRight)
        XCTAssertEqual(at(300, 900), .firstThird)
        XCTAssertEqual(at(700, 900), .centerThird)
        XCTAssertEqual(at(1200, 900), .lastThird)
    }
}
