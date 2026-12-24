import Foundation

public enum ScrollOrigin: Hashable, Sendable {
    case device(senderID: UInt64)
    case program(processID: Int32)
    case unknown
}

public struct SwipeMemory: Sendable {
    private var byOrigin: [ScrollOrigin: ScrollFlips] = [:]
    private var latest: ScrollFlips?

    public init() {}

    public mutating func remember(_ flips: ScrollFlips, for origin: ScrollOrigin) {
        byOrigin[origin] = flips
        latest = flips
    }

    public func flips(forCoastingFrom origin: ScrollOrigin) -> ScrollFlips? {
        origin == .unknown ? latest : byOrigin[origin] ?? latest
    }
}

public struct ReportLimiter: Sendable {
    static let interval: TimeInterval = 0.5
    private var lastReports: [String: TimeInterval] = [:]

    public init() {}

    public mutating func shouldReport(_ id: String, at time: TimeInterval) -> Bool {
        if let last = lastReports[id], time - last < Self.interval { return false }
        lastReports[id] = time
        return true
    }
}
