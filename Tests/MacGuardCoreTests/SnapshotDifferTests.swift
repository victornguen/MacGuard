import XCTest
@testable import MacGuardCore

func makeSocket(fd: String = "1", processName: String = "nc") -> ObservedSocket {
    ObservedSocket(
        pid: 42,
        fd: fd,
        processName: processName,
        transport: "TCP",
        local: Endpoint(host: "127.0.0.1", port: 1234),
        remote: Endpoint(host: "127.0.0.1", port: 4321),
        state: "ESTABLISHED"
    )
}

func makeSnapshot(
    fd: String = "1",
    path: String = "/usr/bin/nc",
    firstSeen: Date = Date(timeIntervalSince1970: 100),
    lastSeen: Date = Date(timeIntervalSince1970: 900),
    state: String? = "ESTABLISHED"
) -> ConnectionSnapshot {
    ConnectionSnapshot(
        id: ConnectionID(
            pid: 42,
            fd: fd,
            executablePath: path,
            transport: "TCP",
            local: Endpoint(host: "127.0.0.1", port: 1234),
            remote: Endpoint(host: "127.0.0.1", port: 4321)
        ),
        processName: "nc",
        state: state,
        firstSeen: firstSeen,
        lastSeen: lastSeen
    )
}

final class SnapshotDifferTests: XCTestCase {
    func testOpenCloseAndFirstLastSeen() {
        let previousSnapshot = makeSnapshot(fd: "old")
        let retainedSnapshot = makeSnapshot(fd: "1", state: "LISTEN")
        let previous = Dictionary(uniqueKeysWithValues: [previousSnapshot, retainedSnapshot].map { ($0.id, $0) })
        let now = Date(timeIntervalSince1970: 1_000)
        let observed = [makeSocket(fd: "1"), makeSocket(fd: "new")]
        let processes: [Int32: ObservedProcess] = [42: ObservedProcess(pid: 42, executablePath: "/usr/bin/nc")]

        let result = SnapshotDiffer.reconcile(previous: previous, observed: observed, processes: processes, now: now)

        XCTAssertEqual(result.current.count, 2)
        XCTAssertNil(result.current[previousSnapshot.id])
        XCTAssertEqual(result.current[retainedSnapshot.id]?.firstSeen, retainedSnapshot.firstSeen)
        XCTAssertEqual(result.current[retainedSnapshot.id]?.lastSeen, now)
        XCTAssertEqual(result.current[retainedSnapshot.id]?.state, "ESTABLISHED")
        XCTAssertEqual(result.events.filter { $0.kind == .opened }.count, 1)
        XCTAssertEqual(result.events.filter { $0.kind == .closed }.count, 1)
        XCTAssertTrue(result.events.allSatisfy { $0.timestamp == now })
    }

    func testUnchangedSocketProducesNoEvents() {
        let snapshot = makeSnapshot()
        let previous = [snapshot.id: snapshot]
        let processes: [Int32: ObservedProcess] = [42: ObservedProcess(pid: 42, executablePath: "/usr/bin/nc")]

        let result = SnapshotDiffer.reconcile(
            previous: previous,
            observed: [makeSocket()],
            processes: processes,
            now: Date(timeIntervalSince1970: 1_000)
        )

        XCTAssertTrue(result.events.isEmpty)
        XCTAssertEqual(result.current[snapshot.id]?.firstSeen, snapshot.firstSeen)
        XCTAssertEqual(result.current[snapshot.id]?.lastSeen, Date(timeIntervalSince1970: 1_000))
    }

    func testPIDReuseClosesOldIdentity() {
        let old = makeSnapshot(path: "/old/nc")
        let processes: [Int32: ObservedProcess] = [42: ObservedProcess(pid: 42, executablePath: "/new/nc")]

        let result = SnapshotDiffer.reconcile(
            previous: [old.id: old],
            observed: [makeSocket()],
            processes: processes,
            now: Date(timeIntervalSince1970: 1_000)
        )

        XCTAssertEqual(result.current.count, 1)
        XCTAssertEqual(result.current.first?.key.executablePath, "/new/nc")
        XCTAssertEqual(Set(result.events.map(\.kind)), [.opened, .closed])
    }
}
