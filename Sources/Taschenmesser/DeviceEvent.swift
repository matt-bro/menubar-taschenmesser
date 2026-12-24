import CoreGraphics
import Foundation

nonisolated struct DeviceEvent {
    enum Axis: UInt32 {
        case horizontal = 0x60000
        case vertical = 0x60001
    }

    private struct Functions {
        typealias CopyEvent = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        typealias GetSenderID = @convention(c) (UnsafeMutableRawPointer) -> UInt64
        typealias GetFloat = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Double
        typealias SetFloat = @convention(c) (UnsafeMutableRawPointer, UInt32, Double) -> Void
        let copyEvent: CopyEvent
        let getSenderID: GetSenderID
        let getFloat: GetFloat
        let setFloat: SetFloat
    }
    private static let functions: Functions? = {
        func find<T>(_ name: String, as type: T.Type) -> T? {
            let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
            return dlsym(everywhere, name).map { unsafeBitCast($0, to: type) }
        }
        guard let copyEvent = find("CGEventCopyIOHIDEvent", as: Functions.CopyEvent.self),
              let getSenderID = find("IOHIDEventGetSenderID", as: Functions.GetSenderID.self),
              let getFloat = find("IOHIDEventGetFloatValue", as: Functions.GetFloat.self),
              let setFloat = find("IOHIDEventSetFloatValue", as: Functions.SetFloat.self) else { return nil }
        return Functions(copyEvent: copyEvent, getSenderID: getSenderID, getFloat: getFloat, setFloat: setFloat)
    }()
    static var isAvailable: Bool { functions != nil }

    private let functions: Functions
    private let object: AnyObject

    init?(in event: CGEvent) {
        guard let functions = Self.functions,
              let pointer = withExtendedLifetime(event, { functions.copyEvent(Unmanaged.passUnretained(event).toOpaque()) })
        else { return nil }
        self.functions = functions
        object = Unmanaged<AnyObject>.fromOpaque(pointer).takeRetainedValue()
    }

    private func withPointer<T>(_ body: (UnsafeMutableRawPointer) -> T) -> T {
        withExtendedLifetime(object) { body(Unmanaged.passUnretained(object).toOpaque()) }
    }

    var senderID: UInt64 { withPointer { functions.getSenderID($0) } }

    func reverse(_ axis: Axis) {
        withPointer { functions.setFloat($0, axis.rawValue, -functions.getFloat($0, axis.rawValue)) }
    }
}
