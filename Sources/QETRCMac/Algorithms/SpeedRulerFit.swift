import Foundation

/// One series per service. Keys are interval ordinals within the direction,
/// never indices into a mixed station list. Names are not inputs to fitting.
enum SpeedRulerFit {
    typealias Observation = SmartRulerFit.Observation
    typealias Series = [Int: Observation]
    typealias Profile = [Int: Int]

    struct Allowance: Equatable {
        let start, stop: Int?
        var known: Bool { start != nil || stop != nil }
        var description: String {
            "起 " + (start.map(String.init) ?? "不可辨识") + "　停 " + (stop.map(String.init) ?? "不可辨识")
        }

        func pure(_ o: Observation) -> Int? {
            var value = o.seconds
            if o.start {
                guard let start else { return nil }
                value -= start
            }
            if o.stop {
                guard let stop else { return nil }
                value -= stop
            }
            return value > 0 ? value : nil
        }
    }

    struct Result {
        var members: [Int: Series]
        var profile: Profile
        var sampleCounts: [Int: Int]
        var inferred: Set<Int>
        var allowances: [Int: Allowance]
        var errors: [Int: [Int]]
        var evidence: [String]
        var reserveAudit: ReserveAudit? = nil
    }

    static func median(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2] + 1) / 2
    }

    static func fitAllowance(_ data: Series, controls: Profile, grid: AllowanceGrid, cutoff: Int) -> Allowance? {
        let result = estimatePair(data, controls:controls, policy:.init(cutoff:cutoff,manualGrid:grid))
        return result.pair.known ? result.pair : nil
    }

    static func passages(_ data: Series) -> Profile {
        data.filter { !$0.value.start && !$0.value.stop }.mapValues(\.seconds)
    }

    struct Match {
        let common, error, inliers: Int
        var reason: String { "共同 \(common) 段，吻合 \(inliers) 段，绝对差中位数 \(error) 秒" }
    }

    /// A single delay cannot split a profile. Three consecutive signed
    /// deviations of the same sign veto even a low global median.
    static func match(_ a: Profile, _ b: Profile, tolerance: Int) -> Match? {
        let common = a.keys.filter { b[$0] != nil }.sorted()
        guard common.count >= 3 else { return nil }
        var errors = [Int](), streak = 0, previous = -2
        for i in common {
            let delta = a[i]! - b[i]!
            errors.append(abs(delta))
            if i != previous + 1 { streak = 0 }
            if delta > tolerance { streak = max(0,streak) + 1 }
            else if delta < -tolerance { streak = min(0,streak) - 1 }
            else { streak = 0 }
            if abs(streak) >= 3 { return nil }
            previous = i
        }
        let error = median(errors)
        guard error <= tolerance, errors.filter({ $0 <= tolerance }).count * 3 >= common.count * 2 else { return nil }
        return Match(common: common.count, error: error, inliers: errors.filter { $0 <= tolerance }.count)
    }

    struct Group {
        var samples: [Int: [Int]] = [:]
        var centre: Profile = [:]
        var evidence: [String] = []
        var ids: [Int] = []
        var allowance = Allowance(start:nil,stop:nil)
        var direct = Profile()
        mutating func add(_ profile: Profile, id: Int, reason: String) {
            ids.append(id)
            evidence.append(reason)
            for (edge, value) in profile {
                samples[edge, default: []].append(value)
                centre[edge] = typical(samples[edge]!)
            }
        }
    }

    private struct Cluster {
        var members: [Int: Series]
        var evidence: [String]
        // The class reference was fitted before admitting additional short or
        // mixed services. Keep it for final membership and conflict checks.
        var reference: Profile
        func controls(cutoff: Int) -> Profile {
            var values = [Int:[Int]]()
            for data in members.values {
                for (i,y) in passages(data) { values[i,default:[]].append(y) }
            }
            return values.compactMapValues { directReference($0,cutoff:cutoff) }
        }
    }

    private static func group(_ trains: [Series], policy: RulerCalibration) -> [Cluster] {
        let groups = validated(trains,policy:policy)
        let tolerance = policy.tolerance
        guard !groups.isEmpty else { return [] }
        var assigned = Array(repeating: [Int: Series](), count: groups.count)
        for t in trains.indices where trains[t].count >= policy.independentChanges {
            let data = trains[t]
            let keys = data.keys.sorted()
            let wholeRange = keys.first!...keys.last!
            let candidates = groups.indices.map { i -> Profile in
                let direct = groups[i].direct
                let controls = data.keys.filter({ direct[$0] != nil }).count >= policy.minimumCommon ? direct : groups[i].centre
                let estimate = estimatePair(data,controls:controls,policy:policy)
                // Profiling a provisional match does not grant a personal
                // allowance. Final predictions require independent support.
                if data.count <= policy.minimumCommon {
                    // Three observations cannot support two privately fitted
                    // allowances plus a class assignment. Use class defaults
                    // (and any prescribed coefficients) for these short runs.
                    let pair = Allowance(start:policy.fixedStart ?? groups[i].allowance.start,
                                         stop:policy.fixedStop ?? groups[i].allowance.stop)
                    return data.compactMapValues(pair.pure)
                }
                let provisional = data.compactMapValues(estimate.pair.pure)
                if provisional.keys.filter({ controls[$0] != nil }).count >= policy.minimumCommon {
                    return provisional
                }
                // All-stop services cannot decompose a combined allowance
                // themselves. Only borrow terms identified by this class.
                let pair = adjusted(estimate,typical:groups[i].allowance,policy:policy)
                return data.compactMapValues(pair.pure)
            }
            func winner(_ range: ClosedRange<Int>) -> Int? {
                var matches: [(Int,Match)] = []
                for i in groups.indices {
                    let values = candidates[i].filter { range.contains($0.key) }
                    let direct = groups[i].direct
                    let controls = values.keys.filter({ direct[$0] != nil }).count >= policy.minimumCommon ? direct : groups[i].centre
                    if let m = match(values, controls, tolerance: tolerance) {
                        // A two-out-of-three match can conceal one grossly
                        // incompatible through time, especially on short runs.
                        if m.common > policy.minimumCommon || m.inliers == m.common {
                            matches.append((i,m))
                        }
                    } else if range == wholeRange {
                        // Two compatible legs may join an existing class if
                        // their corrections are independently established by
                        // repeated members. Do not infer a new private pair.
                        let pair = Allowance(start:policy.fixedStart ?? groups[i].allowance.start,
                                             stop:policy.fixedStop ?? groups[i].allowance.stop)
                        let corrected = data.compactMapValues(pair.pure)
                        let common = corrected.keys.filter { groups[i].centre[$0] != nil }
                        guard common.count == 2 else { continue }
                        let deltas = common.compactMap { edge -> Int? in
                            guard let ref = groups[i].centre[edge],
                                  let y = corrected[edge] else { return nil }
                            let support = groups[i].ids.filter { t in
                                guard let o = trains[t][edge], let pure = pair.pure(o) else { return false }
                                return abs(pure-ref) <= tolerance
                            }.count
                            guard support >= policy.minimumSupport else { return nil }
                            return abs(ref-y)
                        }
                        if deltas.count == 2 && deltas.allSatisfy({ $0 <= tolerance }) {
                            matches.append((i,Match(common:2,error:median(deltas),inliers:2)))
                        }
                    }
                }
                matches.sort { ($0.1.error, -$0.1.inliers) < ($1.1.error, -$1.1.inliers) }
                if matches.contains(where:{ $0.1.common >= policy.minimumCommon }) {
                    matches.removeAll { $0.1.common < policy.minimumCommon }
                } else if matches.count > 1 { return nil }
                guard let (i,m) = matches.first else { return nil }
                if matches.count > 1 {
                    let next = matches[1].1
                    if next.error == m.error && m.inliers - next.inliers < 2 { return nil }
                }
                return i
            }
            // Require two sustained blocks (at least four observed sections
            // each). Never reassign an isolated section after a delay.
            let whole = winner(wholeRange)
            var parts: [(ClosedRange<Int>,Int)] = []
            if keys.count >= 2*policy.blockSize && groups.count > 1 {
                var i = 0
                while i < keys.count {
                    let next = keys.count-i < 2*policy.blockSize ? keys.count : i+policy.blockSize
                    let range = keys[i]...keys[next-1]
                    if let g = winner(range) { parts.append((range,g)) }
                    i = next
                }
            }
            if Set(parts.map { $0.1 }).count > 1 {
                for (range,g) in parts {
                    for (i,o) in data where range.contains(i) { assigned[g][t,default:[:]][i] = o }
                }
            } else if let whole { assigned[whole][t] = data }
        }
        return groups.indices.compactMap { i in
            guard assigned[i].count >= policy.minimumSupport else { return nil }
            return Cluster(members:assigned[i], evidence:groups[i].evidence, reference:groups[i].centre)
        }
    }

    static func estimate(_ trains: [Series], tolerance: Int, cutoff: Int, grid: AllowanceGrid? = nil) -> [Result] {
        estimateDirections([trains],tolerance:tolerance,cutoff:cutoff,grid:grid)[0]
    }

    static func estimateDirections(_ directions: [[Series]], tolerance: Int, cutoff: Int,
                                   grid: AllowanceGrid? = nil, candidates: [Int] = RulerCalibration.standard,
                                   fixedStart: Int? = nil, fixedStop: Int? = nil,
                                   reserveLimit: Int? = nil) -> [[Result]] {
        if let start = fixedStart, let stop = fixedStop, let limit = reserveLimit {
            let references = directions.map { reserveReference($0,tolerance:tolerance,cutoff:cutoff,start:start,stop:stop,limit:limit) }
            if references.contains(where: { $0 != nil }) {
                let remaining = zip(directions,references).map { rows,ref in
                    rows.indices.map { ref?.members[$0] == nil ? rows[$0] : [:] }
                }
                let others = estimateDirections(remaining,tolerance:tolerance,cutoff:cutoff,grid:grid,candidates:candidates,fixedStart:start,fixedStop:stop)
                return zip(references,others).map { ref,sets in ref.map { [$0]+sets } ?? sets }
            }
        }
        let policy = RulerCalibration(candidates:candidates,tolerance:tolerance,cutoff:cutoff,manualGrid:grid,
                                      fixedStart:fixedStart,fixedStop:fixedStop)
        var clusters = directions.map { group($0,policy:policy) }
        while true {
            var contrasts = [Int:Series](), baseline = [Int:Profile]()
            var supplemental = [Int:Series](), jointBaseline = [Int:Profile]()
            let references = clusters.map { side in
                side.map { jointReference(Array($0.members.values),policy:policy) }
            }
            for (d,side) in clusters.enumerated() {
                for (g,group) in side.enumerated() {
                    let ref = references[d][g]
                    for (t,data) in group.members {
                        for (i,o) in data where o.start || o.stop {
                            if let base = ref.direct[i] {
                                let k = contrasts[t]?.count ?? 0
                                contrasts[t,default:[:]][k] = o
                                baseline[t,default:[:]][k] = base
                            } else if ref.varying.contains(i), let base = ref.profile[i] {
                                // A constant mandatory stop cannot validate
                                // the coefficient used to infer its own time.
                                let k = supplemental[t]?.count ?? 0
                                supplemental[t,default:[:]][k] = o
                                jointBaseline[t,default:[:]][k] = base
                            }
                        }
                    }
                }
            }
            let estimates = Dictionary(uniqueKeysWithValues: contrasts.map { t,data in
                (t,estimatePair(data,controls:baseline[t] ?? [:],policy:policy))
            })
            // One pair per service, even when it changes direction or speed class.
            var defaults = [Int:[Allowance]]()
            let typicals = clusters.enumerated().map { d,side in
                side.enumerated().map { g,group in
                    let values = group.members.keys.compactMap { estimates[$0]?.pair }
                    func common(_ xs: [Int]) -> Int? {
                        guard xs.count >= policy.minimumSupport else { return nil }
                        return policy.quantize(Double(typical(xs)))
                    }
                    let joint = references[d][g].allowance
                    let pair = Allowance(start:fixedStart ?? common(values.compactMap(\.start)) ?? joint.start,
                                         stop:fixedStop ?? common(values.compactMap(\.stop)) ?? joint.stop)
                    for t in group.members.keys { defaults[t,default:[]].append(pair) }
                    return pair
                }
            }
            var pairs = [Int:Allowance]()
            for (t,refs) in defaults {
                var fit = estimates[t] ?? Estimate(pair:.init(start:nil,stop:nil),startEvidence:[],stopEvidence:[],boundary:false)
                if let data = supplemental[t], data.count >= policy.independentChanges {
                    let extra = estimatePair(data,controls:jointBaseline[t] ?? [:],policy:policy)
                    if fit.pair.start == nil && extra.startEvidence.count >= policy.independentChanges {
                        fit.pair = .init(start:extra.pair.start,stop:fit.pair.stop)
                        fit.startEvidence = extra.startEvidence
                    }
                    if fit.pair.stop == nil && extra.stopEvidence.count >= policy.independentChanges {
                        fit.pair = .init(start:fit.pair.start,stop:extra.pair.stop)
                        fit.stopEvidence = extra.stopEvidence
                    }
                }
                func typicalBase(_ values: [Int]) -> Int? {
                    values.isEmpty ? nil : policy.quantize(Double(typical(values)))
                }
                let base = Allowance(start:typicalBase(refs.compactMap(\.start)),
                                     stop:typicalBase(refs.compactMap(\.stop)))
                let pair = adjusted(fit,typical:base,policy:policy)
                if pair.known { pairs[t] = pair }
            }
            // A provisional classification is not sufficient evidence after
            // the final, shared service allowances have been established.
            // Recheck short or split memberships against the independent
            // class template and refit only after rejecting contradictions.
            var pruned = false
            for d in clusters.indices {
                for g in clusters[d].indices {
                    let ref = clusters[d][g].reference
                    let group = clusters[d][g]
                    for (t,data) in group.members where data.count <= 2*policy.blockSize {
                        let pair = pairs[t] ?? Allowance(start:nil,stop:nil)
                        let observed = data.compactMapValues(pair.pure)
                        let common = observed.keys.filter { ref[$0] != nil }
                        // Unidentifiable terms remain unknown; an already
                        // supported through-only short record is not discarded.
                        guard common.count >= policy.independentChanges else { continue }
                        let compatible: Bool
                        if common.count == policy.independentChanges {
                            compatible = common.allSatisfy { abs(observed[$0]!-ref[$0]!) <= tolerance }
                        } else if let m = match(observed,ref,tolerance:tolerance) {
                            compatible = m.common > policy.minimumCommon || m.inliers == m.common
                        } else { compatible = false }
                        if !compatible {
                            clusters[d][g].members[t] = nil
                            clusters[d][g].evidence.append("样本 #\(t+1) 最终附加校验不通过，归属待核")
                            pruned = true
                        }
                    }
                }
                clusters[d].removeAll { $0.members.count < policy.minimumSupport }
            }
            if pruned { continue }
            let results = clusters.enumerated().map { d,side in
                side.enumerated().map { i,group in
                    var r = fit(group,parameters:pairs,cutoff:cutoff)
                    r.evidence.append("本方向典型附加　" + typicals[d][i].description)
                    let boundary = group.members.keys.filter { estimates[$0]?.boundary == true }.sorted()
                    if !boundary.isEmpty { r.evidence.append("零或负边界待核，样本序号 " + boundary.map { String($0+1) }.joined(separator:",")) }
                    return r
                }
            }
            // Merge only whole corrected profiles of the same direction.
            // Refit all affected fixed effects and train coefficients. Each
            // iteration removes one cluster, so convergence is bounded.
            var merged = false
            search: for d in results.indices {
                for i in results[d].indices {
                    for j in results[d].indices where j > i {
                        guard let m = match(results[d][i].profile,results[d][j].profile,tolerance:tolerance) else { continue }
                        let other = clusters[d].remove(at:j)
                        for (t,data) in other.members {
                            clusters[d][i].members[t,default:[:]].merge(data) { a,_ in a }
                        }
                        clusters[d][i].reference.merge(other.reference) { original,_ in original }
                        clusters[d][i].evidence += other.evidence + ["校正后整套归并，" + m.reason]
                        merged = true
                        break search
                    }
                }
            }
            if !merged { return results.map { $0.filter { $0.profile.count >= 3 } } }
        }
    }

    private static func fit(_ group: Cluster, parameters: [Int:Allowance], cutoff: Int) -> Result {
        let members = group.members
        let refs = group.controls(cutoff:cutoff)
        var values = [Int:[(Int,Int)]]()
        for (t,data) in members {
            for (i,o) in data {
                let corrected = o.start || o.stop ? parameters[t]?.pure(o) : o.seconds
                if let corrected, corrected > 0 { values[i,default:[]].append((t,corrected)) }
            }
        }
        var result = Result(members:members,profile:[:],sampleCounts:[:],inferred:[],
                            allowances:parameters.filter { members[$0.key] != nil }, errors:[:], evidence:group.evidence)
        for i in values.keys.sorted() {
            let samples = values[i]!
            let direct = samples.filter { t,_ in members[t]?[i].map { !$0.start && !$0.stop } == true }
            var useDirect = direct.count >= 2
            var conflictingDirect = false
            var referenceSamples = useDirect ? direct : samples
            // A repeated through time is stronger evidence only if it belongs
            // to this class. Protect a supported class intercept when a small
            // number of incompatible services enter an otherwise sparse leg.
            if let anchor = group.reference[i], useDirect,
               let through = directReference(direct.map { $0.1 },cutoff:cutoff),
               abs(through-anchor) > cutoff {
                let consistent = samples.filter { abs($0.1-anchor) <= cutoff }
                let consistentDirect = direct.filter { abs($0.1-anchor) <= cutoff }
                if consistent.count >= 2 && consistent.count > samples.count-consistent.count {
                    useDirect = consistentDirect.count >= 2
                    conflictingDirect = !useDirect
                    referenceSamples = useDirect ? consistentDirect : consistent
                    result.evidence.append("区间 \(i+1) 通通与本档独立参考冲突，保留重复吻合样本")
                }
            }
            guard let centre = directReference(referenceSamples.map { $0.1 },cutoff:cutoff) else {
                result.evidence.append("区间 \(i+1) 的两个样本中心分离，时分待核")
                continue
            }
            let inliers = samples.filter { abs($0.1-centre) <= cutoff }
            guard inliers.count >= 2 else { continue }
            let time = useDirect ? centre : typical(inliers.map { $0.1 })
            result.profile[i] = time
            result.sampleCounts[i] = inliers.count
            if refs[i] == nil || conflictingDirect { result.inferred.insert(i) }
            for (t,y) in samples { result.errors[t,default:[]].append(y-time) }
        }
        return result
    }
}
