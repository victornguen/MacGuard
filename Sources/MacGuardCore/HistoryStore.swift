import Foundation

public actor HistoryStore {
    private let directory: URL
    private let file: URL
    private let now: @Sendable () -> Date
    private let fileManager = FileManager.default
    public private(set) var droppedLineCount = 0

    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.file = directory.appendingPathComponent("connections.jsonl")
        self.now = now
    }

    public func load() throws -> [HistoryEvent] {
        try readEvents()
    }

    public func append(_ events: [HistoryEvent]) throws {
        guard !events.isEmpty else { return }
        let merged = try readEvents() + events
        try write(retained(merged, referenceDate: now()))
    }

    public func prune(referenceDate: Date) throws {
        try write(retained(readEvents(), referenceDate: referenceDate))
    }

    private func readEvents() throws -> [HistoryEvent] {
        try ensureDirectory()
        guard fileManager.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        guard !data.isEmpty else { return [] }

        var events: [HistoryEvent] = []
        var dropped = 0
        for line in data.split(separator: 0x0a) {
            do {
                events.append(try JSONDecoder().decode(HistoryEvent.self, from: Data(line)))
            } catch {
                dropped += 1
            }
        }
        droppedLineCount = dropped
        return events
    }

    private func retained(_ events: [HistoryEvent], referenceDate: Date) -> [HistoryEvent] {
        let cutoff = referenceDate.addingTimeInterval(-7 * 86_400)
        let sorted = events.enumerated().sorted { lhs, rhs in
            if lhs.element.timestamp == rhs.element.timestamp {
                return lhs.offset < rhs.offset
            }
            return lhs.element.timestamp < rhs.element.timestamp
        }.map(\.element)
        return Array(sorted.filter { $0.timestamp >= cutoff }.suffix(10_000))
    }

    private func ensureDirectory() throws {
        let directoryExists = fileManager.fileExists(atPath: directory.path)
        if !directoryExists {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } else if !fileManager.fileExists(atPath: file.path) {
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
    }

    private func write(_ events: [HistoryEvent]) throws {
        try ensureDirectory()
        var data = Data()
        for event in events {
            data.append(try JSONEncoder().encode(event))
            data.append(0x0a)
        }

        let temporary = directory.appendingPathComponent(".connections-\(UUID().uuidString).tmp")
        defer { try? fileManager.removeItem(at: temporary) }

        try data.write(to: temporary, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        if fileManager.fileExists(atPath: file.path) {
            _ = try fileManager.replaceItemAt(file, withItemAt: temporary)
        } else {
            _ = try fileManager.moveItem(at: temporary, to: file)
        }
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
