import SwiftUI

@main
struct IRLExportApp: App {
    @State private var app = AppModel()
    @State private var navigator = Navigator()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(navigator)
                .preferredColorScheme(.dark)
                .tint(IRLTheme.cyan)
        }
    }
}

enum Route: Hashable {
    case setup
    case library
    case settings
    case model(UUID)
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack(path: $navigator.path) {
            HomeView()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    destination(for: route)
                        .toolbar(.hidden, for: .navigationBar)
                }
        }
        .background(IRLTheme.navy.ignoresSafeArea())
        .task { await app.bootstrap() }
        .fullScreenCover(item: flowBinding) { flow in
            ScanFlowView(flow: flow)
                .environment(app)
                .environment(navigator)
                .preferredColorScheme(.dark)
                .tint(IRLTheme.cyan)
        }
        .onChange(of: scenePhase) { _, newPhase in
            app.activeFlow?.scenePhaseChanged(newPhase)
            if newPhase == .active { app.storage.refresh() }
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .setup:
            CaptureSetupView(onStarted: { navigator.remove(.setup) })
        case .library:
            LibraryView()
        case .settings:
            SettingsView()
        case .model(let id):
            ModelDetailView(projectID: id, context: .library, onDeleted: { navigator.remove(.model(id)) })
        }
    }

    private var flowBinding: Binding<ScanFlowController?> {
        Binding(
            get: { app.activeFlow },
            set: { newValue in
                if newValue == nil { app.closeFlow() }
            }
        )
    }
}

/// Handles the bottom navigation keys the same way on every screen.
@MainActor
enum IRLNavigation {
    static func handle(_ key: IRLNavKey, navigator: Navigator) {
        switch key {
        case .library: navigator.show(.library)
        case .newScan: navigator.show(.setup)
        case .settings: navigator.show(.settings)
        }
    }
}
