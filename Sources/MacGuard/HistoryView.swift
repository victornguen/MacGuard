import SwiftUI
import MacGuardCore

struct HistoryView: View {
    @ObservedObject var model: MonitorViewModel

    var body: some View {
        Group {
            if model.history.isEmpty {
                EmptyState(
                    title: "No connection history",
                    detail: "Open and close events are stored locally for seven days."
                )
            } else {
                List(model.history, id: \.self) { event in
                    HStack(alignment: .top, spacing: 12) {
                        Text(event.kind.rawValue.capitalized)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(event.kind == .opened ? Color.green : Color.orange)
                            .frame(width: 55, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(event.connection.processName) · PID \(event.connection.id.pid)")
                                .font(.headline)
                            Text(event.connection.id.executablePath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(event.connection.id.transport) · \(event.connection.id.local.displayText) → \(optionalEndpointText(event.connection.id.remote))")
                                .font(.caption.monospaced())
                        }
                        Spacer()
                        Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
        .padding()
        .navigationTitle("History")
    }
}
