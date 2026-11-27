import Foundation

public struct ConnectionSnapshot: Hashable, Codable, Sendable {
    public let id: ConnectionID
    public let processName: String
    public let state: String?
    public let firstSeen: Date
    public let lastSeen: Date

    public init(id: ConnectionID, processName: String, state: String?, firstSeen: Date, lastSeen: Date) {
        self.id = id
        self.processName = processName
        self.state = state
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
    }
}

public struct HistoryEvent: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case opened
        case closed
    }

    public let kind: Kind
    public let timestamp: Date
    public let connection: ConnectionSnapshot

    public init(kind: Kind, timestamp: Date, connection: ConnectionSnapshot) {
        self.kind = kind
        self.timestamp = timestamp
        self.connection = connection
    }
}

public enum SnapshotDiffer {
    public static func reconcile(
        previous: [ConnectionID: ConnectionSnapshot],
        observed: [ObservedSocket],
        processes: [Int32: ObservedProcess],
        now: Date
    ) -> (current: [ConnectionID: ConnectionSnapshot], events: [HistoryEvent]) {
        var current: [ConnectionID: ConnectionSnapshot] = [:]
        var events: [HistoryEvent] = []

        for socket in observed {
            let path = processes[socket.pid]?.executablePath ?? ""
            let id = ConnectionID(
                pid: socket.pid,
                fd: socket.fd,
                executablePath: path,
                transport: socket.transport,
                local: socket.local,
                remote: socket.remote
            )
            let snapshot = ConnectionSnapshot(
                id: id,
                processName: socket.processName,
                state: socket.state,
                firstSeen: previous[id]?.firstSeen ?? now,
                lastSeen: now
            )
            current[id] = snapshot
            if previous[id] == nil {
                events.append(HistoryEvent(kind: .opened, timestamp: now, connection: snapshot))
            }
        }

        for id in previous.keys.sorted(by: { $0.fd < $1.fd }) where current[id] == nil {
            if let snapshot = previous[id] {
                events.append(HistoryEvent(kind: .closed, timestamp: now, connection: snapshot))
            }
        }

        return (current, events)
    }
}
