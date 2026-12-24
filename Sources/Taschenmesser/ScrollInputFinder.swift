import CoreGraphics
import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem
import TaschenmesserCore
import Synchronization

nonisolated final class ScrollInputFinder: Sendable {
    private enum Device {
        case known(ScrollDevice)
        case searching(isNotched: Set<Bool>)
        case notFound(at: ContinuousClock.Instant)
    }
    private static let attempts: [Duration] = [.zero, .milliseconds(100), .milliseconds(300), .seconds(1), .seconds(2)]
    private static let retryInterval: Duration = .seconds(30)

    private let onLateFind: @Sendable (ScrollInput) -> Void
    private let devices = Mutex<[UInt64: Device]>([:])
    private let programs = Mutex<[String: ScrollInput]>([:])

    init(onLateFind: @escaping @Sendable (ScrollInput) -> Void) { self.onLateFind = onLateFind }

    static func origin(of event: CGEvent, _ deviceEvent: DeviceEvent?) -> ScrollOrigin {
        if let deviceEvent {
            let id = deviceEvent.senderID
            return id == 0 ? .unknown : .device(senderID: id)
        }
        let processID = pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventSourceUnixProcessID))
        return processID == 0 ? .unknown : .program(processID: processID)
    }

    func source(for origin: ScrollOrigin, isNotched: Bool) -> ScrollInput? {
        switch origin {
        case .unknown: return .unidentified(isNotched: isNotched)
        case .program(let processID): return program(processID)
        case .device(let senderID): return device(senderID, isNotched: isNotched)
        }
    }

    private func device(_ id: UInt64, isNotched: Bool) -> ScrollInput? {
        switch devices.withLock({ $0[id] }) {
        case .known(let device): return device.source(isNotched: isNotched)
        case .notFound(let time) where ContinuousClock.now - time < Self.retryInterval: return .unidentified(isNotched: isNotched)
        case .searching:
            let isStillSearching = devices.withLock { devices in
                guard case .searching(var kinds) = devices[id] else { return false }
                if kinds.insert(isNotched).inserted { devices[id] = .searching(isNotched: kinds) }
                return true
            }
            return isStillSearching ? nil : device(id, isNotched: isNotched)
        case .notFound, nil:
            if let device = Self.registryDevice(id) {
                devices.withLock { $0[id] = .known(device) }
                return device.source(isNotched: isNotched)
            }
            devices.withLock { $0[id] = .searching(isNotched: [isNotched]) }
            search(for: id, attempt: 0)
            return nil
        }
    }

    private func search(for id: UInt64, attempt: Int) {
        let delay = Self.attempts[attempt]
        Task.detached(priority: .userInitiated) { [self] in
            try? await Task.sleep(for: delay)
            let device = Self.eventSystemDevice(id)
            if device == nil, attempt + 1 < Self.attempts.count { return search(for: id, attempt: attempt + 1) }
            let previous = devices.withLock { devices in
                let previous = devices[id]
                devices[id] = device.map(Device.known) ?? .notFound(at: .now)
                return previous
            }
            guard case .searching(let kinds) = previous else { return }
            for isNotched in kinds { onLateFind(device?.source(isNotched: isNotched) ?? .unidentified(isNotched: isNotched)) }
        }
    }

    private static func registryDevice(_ id: UInt64) -> ScrollDevice? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let device = hidDevice(above: service)
        defer { if device != 0 { IOObjectRelease(device) } }
        func property(_ key: String) -> Any? {
            for entry in [service, device] where entry != 0 {
                if let value = IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue() { return value }
            }
            return nil
        }
        guard device != 0 || IOObjectConformsTo(service, "IOHIDEventService") != 0 else { return nil }
        return ScrollDevice(isOnAnotherMac: false, property: property)
    }

    private static func hidDevice(above service: io_registry_entry_t) -> io_registry_entry_t {
        var entry = service
        IOObjectRetain(entry)
        while IOObjectConformsTo(entry, kIOHIDDeviceKey) == 0 {
            var parent: io_registry_entry_t = 0
            let result = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            guard result == KERN_SUCCESS else { return 0 }
            entry = parent
        }
        return entry
    }

    private static func eventSystemDevice(_ id: UInt64) -> ScrollDevice? {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        guard let service = services.first(where: { (IOHIDServiceClientGetRegistryID($0) as? NSNumber)?.uint64Value == id })
        else { return nil }
        return ScrollDevice(isOnAnotherMac: true) { IOHIDServiceClientCopyProperty(service, $0 as CFString) }
    }

    private func program(_ processID: pid_t) -> ScrollInput {
        guard let path = Self.path(of: processID) else { return .endedProgram }
        if let known = programs.withLock({ $0[path] }) { return known }
        let source: ScrollInput
        if let bundle = Self.bundle(containing: path), let id = bundle.bundleIdentifier {
            let names = ["CFBundleDisplayName", "CFBundleName"].compactMap { bundle.object(forInfoDictionaryKey: $0) as? String }
            source = .program(identity: id, name: names.first { !$0.isEmpty } ?? bundle.bundleURL.deletingPathExtension().lastPathComponent)
        } else {
            source = .program(identity: path, name: URL(fileURLWithPath: path).lastPathComponent)
        }
        programs.withLock { $0[path] = source }
        return source
    }

    private static func path(of processID: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(processID, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    private static func bundle(containing path: String) -> Bundle? {
        var url = URL(fileURLWithPath: path).deletingLastPathComponent()
        while url.pathComponents.count > 1 {
            if ["app", "appex", "xpc"].contains(url.pathExtension), let bundle = Bundle(url: url), bundle.bundleIdentifier != nil {
                return bundle
            }
            url.deleteLastPathComponent()
        }
        return nil
    }
}
