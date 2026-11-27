import SwiftUI
import MacGuardCore

extension Endpoint {
    var displayText: String {
        let formattedHost = host.contains(":") && host != "*" ? "[\(host)]" : host
        return port.map { "\(formattedHost):\($0)" } ?? formattedHost
    }
}

func optionalEndpointText(_ endpoint: Endpoint?) -> String {
    endpoint?.displayText ?? "—"
}

struct SignatureBadge: View {
    let info: SignatureInfo?

    private var text: String {
        info?.status.rawValue ?? SignatureStatus.unknown.rawValue
    }

    private var color: Color {
        switch info?.status {
        case .valid: .green
        case .invalid: .red
        case .unsigned: .orange
        case .unknown, nil: .secondary
        }
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
            .foregroundStyle(color)
    }
}

struct WarningBanner: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct EmptyState: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.shield")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}
