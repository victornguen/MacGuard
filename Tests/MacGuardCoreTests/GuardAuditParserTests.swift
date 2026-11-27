import XCTest
@testable import MacGuardCore

final class GuardAuditParserTests: XCTestCase {
    func testParsesServiceProcessAndSocketRecords() {
        let audit = GuardAuditParser.parse("""
        SERVICE\tsystem\tcom.ws1.hub.hubd\tdisabled\t0\t/Library/LaunchDaemons/com.airwatch.airwatchd.plist\t/Library/Application Support/AirWatch/hubd
        PROCESS\t61660\troot\t/Library/Application Support/Assist/assistd
        SOCKET\t61660\tTCP\t127.0.0.1:1234\t193.232.108.153:443
        """)

        XCTAssertEqual(audit.services.count, 1)
        XCTAssertEqual(audit.services[0].domain, "system")
        XCTAssertEqual(audit.services[0].label, "com.ws1.hub.hubd")
        XCTAssertEqual(audit.services[0].state, .disabled)
        XCTAssertEqual(audit.services[0].pid, 0)
        XCTAssertEqual(audit.services[0].plistPath, "/Library/LaunchDaemons/com.airwatch.airwatchd.plist")
        XCTAssertEqual(audit.services[0].programPath, "/Library/Application Support/AirWatch/hubd")

        XCTAssertEqual(audit.processes, [GuardProcess(pid: 61660, user: "root", path: "/Library/Application Support/Assist/assistd")])
        XCTAssertEqual(audit.sockets.count, 1)
        XCTAssertEqual(audit.sockets[0].local, Endpoint(host: "127.0.0.1", port: 1234))
        XCTAssertEqual(audit.sockets[0].remote, Endpoint(host: "193.232.108.153", port: 443))
    }

    func testRejectsMalformedLinesWithoutDroppingValidRecords() {
        let audit = GuardAuditParser.parse("""
        SERVICE\tsystem\tcom.ws1.hub.hubd\tdisabled\t0\t/Library/LaunchDaemons/a.plist\t/Library/Application Support/AirWatch/hubd
        SERVICE\tsystem\tmissing-fields
        SERVICE\tsystem\tcom.ws1.hub.hubd\tunexpected\t0\t/tmp/a.plist\t/tmp/hubd
        PROCESS\tnot-a-pid\troot\t/tmp/assistd
        SOCKET\t42\tTCP\t127.0.0.1:1234
        UNKNOWN\tignored
        """)

        XCTAssertEqual(audit.services.count, 1)
        XCTAssertTrue(audit.processes.isEmpty)
        XCTAssertTrue(audit.sockets.isEmpty)
    }

    func testEmptySocketRemoteIsNil() {
        let audit = GuardAuditParser.parse("SOCKET\t42\tUDP\t*:*\t")

        XCTAssertEqual(audit.sockets.count, 1)
        XCTAssertEqual(audit.sockets[0].remote, nil)
    }
}
