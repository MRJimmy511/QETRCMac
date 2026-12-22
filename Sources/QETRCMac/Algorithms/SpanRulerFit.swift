import Foundation

/// Cumulative pure running time p on the directed line.
/// Each timed leg measures p[to] - p[from] + start*x + stop*z.
/// Intermediate stops must be confirmed passes. Never apportion a span by distance.
enum SpanRulerFit {
    typealias Observation = SmartRulerFit.Observation
    struct Leg {
        let from, to: Int
        let observation: Observation
    }
    struct Result {
        let intervals: [Int: SmartRulerFit.Estimate]
        let used: [Leg]
    }

    /// Graph Laplacian with one reference station per connected component.
    /// Eliminate all three RHS together (start flag, stop flag, elapsed time).
    /// Banded LDLᵀ avoids a dense observation-by-station matrix.
    private static func project(_ legs: [Leg], _ weights: [Double], _ component: [Int],
                                _ width: Int) -> [SIMD3<Double>]? {
        let n = component.count, stride = width + 1
        var m = [Double](repeating: 0, count: n * stride)
        var rhs = [SIMD3<Double>](repeating: .zero, count: n)
        for (leg,w) in zip(legs, weights) {
            let i = leg.from, j = leg.to, o = leg.observation
            let v = SIMD3(o.x,o.z,Double(o.seconds)) * w
            m[i*stride] += w
            m[j*stride] += w
            m[i*stride+j-i] -= w
            rhs[i] -= v
            rhs[j] += v
        }
        for i in 0..<n {
            let base = i * stride, end = min(n,i+stride)
            if component[i] == i {
                rhs[i] = .zero
                continue
            }
            let pivot = m[base]
            guard pivot > 1e-10 else { return nil }
            for j in (i+1)..<end where m[base+j-i] != 0 {
                let factor = m[base+j-i] / pivot
                rhs[j] -= factor * rhs[i]
                for k in j..<end { m[j*stride+k-j] -= factor * m[base+k-i] }
            }
        }
        for i in (0..<n).reversed() where component[i] != i {
            for j in (i+1)..<min(n,i+stride) {
                rhs[i] -= m[i*stride+j-i] * rhs[j]
            }
            rhs[i] /= m[i*stride]
        }
        return rhs
    }

    static func estimate(_ legs: [Leg], stations: Int, cutoff: Int) -> Result? {
        guard stations >= 2, cutoff > 0, legs.allSatisfy({
            $0.from >= 0 && $0.from < $0.to && $0.to < stations &&
            $0.observation.seconds > 0 && $0.observation.seconds <= Int32.max
        }) else { return nil }
        // A lone bridge across many trains cannot identify a reliable split.
        var support = [Range<Int>: Set<UUID>]()
        let unique = legs.filter { leg in
            guard let id = leg.observation.trainID else { return false }
            return support[leg.from..<leg.to,default: []].insert(id).inserted
        }
        let data = unique.filter { (support[$0.from..<$0.to]?.count ?? 0) >= 3 }
        guard let width = data.map({ $0.to-$0.from }).max(), width > 1,
              stations <= 2_000_000 / (1+width) else { return nil }
        var neighbors = Array(repeating:Set<Int>(),count:stations)
        for leg in data {
            neighbors[leg.from].insert(leg.to)
            neighbors[leg.to].insert(leg.from)
        }
        var component = Array(repeating:-1,count:stations)
        for i in 0..<stations where component[i] == -1 {
            component[i] = i
            var stack = [i]
            while let j = stack.popLast() {
                for k in neighbors[j] where component[k] == -1 {
                    component[k] = i
                    stack.append(k)
                }
            }
        }
        let independent = component.indices.filter { component[$0] != $0 }.count
        guard data.count >= independent+3 else { return nil }
        let base = data.map { 1 / Double($0.to-$0.from) }
        var weights = base
        for _ in 0..<200 {
            guard let projection = project(data, weights, component, width) else { return nil }
            var moments = SmartRulerFit.Moments()
            var projected = [SIMD3<Double>]()
            for (leg,w) in zip(data,weights) {
                let o = leg.observation
                let r = SIMD3(o.x,o.z,Double(o.seconds)) - (projection[leg.to]-projection[leg.from])
                projected.append(r)
                moments.xx += w*r.x*r.x
                moments.xz += w*r.x*r.y
                moments.zz += w*r.y*r.y
                moments.xy += w*r.x*r.z
                moments.zy += w*r.y*r.z
            }
            guard let ab = moments.solve() else { return nil }
            func pure(_ v: SIMD3<Double>) -> Double { v.z - ab.x*v.x - ab.y*v.y }
            var delta = 0.0
            for i in data.indices {
                let error = abs(pure(projected[i])) * sqrt(base[i])
                let w = base[i] * (error <= Double(cutoff) ? 1 : Double(cutoff)/error)
                delta = max(delta,abs(w-weights[i])/base[i])
                weights[i] = w
            }
            if delta < 1e-11 {
                var intervals = [Int: SmartRulerFit.Estimate]()
                for i in 0..<(stations-1) where component[i] == component[i+1] {
                    let t = pure(projection[i+1]-projection[i])
                    guard t >= 1, t+ab.x+ab.y <= Double(Int32.max) else { return nil }
                    intervals[i] = .init(runtime:t,start:ab.x,stop:ab.y)
                }
                return .init(intervals:intervals,used:data)
            }
        }
        return nil
    }
}
