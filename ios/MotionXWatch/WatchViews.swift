import SwiftUI

// MARK: - Live

/// Page 1: what you glance at while walking.
struct LivePage: View {
    @Environment(WatchModel.self) private var model
    let now: Date

    var body: some View {
        let live = model.live.live
        let stale = live?.isStale(now: now) ?? true
        let showSpeed = (live?.signal ?? false) && !stale
        let speed = showSpeed ? live?.speedKmh ?? 0 : 0
        let inSession = (live?.inSession ?? false) && !stale

        VStack(spacing: 6) {
            HStack {
                StatusDot(text: status(live: live, stale: stale).0, color: status(live: live, stale: stale).1)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            if model.workout.running {
                // During a session the treadmill console already shows the speed: heart rate takes the center.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                        .symbolEffect(.pulse, isActive: model.workout.heartRate != nil)
                    Text(model.workout.heartRate.map(String.init) ?? "--")
                        .font(.system(size: 60, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: Double(model.workout.heartRate ?? 0)))
                        .animation(.snappy, value: model.workout.heartRate)
                        .minimumScaleFactor(0.6)
                    Text("bpm").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(showSpeed ? Fmt.speed(speed) : "–")
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(speed > 0 ? Color.accentColor : .primary)
                        .contentTransition(.numericText(value: speed))
                        .animation(.snappy, value: speed)
                    Text("km/h").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(showSpeed ? Fmt.speed(speed) : "–")
                        .font(.system(size: 60, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(speed > 0 ? Color.accentColor : .primary)
                        .contentTransition(.numericText(value: speed))
                        .animation(.snappy, value: speed)
                        .minimumScaleFactor(0.6)
                    Text("km/h").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            HStack {
                SmallStat(value: inSession ? Fmt.hms(live?.walkS ?? 0) : "–", systemImage: "figure.walk", tint: .green)
                Spacer(minLength: 4)
                let d = Fmt.distanceParts(inSession ? live?.distanceM ?? 0 : 0)
                SmallStat(value: inSession ? d.0 : "–", unit: inSession ? d.1 : nil,
                          systemImage: "point.topleft.down.to.point.bottomright.curvepath", tint: .blue)
            }
        }
        .padding(.horizontal, 4)
        .navigationTitle("MotionX")
    }

    private func status(live: LiveState?, stale: Bool) -> (String, Color) {
        if case .failed = model.live.connection { return ("Server unreachable", .red) }
        guard let live else { return (model.live.connection == .connecting ? "Connecting…" : "No data", .gray) }
        if stale { return ("Offline", .orange) }
        return (live.stateLabel, live.isActive ? .green : .gray)
    }
}

// MARK: - Session

/// Page 2: details of the session in progress, and the workout (heart rate) control.
struct SessionPage: View {
    @Environment(WatchModel.self) private var model
    let now: Date

    var body: some View {
        let live = model.live.live
        let inSession = (live?.inSession ?? false) && !(live?.isStale(now: now) ?? true)
        let est = inSession && live != nil
            ? Estimator.liveValues(live: live!, points: model.live.points, profile: model.history.profile)
            : nil
        let speed = live?.speedKmh ?? 0

        ScrollView {
            VStack(spacing: 8) {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Tile(title: "Steps ≈", value: est.map { Fmt.int($0.steps) } ?? "–", systemImage: "shoeprints.fill", tint: .orange)
                        Tile(title: "kcal ≈", value: est.map { Fmt.int($0.kcal) } ?? "–", systemImage: "flame.fill", tint: .red)
                    }
                    GridRow {
                        Tile(title: "Pace /km", value: inSession && speed > 0 ? Fmt.hms(3600 / speed) : "–", systemImage: "speedometer", tint: .purple)
                        Tile(title: "Duration", value: inSession ? Fmt.hms(live?.elapsedS ?? 0) : "–", systemImage: "stopwatch", tint: .secondary)
                    }
                }

                WorkoutButton()
            }
        }
        .navigationTitle(inSession ? "Session" : "No session")
    }
}

struct WorkoutButton: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let running = model.workout.running
        VStack(spacing: 4) {
            Button {
                Task { await model.toggleWorkout() }
            } label: {
                Label(running ? "Stop heart rate" : "Heart rate", systemImage: running ? "stop.fill" : "heart.fill")
            }
            .tint(running ? .red : .pink)

            if let error = model.workout.error {
                Text(error).font(.caption2).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
    }
}

// MARK: - Today

/// Page 3: finished sessions of the day + the one in progress.
struct TodayPage: View {
    @Environment(WatchModel.self) private var model
    let now: Date

    var body: some View {
        let t = model.history.today
        let live = model.live.live
        let inSession = (live?.inSession ?? false) && !(live?.isStale(now: now) ?? true)
        var dist = t.distanceM, walk = t.walkS, steps = t.steps
        if inSession, let live {
            let est = Estimator.liveValues(live: live, points: model.live.points, profile: model.history.profile)
            dist += live.distanceM; walk += live.walkS; steps += est.steps
        }
        let d = Fmt.distanceParts(dist)
        let sessionCount = t.count + (inSession && live?.carry == nil ? 1 : 0)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(d.0).font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.blue)
                    .minimumScaleFactor(0.6)
                Text(d.1).font(.footnote).foregroundStyle(.secondary)
            }
            SmallStat(value: Fmt.int(steps), unit: "steps", systemImage: "shoeprints.fill", tint: .orange)
            SmallStat(value: Fmt.duration(walk), unit: "walking", systemImage: "clock", tint: .green)
            SmallStat(value: "\(sessionCount)", unit: sessionCount > 1 ? "sessions" : "session",
                      systemImage: "list.bullet", tint: .secondary)
            if let error = model.history.error, !model.history.loadedOnce || t.count == 0 {
                Text(error).font(.caption2).foregroundStyle(.orange).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 4)
        .navigationTitle("Today")
    }
}

// MARK: - Settings

struct WatchSettingsView: View {
    @Environment(WatchModel.self) private var model
    @State private var address = ""

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.10:3000", text: $address)
                        .textContentType(.URL)
                        .onSubmit { model.setServer(address) }
                } header: {
                    Text("Server")
                } footer: {
                    Text("Sent by the iPhone app when you save it in its Settings tab.")
                }

                Section {
                    Toggle("Hands on desk", isOn: Binding(
                        get: { model.history.profile.isDeskMode },
                        set: { value in Task { await model.setDeskMode(value) } }
                    ))
                    .disabled(model.api == nil)
                    Toggle("Heart rate during sessions", isOn: $model.autoWorkout)
                } footer: {
                    Text("Hands on desk reduces active calories by ~10%. Heart rate starts a workout during sessions (not saved to Health to avoid duplicates).")
                }

                Section("Status") {
                    LabeledContent("Server", value: connectionText)
                    LabeledContent("Workout", value: model.workout.running ? "Running" : "Off")
                }
            }
            .navigationTitle("Settings")
        }
        .onAppear { address = model.serverURL }
    }

    private var connectionText: String {
        switch model.live.connection {
        case .idle: return "—"
        case .connecting: return "Connecting…"
        case .streaming, .polling: return "Connected"
        case .failed: return "Unreachable"
        }
    }
}

struct NoServerView: View {
    @Binding var showSettings: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "iphone.and.arrow.forward")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text("Open MotionX on your iPhone and save the server address in Settings.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                Button("Enter it here") { showSettings = true }
            }
        }
        .navigationTitle("MotionX")
    }
}

// MARK: - Components

struct StatusDot: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct SmallStat: View {
    let value: String
    var unit: String? = nil
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: systemImage).font(.caption2).foregroundStyle(tint)
            Text(value).font(.body.weight(.semibold).monospacedDigit())
            if let unit { Text(unit).font(.caption2).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

struct Tile: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
