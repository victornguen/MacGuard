import AppKit
import SwiftUI

@main
struct MacGuardApp: App {
    @StateObject private var model = MonitorViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("MacGuard") {
            TabView {
                ConnectionsView(model: model)
                    .tabItem { Label("Connections", systemImage: "network") }
                TargetsView(model: model)
                    .tabItem { Label("Targets", systemImage: "scope") }
                HistoryView(model: model)
                    .tabItem { Label("History", systemImage: "clock") }
                ProtectionView(model: model)
                    .tabItem { Label("Protection", systemImage: "shield") }
            }
            .frame(minWidth: 1000, minHeight: 650)
            .onAppear { model.start() }
            .onDisappear { model.stop() }
        }
    }
}
