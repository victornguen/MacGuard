import Foundation

enum EndpointParser {
    static func parse(_ raw: String) -> Endpoint? {
        if raw.hasPrefix("[") {
            guard let closing = raw.firstIndex(of: "]") else { return nil }
            let host = String(raw[raw.index(after: raw.startIndex)..<closing])
            let remainder = raw[raw.index(after: closing)...]
            guard remainder.first == ":" else { return nil }
            return Endpoint(host: host, port: parsePort(String(remainder.dropFirst())))
        }

        guard let separator = raw.lastIndex(of: ":") else { return nil }
        let host = String(raw[..<separator])
        guard !host.isEmpty else { return nil }
        return Endpoint(host: host, port: parsePort(String(raw[raw.index(after: separator)...])))
    }

    static func parseName(_ raw: String) -> (local: Endpoint, remote: Endpoint?)? {
        if let arrow = raw.range(of: "->") {
            guard let local = parse(String(raw[..<arrow.lowerBound])),
                  let remote = parse(String(raw[arrow.upperBound...])) else {
                return nil
            }
            return (local, remote)
        }

        guard let local = parse(raw) else { return nil }
        return (local, nil)
    }

    private static func parsePort(_ raw: String) -> Int? {
        raw == "*" || raw.isEmpty ? nil : Int(raw)
    }
}

public enum LsofParser {
    public static func parse(_ text: String) -> [ObservedSocket] {
        var sockets: [ObservedSocket] = []
        var pid: Int32?
        var processName = ""
        var fd: String?
        var transport: String?
        var local: Endpoint?
        var remote: Endpoint?
        var state: String?

        func finalize() {
            defer {
                fd = nil
                transport = nil
                local = nil
                remote = nil
                state = nil
            }

            guard let pid, let fd, let transport, let local else { return }
            sockets.append(ObservedSocket(
                pid: pid,
                fd: fd,
                processName: processName,
                transport: transport,
                local: local,
                remote: remote,
                state: state
            ))
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let field = line.first else { continue }
            let value = String(line.dropFirst())
            switch field {
            case "p":
                finalize()
                pid = Int32(value)
                processName = ""
            case "c":
                processName = value
            case "f":
                finalize()
                fd = value
            case "P":
                transport = value
            case "n":
                if let endpoints = EndpointParser.parseName(value) {
                    local = endpoints.local
                    remote = endpoints.remote
                } else {
                    local = nil
                    remote = nil
                }
            case "T" where value.hasPrefix("ST="):
                state = String(value.dropFirst(3))
            default:
                continue
            }
        }

        finalize()
        return sockets
    }
}
