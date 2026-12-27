import AppKit
import IOKit

setvbuf(stdout, nil, _IOLBF, 0)
var failures = 0
let shots = CommandLine.arguments[1]

func check(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
    print("\(passed ? "PASS" : "FAIL")  \(name)\(passed ? "" : "  -> " + detail())")
    if !passed { failures += 1 }
}
func pause(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
@discardableResult func wait(_ limit: Double = 3, until condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(limit)
    while Date() < end { if condition() { return true }; pause(0.05) }
    return condition()
}
@discardableResult func run(_ command: String) -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", command]
    process.standardOutput = pipe
    try! process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
func screenshot(_ name: String) { run("screencapture -x '\(shots)/\(name).png'") }

let source = CGEventSource(stateID: .hidSystemState)
func press(_ key: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)!
        event.flags = (123...126).contains(key) ? flags.union([.maskSecondaryFn, .maskNumericPad]) : flags
        event.post(tap: .cghidEventTap)
        pause(0.03)
    }
}
var lastPoint = CGPoint.zero
func mouse(_ type: CGEventType, _ point: CGPoint) {
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
    event.setIntegerValueField(.mouseEventClickState, value: type == .mouseMoved ? 0 : 1)
    event.setIntegerValueField(.mouseEventDeltaX, value: Int64(point.x - lastPoint.x))
    event.setIntegerValueField(.mouseEventDeltaY, value: Int64(point.y - lastPoint.y))
    lastPoint = point
    event.post(tap: .cghidEventTap)
    pause(0.03)
}
func drag(from start: CGPoint, to end: CGPoint, beforeDrop: () -> Void = {}) {
    mouse(.mouseMoved, start)
    mouse(.leftMouseDown, start)
    pause(0.2)
    let before = windowFrame()
    var isCarried = false
    for step in 1...20 {
        let t = CGFloat(step) / 20
        let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
        mouse(.leftMouseDragged, point)
        if step == 5, windowFrame().origin == before.origin { isCarried = true }
        if isCarried, let window = window() {
            var origin = CGPoint(x: before.minX + point.x - start.x, y: max(area.minY, before.minY + point.y - start.y))
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
        }
    }
    mouse(.leftMouseDragged, end)
    mouse(.leftMouseDragged, end)
    pause(0.4)
    print("      while dragging: window \(windowFrame()), moved by \(isCarried ? "the test" : "macOS")")
    beforeDrop()
    mouse(.leftMouseUp, end)
    pause(0.5)
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
var textEdit: AXUIElement {
    let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first
    return AXUIElementCreateApplication(app?.processIdentifier ?? 0)
}
func window() -> AXUIElement? { (attribute(textEdit, kAXWindowsAttribute) as? [AXUIElement])?.first }
func frame(of element: AXUIElement) -> CGRect? {
    guard let p = attribute(element, kAXPositionAttribute), let s = attribute(element, kAXSizeAttribute) else { return nil }
    var position = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &position)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: position, size: size)
}
func center(of element: AXUIElement) -> CGPoint? { frame(of: element).map { CGPoint(x: $0.midX, y: $0.midY) } }
func windowFrame() -> CGRect { window().flatMap(frame) ?? .zero }
func isNear(_ a: CGRect, _ b: CGRect) -> Bool {
    [a.minX - b.minX, a.minY - b.minY, a.width - b.width, a.height - b.height].allSatisfy { abs($0) <= 4 }
}
func documentText() -> String {
    guard let focused = attribute(textEdit, kAXFocusedUIElementAttribute) else { return "<no focus>" }
    return attribute(focused as! AXUIElement, kAXValueAttribute) as? String ?? "<no text>"
}
func clipboard() -> String { NSPasteboard.general.string(forType: .string) ?? "<none>" }
func copy(_ text: String, concealed: Bool = false) {
    let item = NSPasteboardItem()
    item.setString(text, forType: .string)
    if concealed { item.setString("", forType: .init("org.nspasteboard.ConcealedType")) }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([item])
    pause(0.9)
}
let store = NSHomeDirectory() + "/Library/Application Support/Taschenmesser/Clipboard"
func isStored(_ text: String) -> Bool { !run("grep -rl '\(text)' '\(store)' 2>/dev/null").isEmpty }
func panelIsVisible() -> Bool {
    let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains {
        $0[kCGWindowOwnerName as String] as? String == "Taschenmesser" && ($0[kCGWindowLayer as String] as? Int) == 101
    }
}

let defaults = UserDefaults(suiteName: "local.taschenmesser")!
func appPID() -> pid_t { NSRunningApplication.runningApplications(withBundleIdentifier: "local.taschenmesser").first?.processIdentifier ?? 0 }
func restartApp(_ change: () -> Void) {
    run("pkill -x Taschenmesser; while pgrep -xq Taschenmesser; do sleep 0.1; done")
    change()
    defaults.synchronize()
    run("open -g /Applications/Taschenmesser.app")
    wait(5) { appPID() != 0 }
    pause(1.5)
}
func tapCount() -> Int {
    var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: 64)
    var count: UInt32 = 0
    CGGetEventTapList(64, &taps, &count)
    return taps.prefix(Int(count)).filter { $0.tappingProcess == appPID() }.count
}
func find(_ element: AXUIElement, role: String, title: String) -> AXUIElement? {
    let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { attribute(element, $0) as? String }
    if attribute(element, kAXRoleAttribute) as? String == role, names.contains(title) { return element }
    for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let match = find(child, role: role, title: title) { return match }
    }
    return nil
}
func settingsTab(_ title: String) -> AXUIElement? { find(AXUIElementCreateApplication(appPID()), role: kAXButtonRole, title: title) }

check("test driver may use Accessibility", AXIsProcessTrusted())
let screen = NSScreen.screens[0]
let full = CGRect(origin: .zero, size: screen.frame.size)
let area = CGRect(x: screen.visibleFrame.minX, y: full.height - screen.visibleFrame.maxY,
                  width: screen.visibleFrame.width, height: screen.visibleFrame.height)
print("screen \(full), usable \(area)")
check("app is running", wait(10) { !run("pgrep -x Taschenmesser").isEmpty })
check("TextEdit is ready", wait(15) { windowFrame() != .zero })
NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?.activate(options: [])
pause(1)

let controlOption: CGEventFlags = [.maskControl, .maskAlternate]
func half(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: area.minX + x, y: area.minY, width: width, height: area.height) }
func expect(_ name: String, _ frame: CGRect) {
    check(name, wait { isNear(windowFrame(), frame) }, "is \(windowFrame()), expected \(frame)")
}

let original = windowFrame()
press(123, controlOption); expect("⌃⌥← left half", half(0, area.width / 2))
press(123, controlOption); expect("⌃⌥← again: two thirds", half(0, area.width * 2 / 3))
press(124, controlOption); expect("⌃⌥→ right half", half(area.width / 2, area.width / 2))
press(36, controlOption); expect("⌃⌥↩ maximize", area)
press(3, controlOption); expect("⌃⌥F center third", half(area.width / 3, area.width / 3))
press(51, controlOption); expect("⌃⌥⌫ restore", original)

screenshot("before-drag")
func titleBar() -> CGPoint { CGPoint(x: windowFrame().midX + windowFrame().width / 4, y: windowFrame().minY + 8) }
drag(from: titleBar(), to: CGPoint(x: 0, y: full.midY)) { screenshot("snap-preview") }
expect("drag to left edge snaps", half(0, area.width / 2))
drag(from: titleBar(), to: CGPoint(x: full.midX, y: full.midY))
check("dragging away restores the size", abs(windowFrame().width - original.width) <= 4, "\(windowFrame()) vs \(original)")
drag(from: titleBar(), to: CGPoint(x: full.midX, y: 0))
expect("drag to top edge maximizes", area)
press(51, controlOption)
check("restore after snapping", wait { abs(windowFrame().width - original.width) <= 4 }, "\(windowFrame())")

typealias Pointer = UnsafeRawPointer
func symbol<T>(_ name: String, _ type: T.Type) -> T { unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type) }
dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
let hidOf = symbol("CGEventCopyIOHIDEvent", (@convention(c) (Pointer) -> Pointer?).self)
let setHID = symbol("SLEventSetIOHIDEvent", (@convention(c) (Pointer, Pointer) -> Void).self)
let makeHIDScroll = symbol("IOHIDEventCreateScrollEvent", (@convention(c) (Pointer?, UInt64, Double, Double, Double, UInt32) -> Pointer).self)
let setSender = symbol("IOHIDEventSetSenderID", (@convention(c) (Pointer, UInt64) -> Void).self)
let hidValue = symbol("IOHIDEventGetFloatValue", (@convention(c) (Pointer, UInt32) -> Double).self)

struct Seen: Equatable { var lines: Int64, points: Int64, sideways: Int64, hid: Double?, isNatural: Bool }
var seen: Seen?
let tap = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                            eventsOfInterest: 1 << CGEventType.scrollWheel.rawValue, callback: { _, _, event, _ in
    let hid = hidOf(Unmanaged.passUnretained(event).toOpaque())
    seen = Seen(lines: event.getIntegerValueField(.scrollWheelEventDeltaAxis1), points: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
                sideways: event.getIntegerValueField(.scrollWheelEventDeltaAxis2), hid: hid.map { hidValue($0, 6 << 16 | 1) },
                isNatural: NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false)
    return Unmanaged.passUnretained(event)
}, userInfo: nil)!
CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)

func scroll(_ unit: CGScrollEventUnit, _ y: Int32, _ x: Int32 = 0, device: UInt64? = nil, isNatural: Bool = false) -> Seen? {
    seen = nil
    let event = CGEvent(scrollWheelEvent2Source: source, units: unit, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)!
    if let device {
        event.setIntegerValueField(CGEventField(rawValue: 137)!, value: isNatural ? 1 : 0)
        let hid = makeHIDScroll(nil, mach_absolute_time(), Double(x), Double(y), 0, 0)
        setSender(hid, device)
        setHID(Unmanaged.passUnretained(event).toOpaque(), hid)
    }
    event.post(tap: .cghidEventTap)
    wait(1) { seen != nil }
    return seen
}
func anyDevice() -> UInt64 {
    var iterator: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &iterator)
    while case let service = IOIteratorNext(iterator), service != 0 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &id)
        func property(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue() }
        if let name = property("Product"), property("HIDScrollAccelerationType") as? String != "HIDTrackpadScrollAcceleration" {
            print("      scrolling as \(name)")
            return id
        }
    }
    return 0
}
let someDevice = anyDevice()
check("one event tap while Scrolling is on", tapCount() == 1, "\(tapCount())")
var out = scroll(.line, 4, 2, device: someDevice, isNatural: true)
check("a mouse is turned back while macOS scrolls naturally", out?.isNatural == true && out?.lines == -4 && (out?.points ?? 0) < 0 && out?.sideways == -2, "\(out as Any)")
check("the device's own numbers are reversed too", out?.hid == -4, "\(out as Any)")
out = scroll(.line, 4, 2, device: someDevice)
check("a mouse that needs no change is left alone", out?.isNatural == false && out?.lines == 4 && out?.sideways == 2 && out?.hid == 4, "\(out as Any)")
out = scroll(.line, 1, device: someDevice, isNatural: true)
check("one notch scrolls three lines", out?.lines == -3, "\(out as Any)")
out = scroll(.line, 4, 2)
check("scrolling posted by another program is left alone", out?.lines == 4 && out?.sideways == 2, "\(out as Any)")
out = scroll(.line, 1)
check("including its step size", out?.lines == 1, "\(out as Any)")
out = scroll(.pixel, 30)
check("also when it is smooth", out?.points == 30, "\(out as Any)")

pause(0.5); defaults.synchronize()
func scrollEntries() -> [[String: Any]] {
    let json = defaults.data(forKey: "scroll.catalog").flatMap { try? JSONSerialization.jsonObject(with: $0) }
    return (json as? [String: Any])?["entries"] as? [[String: Any]] ?? []
}
func sourceInfo(_ entry: [String: Any]) -> [String: Any] { entry["source"] as? [String: Any] ?? [:] }
func isThisProgram(_ entry: [String: Any]) -> Bool {
    sourceInfo(entry)["kind"] as? String == "program" && sourceInfo(entry)["name"] as? String == "driver"
}
check("the mouse is in the list", scrollEntries().contains {
    sourceInfo($0)["kind"] as? String == "mouse" && sourceInfo($0)["isNotched"] as? Bool == true
}, "\(scrollEntries())")
check("this program is in the list once", scrollEntries().filter(isThisProgram).count == 1, "\(scrollEntries())")

copy("alpha-entry"); copy("beta-entry"); copy("gamma-entry")
copy("secret-entry", concealed: true)
check("copied text is stored", isStored("alpha-entry") && isStored("gamma-entry"))
check("concealed text is not stored", !isStored("secret-entry"))
check("stored files are private", run("stat -f %Lp '\(store)' '\(store)'/*.clip | sort -u").split(separator: "\n") == ["600", "700"])
press(8, [.maskCommand, .maskShift])
check("⇧⌘C opens the history", wait { panelIsVisible() })
check("TextEdit stays the active app", NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.TextEdit")
pause(0.5); screenshot("clipboard")
press(125); press(36)
check("↓ ↩ copies the second entry", wait { clipboard() == "beta-entry" }, clipboard())
check("history closes", wait { !panelIsVisible() })

press(8, [.maskCommand, .maskShift]); wait { panelIsVisible() }; pause(0.5)
for key: CGKeyCode in [0, 37, 35, 4] { press(key) }
pause(0.3); screenshot("clipboard-search")
press(36, .maskAlternate)
check("typing searches and ⌥↩ pastes into TextEdit", wait { documentText().contains("alpha-entry") },
      "document: \(documentText()), clipboard: \(clipboard())")
press(8, [.maskCommand, .maskShift]); wait { panelIsVisible() }; press(53)
check("Escape closes the history", wait { !panelIsVisible() })

check("power assertion is held", run("pmset -g assertions").contains("Taschenmesser: keep awake"))

func clickIcon(_ button: CGMouseButton) -> Bool {
    guard let bar = attribute(AXUIElementCreateApplication(appPID()), "AXExtrasMenuBar"),
          let icon = (attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first,
          let center = center(of: icon) else { return false }
    for type in button == .left ? [CGEventType.leftMouseDown, .leftMouseUp] : [.rightMouseDown, .rightMouseUp] {
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: center, mouseButton: button)!.post(tap: .cghidEventTap)
        pause(0.05)
    }
    return true
}
func openSettings() -> Bool {
    run("open -a /Applications/Taschenmesser.app")
    return wait { settingsTab("General") != nil }
}
check("opening the app again shows Settings", openSettings())
pause(0.5); screenshot("settings")
if let tab = settingsTab("Scrolling") { AXUIElementPerformAction(tab, kAXPressAction as CFString) }
pause(0.7); screenshot("settings-scrolling")
check("menu bar icon can be clicked", clickIcon(.left))
pause(0.7); screenshot("menu")
press(53); pause(0.3)
_ = clickIcon(.right)
check("right click turns Keep Awake off", wait { !run("pmset -g assertions").contains("Taschenmesser: keep awake") })
screenshot("icon-folded")

restartApp {
    let entries = scrollEntries().map { entry in
        var entry = entry
        if isThisProgram(entry) { entry["rule"] = ["direction": "reversed", "sideways": "unchanged"] }
        return entry
    }
    defaults.set(try! JSONSerialization.data(withJSONObject: ["entries": entries]), forKey: "scroll.catalog")
}
out = scroll(.line, 4, 2)
check("a program set to be flipped vertically only is", out?.lines == -4 && out?.sideways == 2, "\(out as Any)")

restartApp { for tool in ["scrolling", "windows", "awake"] { defaults.set(false, forKey: "tool." + tool) } }
check("no event tap with Scrolling and Windows off", tapCount() == 0, "\(tapCount())")
check("Keep Awake is off although it starts on launch", !run("pmset -g assertions").contains("Taschenmesser: keep awake"))
check("scrolling is untouched", scroll(.line, 4, 2)?.lines == 4)
NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?.activate(options: [])
pause(0.7)
let untouched = windowFrame()
press(123, controlOption); pause(0.7)
check("⌃⌥← does nothing", windowFrame() == untouched, "\(windowFrame())")
press(8, [.maskCommand, .maskShift])
check("the clipboard history still opens", wait { panelIsVisible() })
press(53); wait { !panelIsVisible() }
check("Settings shows only the loaded tool", openSettings() && settingsTab("Clipboard") != nil && settingsTab("Windows") == nil && settingsTab("Scrolling") == nil)
check("Settings has the activity list", settingsTab("Activity") != nil)
pause(0.5); screenshot("settings-tools-off")

func settingsSwitch(after title: String) -> AXUIElement? {
    func flatten(_ element: AXUIElement) -> [AXUIElement] {
        [element] + (attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).flatMap(flatten)
    }
    let windows = attribute(AXUIElementCreateApplication(appPID()), kAXWindowsAttribute) as? [AXUIElement] ?? []
    return windows.flatMap(flatten).drop { attribute($0, kAXValueAttribute) as? String != title }
        .first { attribute($0, kAXRoleAttribute) as? String == kAXCheckBoxRole }
}
func clickSwitch(_ title: String) {
    func state() -> String { settingsSwitch(after: title).flatMap { attribute($0, kAXValueAttribute) }.map { "\($0)" } ?? "?" }
    guard let point = settingsSwitch(after: title).flatMap(center) else { return check("the \(title) switch is accessible", false) }
    let before = state()
    mouse(.mouseMoved, point); mouse(.leftMouseDown, point); mouse(.leftMouseUp, point)
    pause(0.5)
    print("      clicked \(title) at \(point): \(before) -> \(state())")
}
clickSwitch("Scrolling")
check("turning Scrolling on loads it", wait { tapCount() == 1 && settingsTab("Scrolling") != nil }, "\(tapCount())")
pause(0.5); screenshot("settings-tool-on")
let settingsTitle = (attribute(AXUIElementCreateApplication(appPID()), kAXWindowsAttribute) as? [AXUIElement])?.first
    .flatMap { attribute($0, kAXTitleAttribute) as? String }
check("Settings stays on the same tab", settingsTitle == "General", "\(settingsTitle as Any)")
clickSwitch("Scrolling")
check("turning it off unloads it", wait { tapCount() == 0 && settingsTab("Scrolling") == nil }, "\(tapCount()) taps, stored \(run("defaults read local.taschenmesser tool.scrolling"))")

check("app is still running", !run("pgrep -x Taschenmesser").isEmpty)
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
