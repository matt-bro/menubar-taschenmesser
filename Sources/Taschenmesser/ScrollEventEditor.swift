import AppKit
import TaschenmesserCore

nonisolated enum ScrollEventEditor {
    private struct Axis {
        let lines, points, fixedPoint: CGEventField
        let inDeviceEvent: DeviceEvent.Axis
        static let vertical = Axis(lines: .scrollWheelEventDeltaAxis1, points: .scrollWheelEventPointDeltaAxis1,
                                   fixedPoint: .scrollWheelEventFixedPtDeltaAxis1, inDeviceEvent: .vertical)
        static let horizontal = Axis(lines: .scrollWheelEventDeltaAxis2, points: .scrollWheelEventPointDeltaAxis2,
                                     fixedPoint: .scrollWheelEventFixedPtDeltaAxis2, inDeviceEvent: .horizontal)
    }

    static func setStep(_ rule: ScrollRule, _ event: CGEvent) -> Bool {
        let field = Axis.vertical.lines
        let current = event.getIntegerValueField(field)
        guard let lines = rule.adjusted(lines: current) else { return false }
        event.setIntegerValueField(field, value: lines)
        return lines != current
    }

    static func flip(_ flips: ScrollFlips, _ event: CGEvent, _ deviceEvent: DeviceEvent?) -> Bool {
        let vertical = flips.vertical && reverse(.vertical, of: event, deviceEvent)
        let sideways = flips.sideways && reverse(.horizontal, of: event, deviceEvent)
        return vertical || sideways
    }

    private static func reverse(_ axis: Axis, of event: CGEvent, _ deviceEvent: DeviceEvent?) -> Bool {
        let lines = event.getIntegerValueField(axis.lines)
        let points = event.getIntegerValueField(axis.points)
        let fixedPoint = event.getDoubleValueField(axis.fixedPoint)
        event.setIntegerValueField(axis.lines, value: -lines)
        event.setIntegerValueField(axis.points, value: -points)
        event.setDoubleValueField(axis.fixedPoint, value: -fixedPoint)
        deviceEvent?.reverse(axis.inDeviceEvent)
        return lines != 0 || points != 0 || fixedPoint != 0
    }
}
