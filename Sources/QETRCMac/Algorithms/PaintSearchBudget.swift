import Foundation

/// One monotonic clock across model construction, native calls and independent checks.
struct PaintSearchBudget {
    let start: ContinuousClock.Instant
    var progress: PaintProgress?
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
        if progress?.shouldStop == true { return 0 }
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

/// Per-search control only. The worker owns the best audited timetable.
final class PaintProgress: @unchecked Sendable {
    let start = ContinuousClock.now
    private let lock = NSLock()
    private var stopped = false
    private var end: ContinuousClock.Instant?
    private var count = 0
    var verifiedCount: Int { lock.withLock { count } }
    var shouldStop: Bool { lock.withLock { stopped } }
    func stop() { lock.withLock { stopped = true } }
    func finish() { lock.withLock { if end == nil { end = .now } } }
    func recordVerified() { lock.withLock { count += 1 } }
    var summary: String {
        lock.withLock {
            let elapsed = start.duration(to: end ?? .now).components.seconds
            return "已找到可行方案 \(count) 个 · 已用时 " + String(format:"%02lld:%02lld",elapsed/60,elapsed%60)
        }
    }
}
