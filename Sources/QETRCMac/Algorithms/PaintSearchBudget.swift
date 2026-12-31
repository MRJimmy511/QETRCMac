import Foundation

/// One monotonic clock across model construction, native calls and independent checks.
struct PaintSearchBudget {
    let start: ContinuousClock.Instant
    let seconds: Double
    private(set) var reference: Int64?
    private(set) var patienceEnd: ContinuousClock.Instant?

    init(seconds: Double?, start: ContinuousClock.Instant = .now) {
        self.seconds = seconds ?? .infinity
        self.start = start
    }

    static func parseMinutes(_ input: String) -> Double? {
        guard let m = Double(input.trimmingCharacters(in: .whitespacesAndNewlines)),
              m > 0, (m * 60).isFinite else { return nil }
        return m * 60
    }

    func remaining(at now: ContinuousClock.Instant = .now) -> Double {
        func elapsed(_ d: Duration) -> Double {
            let c = d.components
            return Double(c.seconds) + Double(c.attoseconds) / 1e18
        }
        let total = seconds - elapsed(start.duration(to: now))
        return max(0, min(total, patienceEnd.map { elapsed(now.duration(to: $0)) } ?? .infinity))
    }

    // Only verified primary costs count. Small improvements accumulate against
    // the last significant improvement, never against the last callback.
    mutating func verified(_ cost: Int64, constraints: Int, at now: ContinuousClock.Instant = .now) {
        if let reference, reference - cost < max(1, (reference - 1) / 100 + 1) { return }
        reference = cost
        let scale = 30 + Double(constraints) / 3000
        let window = max(30, min(scale, seconds * 0.35))
        patienceEnd = now.advanced(by: .seconds(window))
    }

    static func reachedGap(cost: Int64, globalLowerBound: Int64?) -> Bool {
        guard let bound = globalLowerBound, bound >= 0, bound <= cost else { return false }
        return cost - bound <= cost / 20
    }
}
