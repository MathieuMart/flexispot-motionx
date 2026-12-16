import Foundation

/// Exact copy of the formulas in server.js (strideMeters, kcalPerMin, compute),
/// to estimate steps and active calories during the ongoing session.
enum Estimator {
    static let deskKcalFactor = 0.9

    static func strideMeters(_ kmh: Double, _ p: Profile) -> Double {
        let base = p.heightCm * 0.00414
        let factor = min(1.15, max(0.45, sqrt(kmh / 5)))
        return base * factor / (p.stepFactor ?? 1)
    }

    /// Active (net) energy expenditure in kcal/min: Looney et al. (2019, MSSE) level-walking
    /// metabolic rate minus 1 MET resting (≈ 1.22 W/kg), reduced by 10% in desk mode.
    static func kcalPerMin(_ kmh: Double, _ p: Profile) -> Double {
        guard kmh > 0 else { return 0 }
        let s = kmh / 3.6
        let grossWkg = 1.44 + 1.94 * s + 0.24 * s * s * s
        let netWkg = max(0, grossWkg - 1.22)
        return netWkg * p.weightKg * (60.0 / 4184.0) * (p.isDeskMode ? deskKcalFactor : 1)
    }

    /// Prefers the server's live estimate (which recovers missed packets and restarts),
    /// falling back to local integration on older servers.
    static func liveValues(live: LiveState, points: [TracePoint], profile: Profile) -> (steps: Int, kcal: Int) {
        if let est = live.est {
            return (est.steps, Int(est.kcal.rounded()))
        }
        let c = compute(points, endMs: live.sessionMs, profile: profile)
        return (c.steps, c.kcal)
    }

    static func compute(_ ev: [TracePoint], endMs: Int, profile p: Profile) -> Computed {
        var dist = 0.0, steps = 0.0, kcal = 0.0, walkMs = 0.0
        for (i, e) in ev.enumerated() {
            let tNext = i + 1 < ev.count ? ev[i + 1].ms : max(endMs, e.ms)
            let dt = Double(max(0, tNext - e.ms)) / 1000
            let kmh = e.kmh
            if kmh > 0 && dt > 0 {
                let d = kmh / 3.6 * dt
                dist += d
                walkMs += dt * 1000
                steps += d / strideMeters(kmh, p)
                kcal += kcalPerMin(kmh, p) * dt / 60
            }
        }
        return Computed(distanceM: (dist * 10).rounded() / 10, walkS: Int((walkMs / 1000).rounded()),
                        steps: Int(steps.rounded()), kcal: Int(kcal.rounded()))
    }
}
