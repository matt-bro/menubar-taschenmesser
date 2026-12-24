import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum WindowGeometry {
    public static let halfCycle: [CGFloat] = [1.0 / 2, 2.0 / 3, 1.0 / 3]
    private static let tolerance: CGFloat = 2
    static let resizeStep: CGFloat = 30
    static let minimumSize = CGSize(width: 200, height: 150)

    public static func frame(for action: WindowAction, window: CGRect, screen: CGRect, step: Int = 0) -> CGRect? {
        let half = halfCycle[step % halfCycle.count]
        let portrait = screen.height > screen.width

        func slice(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> CGRect {
            let left = (screen.minX + screen.width * x0).rounded()
            let right = (screen.minX + screen.width * x1).rounded()
            let top = (screen.minY + screen.height * y0).rounded()
            let bottom = (screen.minY + screen.height * y1).rounded()
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
        func along(_ from: CGFloat, _ to: CGFloat) -> CGRect {
            portrait ? slice(0, 1, from, to) : slice(from, to, 0, 1)
        }

        switch action {
        case .leftHalf: return slice(0, half, 0, 1)
        case .rightHalf: return slice(1 - half, 1, 0, 1)
        case .topHalf: return slice(0, 1, 0, half)
        case .bottomHalf: return slice(0, 1, 1 - half, 1)
        case .topLeft: return slice(0, 0.5, 0, 0.5)
        case .topRight: return slice(0.5, 1, 0, 0.5)
        case .bottomLeft: return slice(0, 0.5, 0.5, 1)
        case .bottomRight: return slice(0.5, 1, 0.5, 1)
        case .firstThird: return along(0, 1.0 / 3)
        case .centerThird: return along(1.0 / 3, 2.0 / 3)
        case .lastThird: return along(2.0 / 3, 1)
        case .firstTwoThirds: return along(0, 2.0 / 3)
        case .centerTwoThirds: return along(1.0 / 6, 5.0 / 6)
        case .lastTwoThirds: return along(1.0 / 3, 1)
        case .maximize: return screen
        case .maximizeHeight:
            return CGRect(x: window.minX, y: screen.minY, width: window.width, height: screen.height)
        case .center: return centered(window.size, in: screen)
        case .larger: return resized(window, by: resizeStep, in: screen)
        case .smaller: return resized(window, by: -resizeStep, in: screen)
        case .restore, .nextDisplay, .previousDisplay: return nil
        }
    }

    static func centered(_ size: CGSize, in screen: CGRect) -> CGRect {
        let width = min(size.width, screen.width), height = min(size.height, screen.height)
        return CGRect(x: (screen.midX - width / 2).rounded(), y: (screen.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    static func resized(_ window: CGRect, by delta: CGFloat, in screen: CGRect) -> CGRect {
        let width = max(window.width + delta, min(window.width, minimumSize.width))
        let height = max(window.height + delta, min(window.height, minimumSize.height))
        let size = CGSize(width: min(width, screen.width), height: min(height, screen.height))
        let grown = CGRect(x: window.midX - size.width / 2, y: window.midY - size.height / 2,
                           width: size.width, height: size.height)
        return clamped(grown, to: screen)
    }

    public static func clamped(_ rect: CGRect, to screen: CGRect) -> CGRect {
        var result = rect
        result.origin.x = max(screen.minX, min(rect.minX, screen.maxX - rect.width)).rounded()
        result.origin.y = max(screen.minY, min(rect.minY, screen.maxY - rect.height)).rounded()
        return result
    }

    public static func aligned(actual: CGSize, target: CGRect, screen: CGRect) -> CGPoint {
        var origin = target.origin
        if near(target.maxX, screen.maxX), !near(target.minX, screen.minX) { origin.x = target.maxX - actual.width }
        if near(target.maxY, screen.maxY), !near(target.minY, screen.minY) { origin.y = target.maxY - actual.height }
        return clamped(CGRect(origin: origin, size: actual), to: screen).origin
    }

    public static func moved(_ window: CGRect, from: CGRect, to: CGRect, tiled: Bool) -> CGRect {
        if tiled {
            let sx = to.width / from.width, sy = to.height / from.height
            let left = (to.minX + (window.minX - from.minX) * sx).rounded()
            let top = (to.minY + (window.minY - from.minY) * sy).rounded()
            let right = (to.minX + (window.maxX - from.minX) * sx).rounded()
            let bottom = (to.minY + (window.maxY - from.minY) * sy).rounded()
            return clamped(CGRect(x: left, y: top, width: right - left, height: bottom - top), to: to)
        }
        let size = CGSize(width: min(window.width, to.width), height: min(window.height, to.height))
        func position(_ value: CGFloat, _ free: CGFloat) -> CGFloat {
            free <= 0 ? 0 : max(0, min(1, value / free))
        }
        let x = position(window.minX - from.minX, from.width - window.width)
        let y = position(window.minY - from.minY, from.height - window.height)
        let origin = CGPoint(x: to.minX + (to.width - size.width) * x, y: to.minY + (to.height - size.height) * y)
        return clamped(CGRect(origin: origin, size: size), to: to)
    }

    public static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func screenIndex(for window: CGRect, in screens: [CGRect]) -> Int? {
        func area(_ screen: CGRect) -> CGFloat {
            let overlap = screen.intersection(window)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        func distance(_ screen: CGRect) -> CGFloat {
            hypot(screen.midX - window.midX, screen.midY - window.midY)
        }
        return screens.indices.max {
            let (a, b) = (area(screens[$0]), area(screens[$1]))
            return a == b ? distance(screens[$0]) > distance(screens[$1]) : a < b
        }
    }

    public static func isSame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance && isSame(a.size, b.size)
    }

    public static func isSame(_ a: CGSize, _ b: CGSize) -> Bool {
        abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    private static func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1.5 }
}

public enum SnapZones {
    static let edge: CGFloat = 5
    static let corner: CGFloat = 60

    public static func action(at point: CGPoint, screen: CGRect) -> WindowAction? {
        guard contains(screen, point) else { return nil }
        let left = point.x - screen.minX, right = screen.maxX - point.x
        let top = point.y - screen.minY, bottom = screen.maxY - point.y
        guard min(left, right, top, bottom) <= edge else { return nil }

        if top <= corner, left <= corner { return .topLeft }
        if top <= corner, right <= corner { return .topRight }
        if bottom <= corner, left <= corner { return .bottomLeft }
        if bottom <= corner, right <= corner { return .bottomRight }
        if left <= edge { return .leftHalf }
        if right <= edge { return .rightHalf }
        if top <= edge { return .maximize }
        if screen.height > screen.width { return .bottomHalf }
        switch left / screen.width {
        case ..<(1.0 / 3): return .firstThird
        case ..<(2.0 / 3): return .centerThird
        default: return .lastThird
        }
    }

    public static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }
}
