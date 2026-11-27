import Foundation

public struct Endpoint: Hashable, Codable, Sendable {
    public let host: String
    public let port: Int?

    public init(host: String, port: Int?) {
        self.host = host
        self.port = port
    }
}

public struct ObservedSocket: Hashable, Sendable {
    public let pid: Int32
    public let fd: String
    public let processName: String
    public let transport: String
    public let local: Endpoint
    public let remote: Endpoint?
    public let state: String?

    public init(pid: Int32, fd: String, processName: String, transport: String, local: Endpoint, remote: Endpoint?, state: String?) {
        self.pid = pid
        self.fd = fd
        self.processName = processName
        self.transport = transport
        self.local = local
        self.remote = remote
        self.state = state
    }
}

public struct ObservedProcess: Hashable, Sendable {
    public let pid: Int32
    public let executablePath: String

    public init(pid: Int32, executablePath: String) {
        self.pid = pid
        self.executablePath = executablePath
    }
}

public struct ConnectionID: Hashable, Codable, Sendable {
    public let pid: Int32
    public let fd: String
    public let executablePath: String
    public let transport: String
    public let local: Endpoint
    public let remote: Endpoint?

    public init(pid: Int32, fd: String, executablePath: String, transport: String, local: Endpoint, remote: Endpoint?) {
        self.pid = pid
        self.fd = fd
        self.executablePath = executablePath
        self.transport = transport
        self.local = local
        self.remote = remote
    }
}

public enum GuardServiceState: String, Codable, Sendable {
    case enabled
    case disabled
    case notLoaded = "not-loaded"
    case unknown
}

public struct GuardService: Hashable, Sendable {
    public let domain: String
    public let label: String
    public let state: GuardServiceState
    public let pid: Int32
    public let plistPath: String
    public let programPath: String

    public init(domain: String, label: String, state: GuardServiceState, pid: Int32, plistPath: String, programPath: String) {
        self.domain = domain
        self.label = label
        self.state = state
        self.pid = pid
        self.plistPath = plistPath
        self.programPath = programPath
    }
}

public struct GuardProcess: Hashable, Sendable {
    public let pid: Int32
    public let user: String
    public let path: String

    public init(pid: Int32, user: String, path: String) {
        self.pid = pid
        self.user = user
        self.path = path
    }
}

public struct GuardSocket: Hashable, Sendable {
    public let pid: Int32
    public let transport: String
    public let local: Endpoint
    public let remote: Endpoint?

    public init(pid: Int32, transport: String, local: Endpoint, remote: Endpoint?) {
        self.pid = pid
        self.transport = transport
        self.local = local
        self.remote = remote
    }
}

public struct GuardAudit: Equatable, Sendable {
    public let services: [GuardService]
    public let processes: [GuardProcess]
    public let sockets: [GuardSocket]

    public init(services: [GuardService] = [], processes: [GuardProcess] = [], sockets: [GuardSocket] = []) {
        self.services = services
        self.processes = processes
        self.sockets = sockets
    }
}
