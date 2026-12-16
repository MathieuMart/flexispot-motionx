import SwiftUI

/// Picks up where the launch screen leaves off (same background, same logo at the same place), lets the
/// "live" dot pulse once like on the web dashboard and shows the name, then hands over to the app.
struct SplashView: View {
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var showName = false

    /// Size of LaunchLogo, and position of the dot in it (see the icon drawing: 812 × 318 out of 1024).
    private let logo: CGFloat = 120
    private let dot = CGPoint(x: 812.0 / 1024, y: 318.0 / 1024)

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            Image("LaunchLogo")
                .overlay(alignment: .topLeading) {
                    Circle()
                        .stroke(Color("AccentColor"), lineWidth: 2)
                        .frame(width: 15, height: 15)
                        .scaleEffect(pulse ? 3.2 : 1)
                        .opacity(pulse ? 0 : 0.9)
                        .position(x: logo * dot.x, y: logo * dot.y)
                        .opacity(reduceMotion ? 0 : 1)
                }
                .overlay(alignment: .bottom) {
                    Text("MotionX")
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .fixedSize()
                        .offset(y: showName ? 46 : (reduceMotion ? 46 : 54))
                        .opacity(showName ? 1 : 0)
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("MotionX")
        .task {
            withAnimation(.easeOut(duration: 0.35)) { showName = true }
            if !reduceMotion { withAnimation(.easeOut(duration: 0.9)) { pulse = true } }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 600 : 1000))
            onFinish()
        }
    }
}
