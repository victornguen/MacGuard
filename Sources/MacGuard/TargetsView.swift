import SwiftUI
import MacGuardCore

struct TargetsView: View {
    @ObservedObject var model: MonitorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let auditWarning = model.auditWarning {
                WarningBanner(text: auditWarning)
            }

            if model.targets.services.isEmpty && model.targets.processes.isEmpty && model.targets.sockets.isEmpty {
                EmptyState(
                    title: "No target activity",
                    detail: "The exact Assist, remote-management, and hubd targets are not currently observed."
                )
            } else {
                List {
                    if !model.targets.services.isEmpty {
                        Section("Launch services") {
                            ForEach(model.targets.services, id: \.self) { service in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(service.label).font(.headline)
                                    Text("\(service.domain) · \(service.state.rawValue) · PID \(service.pid)")
                                    Text(service.programPath).font(.caption)
                                    Text(service.plistPath).font(.caption).foregroundStyle(.secondary)
                                }
                                .textSelection(.enabled)
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if !model.targets.processes.isEmpty {
                        Section("Processes") {
                            ForEach(model.targets.processes, id: \.self) { process in
                                LabeledContent("PID \(process.pid) · \(process.user)", value: process.path)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if !model.targets.sockets.isEmpty {
                        Section("Sockets") {
                            ForEach(model.targets.sockets, id: \.self) { socket in
                                LabeledContent(
                                    "PID \(socket.pid) · \(socket.transport)",
                                    value: "\(socket.local.displayText) → \(optionalEndpointText(socket.remote))"
                                )
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding()
        .navigationTitle("Targets")
    }
}
