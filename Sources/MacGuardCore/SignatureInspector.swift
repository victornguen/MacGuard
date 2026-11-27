import Foundation

public enum SignatureStatus: String, Codable, Sendable {
    case valid
    case invalid
    case unsigned
    case unknown
}

public struct SignatureInfo: Equatable, Sendable {
    public let status: SignatureStatus
    public let authority: String?

    public init(status: SignatureStatus, authority: String?) {
        self.status = status
        self.authority = authority
    }
}

public actor SignatureInspector {
    private let runner: any CommandRunning
    private var cache: [String: SignatureInfo] = [:]

    public init(runner: any CommandRunning) {
        self.runner = runner
    }

    public func inspect(path: String) async -> SignatureInfo {
        if let cached = cache[path] {
            return cached
        }

        let info = await performInspection(path: path)
        cache[path] = info
        return info
    }

    private func performInspection(path: String) async -> SignatureInfo {
        let verification: CommandOutput
        do {
            verification = try await runner.run(Command(
                path: "/usr/bin/codesign",
                arguments: ["--verify", "--strict", "--verbose=4", path],
                timeout: 10
            ))
        } catch {
            return SignatureInfo(status: .unknown, authority: nil)
        }

        let verificationText = String(decoding: verification.stdout + verification.stderr, as: UTF8.self).lowercased()
        guard verification.status == 0 else {
            let status: SignatureStatus = verificationText.contains("not signed") ? .unsigned : .invalid
            return SignatureInfo(status: status, authority: nil)
        }

        do {
            let details = try await runner.run(Command(
                path: "/usr/bin/codesign",
                arguments: ["-dv", "--verbose=4", path],
                timeout: 10
            ))
            let text = String(decoding: details.stdout + details.stderr, as: UTF8.self)
            let authority = text.split(separator: "\n").first { $0.hasPrefix("Authority=") }
                .map { String($0.dropFirst("Authority=".count)) }
            return SignatureInfo(status: .valid, authority: authority)
        } catch {
            return SignatureInfo(status: .valid, authority: nil)
        }
    }
}
