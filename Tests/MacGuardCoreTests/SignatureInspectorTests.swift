import XCTest
@testable import MacGuardCore

actor StubCommandRunner: CommandRunning {
    private(set) var commands: [Command] = []
    private let handler: @Sendable (Command) throws -> CommandOutput

    init(handler: @escaping @Sendable (Command) throws -> CommandOutput) {
        self.handler = handler
    }

    func run(_ command: Command) async throws -> CommandOutput {
        commands.append(command)
        return try handler(command)
    }

    var callCount: Int {
        commands.count
    }
}

private enum StubError: Error {
    case failed
}

final class SignatureInspectorTests: XCTestCase {
    func testValidSignatureAuthorityAndCaching() async {
        let runner = StubCommandRunner { command in
            if command.arguments.contains("--verify") {
                return CommandOutput(status: 0, stdout: Data(), stderr: Data("valid on disk".utf8))
            }
            return CommandOutput(
                status: 0,
                stdout: Data(),
                stderr: Data("Authority=Developer ID Application: Test\nAuthority=Apple Root CA\n".utf8)
            )
        }
        let inspector = SignatureInspector(runner: runner)

        let first = await inspector.inspect(path: "/valid")
        let second = await inspector.inspect(path: "/valid")

        XCTAssertEqual(first.status, .valid)
        XCTAssertEqual(first.authority, "Developer ID Application: Test")
        XCTAssertEqual(second, first)
        let callCount = await runner.callCount
        XCTAssertEqual(callCount, 2)
    }

    func testInvalidSignature() async {
        let runner = StubCommandRunner { _ in
            CommandOutput(status: 1, stdout: Data(), stderr: Data("code signature invalid".utf8))
        }

        let info = await SignatureInspector(runner: runner).inspect(path: "/invalid")

        XCTAssertEqual(info.status, .invalid)
    }

    func testUnsignedExecutable() async {
        let runner = StubCommandRunner { _ in
            CommandOutput(status: 1, stdout: Data(), stderr: Data("code object is not signed at all".utf8))
        }

        let info = await SignatureInspector(runner: runner).inspect(path: "/unsigned")

        XCTAssertEqual(info.status, .unsigned)
    }

    func testInspectionFailureIsUnknown() async {
        let runner = StubCommandRunner { _ in throw StubError.failed }

        let info = await SignatureInspector(runner: runner).inspect(path: "/unknown")

        XCTAssertEqual(info.status, .unknown)
    }
}
