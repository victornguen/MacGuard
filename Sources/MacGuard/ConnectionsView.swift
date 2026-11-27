import SwiftUI
import MacGuardCore

struct ConnectionsView: View {
    @ObservedObject var model: MonitorViewModel
    @State private var searchText = ""
    @State private var targetsOnly = false
    @State private var signatureIssuesOnly = false

    private var filteredConnections: [ConnectionSnapshot] {
        model.connections.filter { connection in
            if targetsOnly && !TargetMatcher.isTarget(executablePath: connection.id.executablePath)
                && !TargetMatcher.isTarget(executablePath: connection.processName) {
                return false
            }
            if signatureIssuesOnly && model.signatures[connection.id.executablePath]?.status == .valid {
                return false
            }
            guard !searchText.isEmpty else { return true }
            let haystack = [
                connection.processName,
                connection.id.executablePath,
                connection.id.remote?.host ?? "",
                connection.id.remote?.port.map(String.init) ?? ""
            ].joined(separator: " ").lowercased()
            return haystack.contains(searchText.lowercased())
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Search processes, paths, destinations", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                Toggle("Targets only", isOn: $targetsOnly)
                Toggle("Signature issues", isOn: $signatureIssuesOnly)
            }

            if model.isStale, let errorMessage = model.errorMessage {
                WarningBanner(text: "\(model.statusText): \(errorMessage)")
            }
            if let storageWarning = model.storageWarning {
                WarningBanner(text: storageWarning)
            }

            if filteredConnections.isEmpty {
                EmptyState(
                    title: "No matching connections",
                    detail: "Connections appear after a process opens a TCP or UDP socket."
                )
            } else {
                List(filteredConnections, id: \.id) { connection in
                    ConnectionRow(
                        connection: connection,
                        signature: model.signatures[connection.id.executablePath]
                    )
                }
                .listStyle(.inset)
            }
        }
        .padding()
        .navigationTitle("Connections")
    }
}

private struct ConnectionRow: View {
    let connection: ConnectionSnapshot
    let signature: SignatureInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(connection.processName).font(.headline)
                SignatureBadge(info: signature)
                Text(connection.id.transport)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("PID \(connection.id.pid), fd \(connection.id.fd)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Text(connection.id.executablePath.isEmpty ? "Executable path unknown" : connection.id.executablePath)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack {
                Text(connection.id.local.displayText)
                Image(systemName: "arrow.right")
                Text(optionalEndpointText(connection.id.remote))
            }
            .font(.callout.monospaced())
            HStack {
                Text(connection.state ?? "State unknown")
                Spacer()
                Text("Last seen \(connection.lastSeen.formatted(date: .omitted, time: .standard))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 5)
    }
}
