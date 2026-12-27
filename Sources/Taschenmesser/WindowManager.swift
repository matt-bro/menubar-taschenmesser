import AppKit
import ApplicationServices
import TaschenmesserCore

struct AXWindow: Hashable {
    let element: AXUIElement

    static func == (a: AXWindow, b: AXWindow) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }

    static func focused() -> AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = (element.element(kAXFocusedWindowAttribute) ?? element.element(kAXMainWindowAttribute)) else { return nil }
        return AXWindow(element: window)
    }

    static func matching(_ window: ServerWindow) -> AXWindow? {
        let app = AXUIElementCreateApplication(window.pid)
        let windows = (app.attribute(kAXWindowsAttribute) as? [AXUIElement] ?? []).map(AXWindow.init)
        return windows.compactMap { candidate -> (AXWindow, CGFloat)? in
            guard let frame = candidate.frame, WindowGeometry.isSame(frame.size, window.frame.size) else { return nil }
            return (candidate, hypot(frame.minX - window.frame.minX, frame.minY - window.frame.minY))
        }.min { $0.1 < $1.1 }?.0
    }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    var frame: CGRect? {
        var position = CGPoint.zero, size = CGSize.zero
        guard let positionValue = element.value(kAXPositionAttribute), AXValueGetValue(positionValue, .cgPoint, &position),
              let sizeValue = element.value(kAXSizeAttribute), AXValueGetValue(sizeValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    var isFullScreen: Bool { (element.attribute("AXFullScreen") as? Bool) ?? false }

    var isResizable: Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable) == .success && settable.boolValue
    }

    func setPosition(_ point: CGPoint) {
        var point = point
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        }
    }

    func setSize(_ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
    }

    func withoutAnimation(_ work: () -> Void) {
        let flag = "AXEnhancedUserInterface"
        let app = AXUIElementCreateApplication(pid)
        let wasOn = (app.attribute(flag) as? Bool) ?? false
        if wasOn { AXUIElementSetAttributeValue(app, flag as CFString, kCFBooleanFalse) }
        work()
        if wasOn { AXUIElementSetAttributeValue(app, flag as CFString, kCFBooleanTrue) }
    }
}

struct ServerWindow {
    let id: CGWindowID, pid: pid_t, frame: CGRect

    static func at(_ point: CGPoint) -> ServerWindow? {
        list([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID).first { $0.frame.contains(point) }
    }

    var current: ServerWindow? { Self.list(.optionIncludingWindow, id).first }

    private static func list(_ options: CGWindowListOption, _ id: CGWindowID) -> [ServerWindow] {
        (CGWindowListCopyWindowInfo(options, id) as? [[CFString: Any]] ?? []).compactMap { info in
            guard info[kCGWindowLayer] as? Int == 0, let id = info[kCGWindowNumber] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID] as? pid_t, let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ServerWindow(id: id, pid: pid, frame: frame)
        }
    }
}

private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }
    func element(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    func value(_ name: String) -> AXValue? {
        guard let value = attribute(name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }
}

struct Display {
    let full: CGRect, usable: CGRect

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func all() -> [Display] {
        NSScreen.screens.map {
            Display(full: WindowGeometry.flipped($0.frame, primaryHeight: primaryHeight),
                    usable: WindowGeometry.flipped($0.visibleFrame, primaryHeight: primaryHeight))
        }.sorted { ($0.full.minX, $0.full.minY) < ($1.full.minX, $1.full.minY) }
    }
}

final class WindowManager {
    private struct Placement {
        var original: CGRect
        var applied: CGRect
        var action: WindowAction
        var step: Int
    }
    private var placements: [AXWindow: Placement] = [:]
    private lazy var dragSnapper = DragSnapper(manager: self)

    init() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }

    func setSnapping(_ enabled: Bool) { dragSnapper.setEnabled(enabled) }

    func performOnFocusedWindow(_ action: WindowAction) {
        guard let window = AXWindow.focused() else { return NSSound.beep() }
        perform(action, on: window)
    }

    func perform(_ action: WindowAction, on window: AXWindow, original: CGRect? = nil) {
        let displays = Display.all()
        guard !window.isFullScreen, let current = window.frame,
              let index = WindowGeometry.screenIndex(for: current, in: displays.map(\.full)) else { return NSSound.beep() }

        let previous = untouchedPlacement(of: window, at: current)
        var placement = Placement(original: previous?.original ?? original ?? current, applied: current, action: action, step: 0)
        var screen = displays[index].usable
        let target: CGRect

        switch action {
        case .restore:
            guard let previous else { return NSSound.beep() }
            placements[window] = nil
            note(action, window, from: current, to: move(window, to: previous.original, screen: screen))
            return
        case .nextDisplay, .previousDisplay:
            guard displays.count > 1 else { return NSSound.beep() }
            let offset = action == .nextDisplay ? 1 : displays.count - 1
            let destination = displays[(index + offset) % displays.count].usable
            target = WindowGeometry.moved(current, from: screen, to: destination, tiled: previous != nil)
            screen = destination
            placement.action = previous?.action ?? action
            placement.step = previous?.step ?? 0
        default:
            if let previous, previous.action == action { placement.step = previous.step + 1 }
            guard let frame = WindowGeometry.frame(for: action, window: current, screen: screen, step: placement.step) else { return }
            target = frame
        }

        placement.applied = move(window, to: target, screen: screen)
        note(action, window, from: current, to: placement.applied)
        if placements.count > 200 { placements.removeAll() }
        placements[window] = placement
    }

    private func note(_ action: WindowAction, _ window: AXWindow, from old: CGRect, to new: CGRect) {
        let app = ActivityLog.appName(window.pid)
        ActivityLog.shared.note(WindowGeometry.isSame(old, new) ? "Left a window of \(app) where it was: \(action.title)"
                                    : "Moved a window of \(app): \(action.title)", tool: .windows)
    }

    func restoreSizeWhileDragging(_ window: AXWindow, tiledFrame: CGRect, pointer: CGPoint) -> CGRect? {
        guard let placement = untouchedPlacement(of: window, at: tiledFrame) else { return nil }
        placements[window] = nil
        window.withoutAnimation {
            window.setSize(placement.original.size)
            if let frame = window.frame, pointer.x > frame.maxX {
                window.setPosition(CGPoint(x: pointer.x - frame.width / 2, y: frame.minY))
            }
        }
        ActivityLog.shared.note("Gave a dragged window of \(ActivityLog.appName(window.pid)) its old size back", tool: .windows)
        return placement.original
    }

    func isTiled(_ window: ServerWindow) -> Bool {
        placements.contains { $0.key.pid == window.pid && WindowGeometry.isSame($0.value.applied, window.frame) }
    }

    private func untouchedPlacement(of window: AXWindow, at frame: CGRect) -> Placement? {
        guard let placement = placements[window], WindowGeometry.isSame(placement.applied, frame) else { return nil }
        return placement
    }

    @discardableResult
    private func move(_ window: AXWindow, to target: CGRect, screen: CGRect) -> CGRect {
        guard window.isResizable else {
            if let size = window.frame?.size {
                window.setPosition(WindowGeometry.clamped(
                    CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height),
                    to: screen).origin)
            }
            return window.frame ?? target
        }
        window.withoutAnimation {
            window.setSize(target.size)
            window.setPosition(target.origin)
            window.setSize(target.size)
            if let actual = window.frame, !WindowGeometry.isSame(actual, target) {
                window.setPosition(WindowGeometry.aligned(actual: actual.size, target: target, screen: screen))
            }
        }
        return window.frame ?? target
    }
}

final class DragSnapper {
    private unowned let manager: WindowManager
    private var monitor: Any?
    private lazy var preview = SnapPreview()

    private struct Drag {
        let start: ServerWindow
        let wasTiled: Bool
        var original: CGRect
        var window: AXWindow?
    }
    private var drag: Drag?
    private var zone: WindowAction?

    init(manager: WindowManager) { self.manager = manager }

    func setEnabled(_ enabled: Bool) {
        if enabled, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                let type = event.type
                MainActor.assumeIsolated { self?.handle(type) }
            }
        } else if !enabled, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            finish()
        }
    }

    private func handle(_ type: NSEvent.EventType) {
        let cocoa = NSEvent.mouseLocation
        let pointer = CGPoint(x: cocoa.x, y: Display.primaryHeight - cocoa.y)
        switch type {
        case .leftMouseDown:
            finish()
            drag = ServerWindow.at(pointer).map { Drag(start: $0, wasTiled: manager.isTiled($0), original: $0.frame) }
        case .leftMouseDragged:
            dragged(to: pointer)
        case .leftMouseUp:
            if let drag, let window = drag.window, let zone {
                manager.perform(zone, on: window, original: drag.original)
            }
            finish()
        default: break
        }
    }

    private func dragged(to pointer: CGPoint) {
        guard var drag else { return }
        let display = Display.all().first { SnapZones.contains($0.full, pointer) }
        let candidate = display.flatMap { SnapZones.action(at: pointer, screen: $0.full) }

        if drag.window == nil, candidate != nil || drag.wasTiled {
            guard let current = drag.start.current else { return }
            guard !WindowGeometry.isSame(current.frame, drag.start.frame) else { return }
            guard WindowGeometry.isSame(current.frame.size, drag.start.frame.size),
                  let window = AXWindow.matching(current) else {
                self.drag = nil
                return
            }
            drag.window = window
            if drag.wasTiled,
               let original = manager.restoreSizeWhileDragging(window, tiledFrame: drag.start.frame, pointer: pointer) {
                drag.original = original
            }
            self.drag = drag
        }

        guard drag.window != nil, candidate != zone else { return }
        zone = candidate
        if let candidate, let display,
           let frame = WindowGeometry.frame(for: candidate, window: drag.start.frame, screen: display.usable) {
            preview.show(WindowGeometry.flipped(frame, primaryHeight: Display.primaryHeight))
        } else {
            preview.hide()
        }
    }

    private func finish() {
        drag = nil
        if zone != nil { preview.hide() }
        zone = nil
    }
}

private final class SnapPreview {
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        let glass = NSGlassEffectView()
        glass.style = .clear
        glass.cornerRadius = 20
        glass.tintColor = .controlAccentColor.withAlphaComponent(0.3)
        panel.contentView = glass
    }

    func show(_ frame: CGRect) {
        panel.setFrame(frame.insetBy(dx: 5, dy: 5), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}
