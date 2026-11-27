import XCTest
@testable import MacGuardCore

final class HistoryStoreTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacGuardTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testHistorySurvivesRestartAndUsesPrivatePermissions() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let event = HistoryEvent(kind: .opened, timestamp: now, connection: makeSnapshot())
        let store = HistoryStore(directory: directory, now: { now })

        try await store.append([event])
        let restarted = HistoryStore(directory: directory, now: { now })
        let loaded = try await restarted.load()

        XCTAssertEqual(loaded, [event])
        let directoryMode = try FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber
        let fileMode = try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("connections.jsonl").path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(directoryMode?.intValue, 0o700)
        XCTAssertEqual(fileMode?.intValue, 0o600)
    }

    func testRetentionByAgeAndCount() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let old = HistoryEvent(kind: .closed, timestamp: now.addingTimeInterval(-8 * 86_400), connection: makeSnapshot())
        let recent = (0..<10_001).map { index in
            HistoryEvent(kind: .opened, timestamp: now.addingTimeInterval(TimeInterval(index)), connection: makeSnapshot())
        }
        let store = HistoryStore(directory: directory, now: { now.addingTimeInterval(10_001) })

        try await store.append([old] + recent)
        let loaded = try await store.load()

        XCTAssertEqual(loaded.count, 10_000)
        XCTAssertFalse(loaded.contains(old))
        XCTAssertEqual(loaded.first?.timestamp, now.addingTimeInterval(1))
        XCTAssertEqual(loaded.last?.timestamp, now.addingTimeInterval(10_000))
    }

    func testCorruptHistoryLineIsSkippedAndReported() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let first = HistoryEvent(kind: .opened, timestamp: now, connection: makeSnapshot())
        let store = HistoryStore(directory: directory, now: { now })
        try await store.append([first])
        let file = directory.appendingPathComponent("connections.jsonl")
        let handle = try FileHandle(forUpdating: file)
        handle.seekToEndOfFile()
        handle.write(Data("not-json\n".utf8))
        try handle.close()

        let loaded = try await store.load()
        XCTAssertEqual(loaded, [first])
        let dropped = await store.droppedLineCount
        XCTAssertEqual(dropped, 1)

        let second = HistoryEvent(kind: .closed, timestamp: now.addingTimeInterval(1), connection: makeSnapshot())
        try await store.append([second])
        let repaired = try await store.load()
        XCTAssertEqual(repaired, [first, second])
        let remainingDropped = await store.droppedLineCount
        XCTAssertEqual(remainingDropped, 0)
    }

    func testHistoryWriteFailureDoesNotEraseExistingEvents() async throws {
        let directory = try makeDirectory()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let first = HistoryEvent(kind: .opened, timestamp: now, connection: makeSnapshot())
        let store = HistoryStore(directory: directory, now: { now })
        try await store.append([first])
        let file = directory.appendingPathComponent("connections.jsonl")
        let original = try Data(contentsOf: file)

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        let second = HistoryEvent(kind: .closed, timestamp: now.addingTimeInterval(1), connection: makeSnapshot())
        do {
            try await store.append([second])
            XCTFail("Expected the read-only history directory to reject the write")
        } catch {
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }
}
