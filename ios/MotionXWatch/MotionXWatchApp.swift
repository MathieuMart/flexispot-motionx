import HealthKit
import SwiftUI
import WatchKit

/// The iPhone app launches the watch app when a treadmill session starts (HKHealthStore.startWatchApp),
/// so the heart rate is measured even if MotionX was not open on the watch.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in WatchModel.shared.startFromPhone() }
    }
}

@main
struct MotionXWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = WatchModel.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .tint(Color("AccentColor"))
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background: model.wentToBackground()
            default: break
            }
        }
    }
}

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if model.api == nil {
                    NoServerView(showSettings: $showSettings)
                } else {
                    // Refreshes every second to detect a silent ESP32 (once a minute in Always On).
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        TabView {
                            LivePage(now: ctx.date)
                            SessionPage(now: ctx.date)
                            TodayPage(now: ctx.date)
                        }
                        .tabViewStyle(.verticalPage)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape").foregroundStyle(.white)
                    }
                }
            }
            .sheet(isPresented: $showSettings) { WatchSettingsView() }
        }
    }
}
