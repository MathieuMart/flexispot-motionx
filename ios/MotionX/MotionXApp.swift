import SwiftUI

@main
struct MotionXApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background: model.wentToBackground()
            default: break
            }
        }
        .backgroundTask(.appRefresh(AppModel.refreshTaskId)) {
            await AppModel.shared.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @State private var splash = true

    var body: some View {
        ZStack {
            TabView {
                LiveView()
                    .tabItem { Label("Live", systemImage: "figure.walk") }
                HistoryView()
                    .tabItem { Label("History", systemImage: "calendar") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            // The global accent colour of the asset catalog was not applied (the app showed system blue):
            // set it explicitly so the app wears the green of its icon and of the web dashboard.
            .tint(Color("AccentColor"))

            if splash {
                SplashView { withAnimation(.easeOut(duration: 0.35)) { splash = false } }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
    }
}
