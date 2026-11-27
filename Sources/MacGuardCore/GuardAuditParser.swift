import Foundation

public enum GuardAuditParser {
    public static func parse(_ text: String) -> GuardAudit {
        var services: [GuardService] = []
        var processes: [GuardProcess] = []
        var sockets: [GuardSocket] = []

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard !rawLine.isEmpty else { continue }
            let fields = rawLine.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard let kind = fields.first else { continue }

            switch kind {
            case "SERVICE":
                guard fields.count == 7,
                      let state = GuardServiceState(rawValue: fields[3]),
                      let pid = Int32(fields[4]) else { continue }
                services.append(GuardService(
                    domain: fields[1],
                    label: fields[2],
                    state: state,
                    pid: pid,
                    plistPath: fields[5],
                    programPath: fields[6]
                ))
            case "PROCESS":
                guard fields.count == 4, let pid = Int32(fields[1]) else { continue }
                processes.append(GuardProcess(pid: pid, user: fields[2], path: fields[3]))
            case "SOCKET":
                guard fields.count == 5,
                      let pid = Int32(fields[1]),
                      let local = EndpointParser.parse(fields[3]) else { continue }
                let remote = fields[4].isEmpty ? nil : EndpointParser.parse(fields[4])
                guard fields[4].isEmpty || remote != nil else { continue }
                sockets.append(GuardSocket(pid: pid, transport: fields[2], local: local, remote: remote))
            default:
                continue
            }
        }

        return GuardAudit(services: services, processes: processes, sockets: sockets)
    }
}
