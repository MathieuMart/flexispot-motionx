import Foundation
import Observation
import WatchConnectivity

@MainActor @Observable
final class WatchModel: NSObject {
    static let shared = WatchModel()

    let live = LiveStore()
    let history = SessionsStore()
    let workout = WorkoutManager()

    /// Sent by the iPhone app (Settings tab), or typed in the watch settings.
    private(set) var serverURL: String = UserDefaults.standard.string(forKey: "serverURL") ?? ""

    /// Starts a workout during each treadmill session: heart rate, and the app stays on screen wrist down.
    var autoWorkout: Bool = UserDefaults.standard.object(forKey: "autoWorkout") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoWorkout, forKey: "autoWorkout")
            if !autoWorkout { Task { await workout.stop() } } else { checkWorkout() }
        }
    }

    var api: APIClient? { APIClient(urlString: serverURL) }

    @ObservationIgnored private var isActive = false
    /// Last moment a treadmill session was seen in progress (ends the workout after a grace period).
    @ObservationIgnored private var lastInSession: Date?
    @ObservationIgnored private var historyRefresh: Task<Void, Never>?
    /// Session whose workout was stopped by hand: not restarted automatically.
    @ObservationIgnored private var dismissedSessionId: Int?
    /// Buffered HR samples waiting to be sent to POST /api/hr (survives transient Wi-Fi hiccups).
    @ObservationIgnored private var pendingHR: [HRSample] = []
    @ObservationIgnored private var lastHRFlush = Date.distantPast
    @ObservationIgnored private var flushingHR = false

    private override init() {
        super.init()
        live.pollInterval = .seconds(2)
        live.onUpdate = { [weak self] in self?.checkWorkout() }
        live.onSessionEvent = { [weak self] _ in self?.sessionEnded() }
        workout.onHeartRateSample = { [weak self] date, bpm in self?.recordHR(date: date, bpm: bpm) }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        // The polling stops when the server is unreachable: still end a forgotten workout.
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(15))
                self?.checkWorkout()
            }
        }
    }

    func setServer(_ url: String) {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard url != serverURL else { return }
        serverURL = url
        UserDefaults.standard.set(url, forKey: "serverURL")
        live.stop()
        if isActive || workout.running { live.start(api: api) }
        Task { await history.refresh(api: api) }
    }

    func setDeskMode(_ enabled: Bool) async {
        await history.setDeskMode(enabled, api: api)
    }

    // MARK: lifecycle

    func becameActive() {
        isActive = true
        live.start(api: api)
        askPhoneIfNeeded()
        Task { await history.refresh(api: api) }
    }

    func wentToBackground() {
        isActive = false
        if !pendingHR.isEmpty { Task { await flushHR() } }
        // During a workout the app keeps running: keep the data coming for the wrist-raise and Always On.
        if !workout.running { live.stop() }
    }

    // MARK: heart rate upload

    private func recordHR(date: Date, bpm: Int) {
        guard (30...240).contains(bpm) else { return }
        let ts = Int(date.timeIntervalSince1970)
        if let last = pendingHR.last, last.ts == ts {
            pendingHR[pendingHR.count - 1] = HRSample(ts: ts, bpm: bpm)
        } else {
            pendingHR.append(HRSample(ts: ts, bpm: bpm))
            if pendingHR.count > 2500 { pendingHR.removeFirst(pendingHR.count - 2500) }
        }
        if !flushingHR && Date.now.timeIntervalSince(lastHRFlush) >= 5 {
            Task { await self.flushHR() }
        }
    }

    private func flushHR() async {
        guard !flushingHR, !pendingHR.isEmpty, let api else { return }
        flushingHR = true
        defer { flushingHR = false }
        let batch = pendingHR
        do {
            _ = try await api.postHeartRate(batch)
            if let lastTs = batch.last?.ts { pendingHR.removeAll { $0.ts <= lastTs } }
            lastHRFlush = .now
        } catch {
            // Keep pendingHR buffered; retried on the next sample or workout stop.
        }
    }

    // MARK: workout

    var inSession: Bool {
        guard let l = live.live else { return false }
        return l.inSession && !l.isStale()
    }

    private func checkWorkout() {
        if inSession { lastInSession = .now }
        if workout.running {
            // A short gap (e.g. a missed packet) does not end the workout.
            let gone = lastInSession.map { Date.now.timeIntervalSince($0) > 20 } ?? true
            if gone || !autoWorkout {
                Task {
                    await workout.stop()
                    await flushHR()
                    if !isActive { live.stop() }
                }
            }
        } else if autoWorkout && inSession && isActive && workout.isAvailable && workout.error == nil,
                  live.live?.sessionId != dismissedSessionId {
            // A workout can only start with the app on screen.
            Task { await workout.start() }
        }
    }

    func toggleWorkout() async {
        if workout.running {
            if inSession { dismissedSessionId = live.live?.sessionId }
            await workout.stop()
            await flushHR()
        } else {
            dismissedSessionId = nil
            lastInSession = .now
            await workout.start()
        }
    }

    /// Launched by the iPhone at the start of a treadmill session: starts the heart-rate workout,
    /// even with the app in the background (a workout may start there when the system hands it over).
    func startFromPhone() {
        guard autoWorkout, !workout.running else { return }
        dismissedSessionId = nil
        lastInSession = .now
        live.start(api: api)
        Task { await workout.start() }
    }

    /// The finished session reaches the server a few seconds after the ESP32 stops.
    private func sessionEnded() {
        Task { await flushHR() }
        historyRefresh?.cancel()
        historyRefresh = Task { [weak self] in
            for delay in [4, 20] {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled else { return }
                await self.history.refresh(api: self.api)
            }
        }
    }

    // MARK: iPhone

    private func askPhoneIfNeeded() {
        let session = WCSession.default
        guard serverURL.isEmpty, session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(["get": "serverURL"], replyHandler: { reply in
            guard let url = reply["serverURL"] as? String, !url.isEmpty else { return }
            Task { @MainActor in WatchModel.shared.setServer(url) }
        }, errorHandler: nil)
    }

    fileprivate func received(context: [String: Any]) {
        if let url = context["serverURL"] as? String, !url.isEmpty { setServer(url) }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in
            self.received(context: context)
            self.askPhoneIfNeeded()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let url = context["serverURL"] as? String
        Task { @MainActor in self.received(context: url.map { ["serverURL": $0] } ?? [:]) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.askPhoneIfNeeded() }
    }
}
