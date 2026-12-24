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

    static func setStep(_ rule: ScrollRule, _ event: CGEvent) {
        let field = Axis.vertical.lines
        if let lines = rule.adjusted(lines: event.getIntegerValueField(field)) { event.setIntegerValueField(field, value: lines) }
    }

    static func flip(_ flips: ScrollFlips, _ event: CGEvent, _ deviceEvent: DeviceEvent?) {
        if flips.vertical { reverse(.vertical, of: event, deviceEvent) }
        if flips.sideways { reverse(.horizontal, of: event, deviceEvent) }
    }

    private static func reverse(_ axis: Axis, of event: CGEvent, _ deviceEvent: DeviceEvent?) {
        let lines = event.getIntegerValueField(axis.lines)
        let points = event.getIntegerValueField(axis.points)
        let fixedPoint = event.getDoubleValueField(axis.fixedPoint)
        event.setIntegerValueField(axis.lines, value: -lines)
        event.setIntegerValueField(axis.points, value: -points)
        event.setDoubleValueField(axis.fixedPoint, value: -fixedPoint)
        deviceEvent?.reverse(axis.inDeviceEvent)
    }
}
