import XCTest
@testable import MacGuardCore

final class CommandRunnerTests: XCTestCase {
    func testEchoRunsDirectlyAndReturnsOutput() async throws {
        let output = try await ProcessCommandRunner().run(
            Command(path: "/bin/echo", arguments: ["hello", "world with spaces"], timeout: 1)
        )

        XCTAssertEqual(output.status, 0)
        XCTAssertEqual(String(decoding: output.stdout, as: UTF8.self), "hello world with spaces\n")
    }

    func testNonzeroExitIsReturned() async throws {
        let output = try await ProcessCommandRunner().run(
            Command(path: "/usr/bin/false", arguments: [], timeout: 1)
        )

        XCTAssertEqual(output.status, 1)
    }

    func testTimeoutTerminatesChild() async {
        let start = Date()
        do {
            _ = try await ProcessCommandRunner().run(
                Command(path: "/bin/sleep", arguments: ["2"], timeout: 0.1)
            )
            XCTFail("Expected a timeout")
        } catch let error as CommandError {
            guard case .timedOut = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertLessThan(Date().timeIntervalSince(start), 1.0)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testProcessPathResolverFindsCurrentProcess() {
        let path = ProcessPathResolver().path(for: getpid())

        XCTAssertNotNil(path)
        XCTAssertTrue(path?.hasPrefix("/") == true)
    }
}
