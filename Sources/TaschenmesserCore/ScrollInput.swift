import Foundation

public struct ScrollInput: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case trackpad, mouse, program
        case unidentified
    }

    public let id: String
    public let name: String
    public let kind: Kind
    public let isNotched: Bool

    init(idParts: [String], name: String, kind: Kind, isNotched: Bool = false) {
        id = idParts.map { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }.joined(separator: "/")
        self.name = name
        self.kind = kind
        self.isNotched = isNotched
    }

    public static func program(identity: String, name: String) -> ScrollInput {
        ScrollInput(idParts: ["program", identity], name: name, kind: .program)
    }

    public static let endedProgram = ScrollInput(idParts: ["program"], name: "Unidentified programs", kind: .program)

    public static func unidentified(isNotched: Bool) -> ScrollInput {
        ScrollInput(idParts: ["unidentified", isNotched ? "notched" : "smooth"],
                     name: isNotched ? "Unidentified wheels" : "Unidentified smooth scrolling",
                     kind: .unidentified, isNotched: isNotched)
    }
}

public struct ScrollDevice: Sendable {
    private let identity: [String]
    private let name: String
    private let isTrackpad: Bool

    public init(isOnAnotherMac: Bool, property: (String) -> Any?) {
        func text(_ key: String) -> String? {
            let value = (property(key) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            return value?.isEmpty == false ? value : nil
        }
        func number(_ key: String) -> Int { (property(key) as? NSNumber)?.intValue ?? 0 }

        isTrackpad = Self.isTrackpad(property)
        let isBuiltIn = number("Built-In") != 0
        let product = text("Product")
        let place = isOnAnotherMac ? "elsewhere" : "here"

        let vendor = number("VendorID"), model = number("ProductID")
        if let serial = text("SerialNumber"), Self.isPlausible(serial: serial) {
            identity = ["serial", "\(vendor)", "\(model)", serial]
        } else if let unique = text("PhysicalDeviceUniqueID") {
            identity = ["unique", unique]
        } else if vendor != 0 || model != 0 {
            identity = ["model", "\(vendor)", "\(model)", isBuiltIn ? "inside" : "outside", place]
        } else {
            identity = ["name", product ?? "", place]
        }

        let type = isTrackpad ? "Trackpad" : "Mouse"
        let shortName = isBuiltIn && isTrackpad ? "Built-in Trackpad" : product ?? type
        name = isOnAnotherMac ? shortName + " (another Mac)" : shortName
    }

    public func source(isNotched: Bool) -> ScrollInput {
        let isTrackpad = isTrackpad && !isNotched
        let part = isTrackpad ? "trackpad" : isNotched ? "wheel" : "surface"
        return ScrollInput(idParts: ["device", part] + identity, name: name, kind: isTrackpad ? .trackpad : .mouse, isNotched: isNotched)
    }

    private static func isTrackpad(_ property: (String) -> Any?) -> Bool {
        switch property("HIDScrollAccelerationType") as? String {
        case "HIDTrackpadScrollAcceleration": return true
        case "HIDMouseScrollAcceleration": return false
        default: break
        }
        func isTouchPad(_ page: Any?, _ usage: Any?) -> Bool {
            (page as? NSNumber)?.intValue == 0x0D && (usage as? NSNumber)?.intValue == 0x05
        }
        let pairs = property("DeviceUsagePairs") as? [[String: Any]] ?? []
        return isTouchPad(property("PrimaryUsagePage"), property("PrimaryUsage"))
            || pairs.contains { isTouchPad($0["DeviceUsagePage"], $0["DeviceUsage"]) }
    }

    private static func isPlausible(serial: String) -> Bool {
        serial.count >= 4 && Set(serial).count >= 3 && !"0123456789".contains(serial)
    }
}
