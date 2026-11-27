import XCTest
@testable import MacGuardCore

final class ConnectionCollectorTests: XCTestCase {
    private let lsofFixture = """
    p42
    cnc
    f1
    PTCP
    n127.0.0.1:1234->127.0.0.1:4321
    TST=ESTABLISHED
    f2
    PTCP
    n127.0.0.1:1235->127.0.0.1:4321
    TST=ESTABLISHED
    """
    private let psFixture = "42 /usr/bin/nc\n"

    func testCollectsMultipleSocketsAndExecutablePaths() async throws {
        let runner = StubCommandRunner { [lsofFixture, psFixture] command in
            switch command.path {
            case "/usr/sbin/lsof":
                return CommandOutput(status: 0, stdout: Data(lsofFixture.utf8), stderr: Data())
            case "/bin/ps":
                return CommandOutput(status: 0, stdout: Data(psFixture.utf8), stderr: Data())
            case "/usr/bin/codesign" where command.arguments.contains("--verify"):
                return CommandOutput(status: 0, stdout: Data(), stderr: Data())
            case "/usr/bin/codesign":
                return CommandOutput(status: 0, stdout: Data(), stderr: Data("Authority=Test Authority\n".utf8))
            default:
                throw CollectorStubError.failed
            }
        }
        let now = Date(timeIntervalSince1970: 1_000)
        let collector = ConnectionCollector(runner: runner, now: { now })

        let batch = try await collector.collect()
        await collector.refreshSignatures()
        let signatures = await collector.signatures()

        XCTAssertEqual(batch.current.count, 2)
        XCTAssertEqual(Set(batch.current.values.map(\.id.executablePath)), ["/usr/bin/nc"])
        XCTAssertEqual(batch.events.filter { $0.kind == .opened }.count, 2)
        XCTAssertEqual(signatures["/usr/bin/nc"]?.status, .valid)
        XCTAssertEqual(signatures["/usr/bin/nc"]?.authority, "Test Authority")
    }

    func testCollectorFailureKeepsLastGoodSnapshot() async throws {
        let runner = CollectorFailureRunner(lsof: lsofFixture, ps: psFixture)
        let collector = ConnectionCollector(runner: runner)

        let first = try await collector.collect()
        await runner.failLsof(true)
        do {
            _ = try await collector.collect()
            XCTFail("Expected the second collection to fail")
        } catch {
            let cached = await collector.cachedSnapshots()
            XCTAssertEqual(cached, first.current)
        }
    }

    func testSignatureInspectionOnlyForNewPaths() async throws {
        let runner = StubCommandRunner { [lsofFixture, psFixture] command in
            switch command.path {
            case "/usr/sbin/lsof":
                return CommandOutput(status: 0, stdout: Data(lsofFixture.utf8), stderr: Data())
            case "/bin/ps":
                return CommandOutput(status: 0, stdout: Data(psFixture.utf8), stderr: Data())
            case "/usr/bin/codesign" where command.arguments.contains("--verify"):
                return CommandOutput(status: 0, stdout: Data(), stderr: Data())
            case "/usr/bin/codesign":
                return CommandOutput(status: 0, stdout: Data(), stderr: Data("Authority=Test Authority\n".utf8))
            default:
                throw CollectorStubError.failed
            }
        }
        let collector = ConnectionCollector(runner: runner)

        _ = try await collector.collect()
        await collector.refreshSignatures()
        _ = try await collector.collect()
        await collector.refreshSignatures()
        let commands = await runner.commands
        let signatureCalls = commands.filter { $0.path == "/usr/bin/codesign" }

        XCTAssertEqual(signatureCalls.count, 2)
    }

    func testCollectDoesNotWaitForSignatureInspection() async throws {
        let runner = SlowSignatureRunner(lsof: lsofFixture, ps: psFixture)
        let collector = ConnectionCollector(runner: runner)
        let start = Date()

        _ = try await collector.collect()

        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        await collector.refreshSignatures()
        let signatures = await collector.signatures()
        XCTAssertEqual(signatures["/usr/bin/nc"]?.status, .valid)
    }
}

private actor SlowSignatureRunner: CommandRunning {
    private let lsof: String
    private let ps: String

    init(lsof: String, ps: String) {
        self.lsof = lsof
        self.ps = ps
    }

    func run(_ command: Command) async throws -> CommandOutput {
        switch command.path {
        case "/usr/sbin/lsof":
            return CommandOutput(status: 0, stdout: Data(lsof.utf8), stderr: Data())
        case "/bin/ps":
            return CommandOutput(status: 0, stdout: Data(ps.utf8), stderr: Data())
        case "/usr/bin/codesign":
            try await Task.sleep(nanoseconds: 1_000_000_000)
            if command.arguments.contains("--verify") {
                return CommandOutput(status: 0, stdout: Data(), stderr: Data())
            }
            return CommandOutput(status: 0, stdout: Data(), stderr: Data("Authority=Slow Test\n".utf8))
        default:
            throw CollectorStubError.failed
        }
    }
}

private enum CollectorStubError: Error {
    case failed
}

private actor CollectorFailureRunner: CommandRunning {
    private let lsof: String
    private let ps: String
    private var shouldFail = false

    init(lsof: String, ps: String) {
        self.lsof = lsof
        self.ps = ps
    }

    func failLsof(_ value: Bool) {
        shouldFail = value
    }

    func run(_ command: Command) async throws -> CommandOutput {
        switch command.path {
        case "/usr/sbin/lsof":
            if shouldFail { throw CollectorStubError.failed }
            return CommandOutput(status: 0, stdout: Data(lsof.utf8), stderr: Data())
        case "/bin/ps":
            return CommandOutput(status: 0, stdout: Data(ps.utf8), stderr: Data())
        case "/usr/bin/codesign" where command.arguments.contains("--verify"):
            return CommandOutput(status: 1, stdout: Data(), stderr: Data("not signed".utf8))
        default:
            return CommandOutput(status: 0, stdout: Data(), stderr: Data())
        }
    }
}
