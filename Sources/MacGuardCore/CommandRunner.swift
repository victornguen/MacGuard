import Foundation

public struct Command: Sendable {
    public let path: String
    public let arguments: [String]
    public let timeout: TimeInterval

    public init(path: String, arguments: [String], timeout: TimeInterval) {
        self.path = path
        self.arguments = arguments
        self.timeout = timeout
    }
}

public struct CommandOutput: Sendable {
    public let status: Int32
    public let stdout: Data
    public let stderr: Data

    public init(status: Int32, stdout: Data, stderr: Data) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum CommandError: Error, Equatable {
    case timedOut
    case launchFailed(String)
}

public protocol CommandRunning: Sendable {
    func run(_ command: Command) async throws -> CommandOutput
}

private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var reachedEOF = false

    var finished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return reachedEOF
    }

    var contents: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        if chunk.isEmpty {
            reachedEOF = true
        } else {
            data.append(chunk)
        }
    }
}

public struct ProcessCommandRunner: CommandRunning {
    public init() {}

    public func run(_ command: Command) async throws -> CommandOutput {
        let process = Process()
        let stdout = Pipe()
        let stderr = Pipe()
        let stdoutBuffer = OutputBuffer()
        let stderrBuffer = OutputBuffer()

        process.executableURL = URL(fileURLWithPath: command.path)
        process.arguments = command.arguments
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { handle in
            stdoutBuffer.append(handle.availableData)
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            stderrBuffer.append(handle.availableData)
        }

        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            throw CommandError.launchFailed(error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(command.timeout)
        while process.isRunning {
            if Task.isCancelled {
                process.terminate()
                process.waitUntilExit()
                throw CancellationError()
            }
            if Date() >= deadline {
                process.terminate()
                process.waitUntilExit()
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                throw CommandError.timedOut
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        process.waitUntilExit()
        let drainDeadline = Date().addingTimeInterval(1)
        while (!stdoutBuffer.finished || !stderrBuffer.finished), Date() < drainDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil

        return CommandOutput(
            status: process.terminationStatus,
            stdout: stdoutBuffer.contents,
            stderr: stderrBuffer.contents
        )
    }
}
