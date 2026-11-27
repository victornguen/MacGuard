import XCTest
@testable import MacGuardCore

final class AuditScheduleTests: XCTestCase {
    func testAuditRunsImmediatelyThenOnlyAfterSixtySeconds() {
        var schedule = AuditSchedule()
        let start = Date(timeIntervalSince1970: 1_000)

        XCTAssertTrue(schedule.shouldRun(now: start))
        XCTAssertFalse(schedule.shouldRun(now: start.addingTimeInterval(3)))
        XCTAssertFalse(schedule.shouldRun(now: start.addingTimeInterval(59)))
        XCTAssertTrue(schedule.shouldRun(now: start.addingTimeInterval(60)))
    }
}
