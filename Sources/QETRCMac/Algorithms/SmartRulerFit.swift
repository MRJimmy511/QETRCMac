import Foundation

/// Direction and train group are fixed by the caller. Each inner array is a
/// single adjacent interval. Repeated traversals cannot weight a train twice.
enum SmartRulerFit {
    enum Method: String, CaseIterable {
        case shared = "共享附加 · M2"
        case partial = "区间修正 · M3"
        case leastSquares = "非负最小二乘 · M2"
    }

    struct Observation {
        let number: String
        let seconds: Int
        let start, stop: Bool
        var trainID: UUID? = nil
        var x: Double { start ? 1 : 0 }
        var z: Double { stop ? 1 : 0 }

        /// Scheduled departure can precede physical motion, for example due
        /// to a door safety check. The fixed wait applies only after a stop.
        func removingDepartureWait(_ wait: Int) -> Self? {
            guard wait >= 0 else { return nil }
            let corrected = seconds - (start ? wait : 0)
            guard corrected > 0 else { return nil }
            return .init(number:number,seconds:corrected,start:start,stop:stop,trainID:trainID)
        }
    }

    struct Estimate {
        let runtime, start, stop: Double
        func residual(_ o: Observation) -> Double {
            Double(o.seconds) - runtime - start * o.x - stop * o.z
        }
    }

    // Profiling out each intercept is essential. A difference between two
    // sections with different gradients is not evidence for an allowance.
    struct Moments {
        var xx = 0.0, xz = 0.0, zz = 0.0, xy = 0.0, zy = 0.0
        var x = 0.0, z = 0.0, y = 0.0

        init() {}

        init(_ data: [Observation], _ weights: [Double]) {
            let sum = weights.reduce(0, +)
            for (o, w) in zip(data, weights) {
                x += w * o.x
                z += w * o.z
                y += w * Double(o.seconds)
            }
            x /= sum
            z /= sum
            y /= sum
            for (o, w) in zip(data, weights) {
                let dx = o.x - x, dz = o.z - z, dy = Double(o.seconds) - y
                xx += w * dx * dx
                zz += w * dz * dz
                xz += w * dx * dz
                xy += w * dx * dy
                zy += w * dz * dy
            }
        }

        mutating func accumulate(_ other: Self) {
            xx += other.xx
            zz += other.zz
            xz += other.xz
            xy += other.xy
            zy += other.zy
        }

        // Exact nonnegative two-variable solve including both boundary faces.
        func solve(prior: SIMD2<Double> = .zero, penalty: Double = 0) -> SIMD2<Double>? {
            let a = xx + penalty, b = zz + penalty
            let c = xy + penalty * prior.x, d = zy + penalty * prior.y
            let det = a * b - xz * xz
            guard det > 1e-10 * max(1, a * b) else { return nil }
            let u = (b * c - xz * d) / det, v = (a * d - xz * c) / det
            if u >= 0 && v >= 0 { return .init(u, v) }
            let p = max(0, c) / a, q = max(0, d) / b
            return p * c >= q * d ? .init(p, 0) : .init(0, q)
        }
    }

    private static func allowances(_ moments: [Moments], local: Bool) -> [SIMD2<Double>]? {
        let pooled = moments.reduce(into: Moments()) { $0.accumulate($1) }
        guard var center = pooled.solve() else { return nil }
        guard local else { return Array(repeating: center, count: moments.count) }
        // M3 minimizes weighted SSE + 8 * sum ||local - center||².
        // The optimum center is the arithmetic mean of the local effects.
        for _ in 0..<1000 {
            let pairs = moments.compactMap { $0.solve(prior: center, penalty: 8) }
            guard pairs.count == moments.count else { return nil }
            let next = pairs.reduce(.zero, +) / Double(pairs.count)
            if max(abs(next.x - center.x), abs(next.y - center.y)) < 1e-7 { return pairs }
            center = next
        }
        return nil
    }

    /// nil means insufficient independent information, nonphysical fit or
    /// numerical failure. A penalty must never create rank absent in the data.
    static func estimate(_ sections: [[Observation]], method: Method, cutoff: Int) -> [Estimate]? {
        guard cutoff > 0, !sections.isEmpty, sections.allSatisfy({ $0.count >= 3 }),
              sections.reduce(0, { $0 + $1.count }) >= sections.count + 3,
              sections.allSatisfy({ $0.allSatisfy { $0.seconds > 0 && $0.seconds <= Int32.max } }) else { return nil }
        var weights = sections.map { Array(repeating: 1.0, count: $0.count) }
        for _ in 0..<80 {
            let moments = zip(sections, weights).map { Moments($0, $1) }
            guard let ab = allowances(moments, local: method == .partial) else { return nil }
            var delta = 0.0
            var result: [Estimate] = []
            for i in sections.indices {
                let row = moments[i], a = ab[i].x, b = ab[i].y
                let estimate = Estimate(runtime: row.y - a * row.x - b * row.z, start: a, stop: b)
                result.append(estimate)
                for j in sections[i].indices {
                    let residual = abs(estimate.residual(sections[i][j]))
                    let w = residual <= Double(cutoff) ? 1 : Double(cutoff) / residual
                    delta = max(delta, abs(w - weights[i][j]))
                    weights[i][j] = w
                }
            }
            if method == .leastSquares || delta < 1e-7 {
                guard result.allSatisfy({ $0.runtime >= 1 && $0.runtime + $0.start + $0.stop <= Double(Int32.max) }) else { return nil }
                return result
            }
        }
        return nil
    }
}
