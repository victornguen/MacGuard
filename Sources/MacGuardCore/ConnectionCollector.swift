import Foundation

public struct CollectionBatch: Equatable, Sendable {
    public let current: [ConnectionID: ConnectionSnapshot]
    public let events: [HistoryEvent]

    public init(current: [ConnectionID: ConnectionSnapshot], events: [HistoryEvent]) {
        self.current = current
        self.events = events
    }
}

public enum CollectorError: Error, Equatable {
    case commandFailed(String, Int32)
}

public actor ConnectionCollector {
    private let runner: any CommandRunning
    private let pathResolver: ProcessPathResolver
    private let signatureInspector: SignatureInspector
    private let now: @Sendable () -> Date
    private var previous: [ConnectionID: ConnectionSnapshot] = [:]
    private var signatureResults: [String: SignatureInfo] = [:]
    private var inspectedPaths: Set<String> = []

    public init(
        runner: any CommandRunning,
        pathResolver: ProcessPathResolver = ProcessPathResolver(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.runner = runner
        self.pathResolver = pathResolver
        self.signatureInspector = SignatureInspector(runner: runner)
        self.now = now
    }

    public func collect() async throws -> CollectionBatch {
        let lsof = try await run(Command(
            path: "/usr/sbin/lsof",
            arguments: ["-nP", "-i", "-F", "fcpPnT"],
            timeout: 10
        ))
        let ps = try await run(Command(
            path: "/bin/ps",
            arguments: ["-axo", "pid=,comm="],
            timeout: 10
        ))

        let observed = LsofParser.parse(String(decoding: lsof.stdout, as: UTF8.self))
        var processes = ProcessListParser.parse(String(decoding: ps.stdout, as: UTF8.self))
        for pid in Set(observed.map(\.pid)) {
            if let path = pathResolver.path(for: pid) {
                processes[pid] = ObservedProcess(pid: pid, executablePath: path)
            }
        }

        let result = SnapshotDiffer.reconcile(
            previous: previous,
            observed: observed,
            processes: processes,
            now: now()
        )
        previous = result.current
        return CollectionBatch(current: result.current, events: result.events)
    }

    public func refreshSignatures() async {
        let paths = Set(previous.keys.map(\.executablePath).filter { !$0.isEmpty }).sorted()
        for path in paths where !inspectedPaths.contains(path) {
            signatureResults[path] = await signatureInspector.inspect(path: path)
            inspectedPaths.insert(path)
        }
    }

    public func cachedSnapshots() -> [ConnectionID: ConnectionSnapshot] {
        previous
    }

    public func signatures() -> [String: SignatureInfo] {
        signatureResults
    }

    private func run(_ command: Command) async throws -> CommandOutput {
        let output = try await runner.run(command)
        guard output.status == 0 else {
            throw CollectorError.commandFailed(command.path, output.status)
        }
        return output
    }
}
