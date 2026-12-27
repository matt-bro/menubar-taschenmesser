import AppKit
import TaschenmesserCore

final class ScrollTap {
    var onScroll: (ScrollInput) -> Void = { _ in }
    private let rules = Rules()
    private let tally = Tally()
    private var worker: Worker?

    func apply(isActive: Bool, rules newRules: [String: ScrollRule]) {
        rules.set(newRules)
        if !isActive {
            worker?.stop()
            worker = nil
        } else if worker == nil {
            worker = Worker(rules: rules, tally: tally) { [weak self] source in
                Task { @MainActor in self?.onScroll(source) }
            }
        }
    }

    func noteActivity() {
        tally.takeSummaries().forEach { ActivityLog.shared.note($0, tool: .scrolling) }
    }

    private nonisolated final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var tally = ScrollTally()
        func add(_ name: String) { lock.withLock { tally.add(name) } }
        func takeSummaries() -> [String] { lock.withLock { tally.takeSummaries() } }
    }

    private nonisolated final class Rules: @unchecked Sendable {
        private let lock = NSLock()
        private var byID: [String: ScrollRule] = [:]
        func set(_ rules: [String: ScrollRule]) { lock.withLock { byID = rules } }
        func rule(for source: ScrollInput) -> ScrollRule { lock.withLock { byID[source.id] } ?? .initial(for: source) }
    }

    private nonisolated final class Worker: @unchecked Sendable {
        private let rules: Rules
        private let tally: Tally
        private var names: [ScrollOrigin: String] = [:]
        private let onScroll: @Sendable (ScrollInput) -> Void
        private var tap: CFMachPort!
        private var runLoop: CFRunLoop!
        private let finder: ScrollInputFinder
        private var swipes = SwipeMemory()
        private var reports = ReportLimiter()

        init?(rules: Rules, tally: Tally, onScroll: @escaping @Sendable (ScrollInput) -> Void) {
            self.rules = rules
            self.tally = tally
            self.onScroll = onScroll
            finder = ScrollInputFinder(onLateFind: onScroll)
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
                                              eventsOfInterest: 1 << CGEventType.scrollWheel.rawValue,
                                              callback: { _, type, event, context in
                if let context {
                    autoreleasepool { Unmanaged<Worker>.fromOpaque(context).takeUnretainedValue().handle(type, event) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
            self.tap = tap

            let ready = DispatchSemaphore(value: 0)
            let thread = Thread { [self] in
                runLoop = CFRunLoopGetCurrent()
                CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, self.tap, 0), .commonModes)
                CGEvent.tapEnable(tap: self.tap, enable: true)
                ready.signal()
                CFRunLoopRun()
            }
            thread.name = "Scroll tap"
            thread.qualityOfService = .userInteractive
            thread.start()
            ready.wait()
        }

        func stop() {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            CFRunLoopStop(runLoop)
        }

        private func handle(_ type: CGEventType, _ event: CGEvent) {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if CFMachPortIsValid(tap) { CGEvent.tapEnable(tap: tap, enable: true) }
                return
            }
            guard type == .scrollWheel else { return }

            let deviceEvent = DeviceEvent(in: event)
            let origin = ScrollInputFinder.origin(of: event, deviceEvent)
            let isCoasting = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
            if isCoasting, let flips = swipes.flips(forCoastingFrom: origin) {
                if ScrollEventEditor.flip(flips, event, deviceEvent) { tally.add(names[origin] ?? "an unidentified device") }
                return
            }

            let isNotched = event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0
            let source = finder.source(for: origin, isNotched: isNotched)
            if let source, reports.shouldReport(source.id, at: ProcessInfo.processInfo.systemUptime) { onScroll(source) }

            let rule = rules.rule(for: source ?? .unidentified(isNotched: isNotched))
            let flips = rule.flips(isNatural: NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false)
            if !isNotched { swipes.remember(flips, for: origin) }
            let name = source?.name ?? "an unidentified device"
            if names.count > 100 { names = [:] }
            names[origin] = name
            let hasNewStep = isNotched && ScrollEventEditor.setStep(rule, event)
            let isFlipped = ScrollEventEditor.flip(flips, event, deviceEvent)
            if hasNewStep || isFlipped { tally.add(name) }
        }
    }
}
