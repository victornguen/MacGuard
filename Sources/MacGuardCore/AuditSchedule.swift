import Foundation

public struct AuditSchedule: Sendable {
    public let interval: TimeInterval
    private var lastRun: Date?

    public init(interval: TimeInterval = 60) {
        self.interval = interval
    }

    public mutating func shouldRun(now: Date) -> Bool {
        guard let lastRun else {
            self.lastRun = now
            return true
        }
        guard now.timeIntervalSince(lastRun) >= interval else { return false }
        self.lastRun = now
        return true
    }
}
