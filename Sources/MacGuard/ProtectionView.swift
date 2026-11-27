import AppKit
import SwiftUI

struct ProtectionView: View {
    @ObservedObject var model: MonitorViewModel
    @State private var luluError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GroupBox("Status") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.statusText)
                        Text("\(model.targets.services.count) target services · \(model.targets.processes.count) target processes")
                            .foregroundStyle(.secondary)
                        if let auditWarning = model.auditWarning {
                            WarningBanner(text: auditWarning)
                        }
                        Button("Refresh now") {
                            Task { await model.refresh() }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }

                GroupBox("Per-app network blocking") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("LuLu performs outgoing blocking. Add explicit block rules for every observed Assist, remote-management, and hubd executable; do not rely on trust granted to previously installed software.")
                        Button("Open LuLu") {
                            let opened = NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/LuLu.app"))
                            luluError = opened ? nil : "LuLu is not installed or cannot be opened"
                        }
                        Text("Install: brew install --cask lulu")
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Text("Approve its System Extension and Network Filter in System Settings when macOS asks.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let luluError {
                            WarningBanner(text: luluError)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }

                GroupBox("Guard service") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Run this command yourself in Terminal and enter your administrator password when macOS asks:")
                        Text("sudo /Users/nguen.victor/projects/macos-guard/Guard/install.sh")
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Text("Verify: /usr/local/libexec/macos-guard/macos-guard.sh verify")
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Text("The installer contains only explicit targets. It does not remove MDM or vendor files, and MDM may restore components later.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }

                GroupBox("Guard audit") {
                    ScrollView(.vertical) {
                        Text(model.auditText.isEmpty ? "No audit output yet" : model.auditText)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                    }
                    .frame(minHeight: 120, maxHeight: 240)
                }
            }
            .padding()
        }
        .navigationTitle("Protection")
    }
}
