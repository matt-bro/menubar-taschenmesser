import AppKit
import IOKit.ps
import IOKit.pwr_mgt

final class AwakeManager {
    var onChange: () -> Void = {}
    private(set) var isActive = false
    private(set) var endDate: Date?

    var allowDisplaySleep = false {
        didSet { if isActive, allowDisplaySleep != oldValue { createAssertion() } }
    }
    var batteryThreshold = 0

    private var assertion: IOPMAssertionID?
    private var timer: Timer?

    func toggle() { isActive ? stop() : start(for: nil) }

    func start(for duration: TimeInterval?) {
        endDate = duration.map { Date().addingTimeInterval($0) }
        isActive = createAssertion()
        timer?.invalidate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        onChange()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        releaseAssertion()
        isActive = false
        endDate = nil
        onChange()
    }

    private func check() {
        if let endDate, endDate <= Date() { return stop() }
        if batteryThreshold > 0, let level = Self.batteryLevelWhenUnplugged(), level < batteryThreshold { stop() }
    }

    @discardableResult
    private func createAssertion() -> Bool {
        releaseAssertion()
        let type = allowDisplaySleep ? kIOPMAssertPreventUserIdleSystemSleep : kIOPMAssertPreventUserIdleDisplaySleep
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Taschenmesser: keep awake" as CFString, &id)
        guard result == kIOReturnSuccess else { return false }
        assertion = id
        return true
    }

    private func releaseAssertion() {
        if let assertion { IOPMAssertionRelease(assertion) }
        assertion = nil
    }

    private static func batteryLevelWhenUnplugged() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  details[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let current = details[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return current * 100 / maximum
        }
        return nil
    }
}
