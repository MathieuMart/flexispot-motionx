import Foundation
import HealthKit
import Observation

/// Indoor walking workout on the watch, for two things: reading the heart rate continuously
/// and keeping the app running wrist down (live data keeps coming, the screen stays on MotionX).
/// The workout is discarded at the end: the iPhone already saves the session to Health from the
/// server's data (distance, steps, calories), so saving it here would make a duplicate.
@MainActor @Observable
final class WorkoutManager: NSObject {
    private(set) var running = false
    private(set) var heartRate: Int?
    private(set) var error: String?

    /// Called on every new heart-rate sample (sample timestamp, bpm) so it can be streamed to the server.
    @ObservationIgnored var onHeartRateSample: ((Date, Int) -> Void)?

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Waiting for the Health permission: a second start must not create another workout.
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var lastSampleDate: Date?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func start() async {
        guard isAvailable, session == nil, !starting else { return }
        starting = true
        defer { starting = false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()],
                                                 read: [HKQuantityType(.heartRate)])
            let config = HKWorkoutConfiguration()
            config.activityType = .walking
            config.locationType = .indoor

            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder

            let start = Date()
            lastSampleDate = nil
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            running = true
            error = nil
        } catch {
            self.error = error.localizedDescription
            session = nil
            builder = nil
            running = false
        }
    }

    func stop() async {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        session.end()
        try? await builder.endCollection(at: .now)
        builder.discardWorkout()
        running = false
        heartRate = nil
        lastSampleDate = nil
    }

    fileprivate func received(heartRate bpm: Int, at date: Date) {
        heartRate = bpm
        if let prev = lastSampleDate, date <= prev { return }
        lastSampleDate = date
        onHeartRateSample?(date, bpm)
    }

    fileprivate func ended(error message: String?) {
        builder?.discardWorkout()
        session = nil
        builder = nil
        running = false
        heartRate = nil
        lastSampleDate = nil
        if let message { error = message }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let stats = workoutBuilder.statistics(for: type),
              let quantity = stats.mostRecentQuantity() else { return }
        let bpm = Int(quantity.doubleValue(for: .count().unitDivided(by: .minute())).rounded())
        let date = stats.mostRecentQuantityDateInterval()?.end ?? Date()
        Task { @MainActor in self.received(heartRate: bpm, at: date) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        // Ended from outside the app (e.g. from the system workout controls).
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in
            if self.session === workoutSession { self.ended(error: nil) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.ended(error: message) }
    }
}
