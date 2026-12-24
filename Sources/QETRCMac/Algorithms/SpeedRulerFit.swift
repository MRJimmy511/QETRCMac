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
        func controls(cutoff: Int) -> Profile {
            var values = [Int:[Int]]()
            for data in members.values {
                for (i,y) in passages(data) { values[i,default:[]].append(y) }
            }
            return values.compactMapValues { directReference($0,cutoff:cutoff) }
        }
    }

    private static func group(_ trains: [Series], policy: RulerCalibration) -> [Cluster] {
        let raw = trains.map(passages)
        let groups = validated(raw,policy:policy)
        let tolerance = policy.tolerance
        guard !groups.isEmpty else { return [] }
        var assigned = Array(repeating: [Int: Series](), count: groups.count)
        for t in trains.indices where trains[t].count >= policy.minimumCommon {
            let data = trains[t]
            let candidates = groups.indices.map { i -> Profile in
                let estimate = estimatePair(data,controls:groups[i].centre,policy:policy)
                return data.compactMapValues { estimate.pair.pure($0) }
            }
            func winner(_ range: ClosedRange<Int>) -> Int? {
                var matches: [(Int,Match)] = []
                for i in groups.indices {
                    let values = candidates[i].filter { range.contains($0.key) }
                    guard let m = match(values, groups[i].centre, tolerance: tolerance) else { continue }
                    matches.append((i,m))
                }
                matches.sort { ($0.1.error, -$0.1.inliers) < ($1.1.error, -$1.1.inliers) }
                guard let (i,m) = matches.first else { return nil }
                if matches.count > 1 {
                    let next = matches[1].1
                    if next.error == m.error && m.inliers - next.inliers < 2 { return nil }
                }
                return i
            }
            let keys = data.keys.sorted()
            // Require two sustained blocks (at least four observed sections
            // each). Never reassign an isolated section after a delay.
            let whole = winner(keys.first!...keys.last!)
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
            return Cluster(members:assigned[i], evidence:groups[i].evidence)
        }
    }

    static func estimate(_ trains: [Series], tolerance: Int, cutoff: Int, grid: AllowanceGrid? = nil) -> [Result] {
        estimateDirections([trains],tolerance:tolerance,cutoff:cutoff,grid:grid)[0]
    }

    static func estimateDirections(_ directions: [[Series]], tolerance: Int, cutoff: Int,
                                   grid: AllowanceGrid? = nil, candidates: [Int] = RulerCalibration.standard) -> [[Result]] {
        let policy = RulerCalibration(candidates:candidates,tolerance:tolerance,cutoff:cutoff,manualGrid:grid)
        var clusters = directions.map { group($0,policy:policy) }
        while true {
            var contrasts = [Int:Series](), baseline = [Int:Profile]()
            for side in clusters {
                for group in side {
                    let controls = group.controls(cutoff:cutoff)
                    for (t,data) in group.members {
                        for (i,o) in data where (o.start || o.stop) && controls[i] != nil {
                            let k = contrasts[t]?.count ?? 0
                            contrasts[t,default:[:]][k] = o
                            baseline[t,default:[:]][k] = controls[i]
                        }
                    }
                }
            }
            let estimates = Dictionary(uniqueKeysWithValues: contrasts.map { t,data in
                (t,estimatePair(data,controls:baseline[t] ?? [:],policy:policy))
            })
            // One pair per service, even when it changes direction or speed class.
            var defaults = [Int:[Allowance]]()
            let typicals = clusters.map { side in
                side.map { group in
                    let values = group.members.keys.compactMap { estimates[$0]?.pair }
                    func common(_ xs: [Int]) -> Int? {
                        guard xs.count >= policy.minimumSupport else { return nil }
                        return policy.quantize(Double(typical(xs)))
                    }
                    let pair = Allowance(start:common(values.compactMap(\.start)),stop:common(values.compactMap(\.stop)))
                    for t in group.members.keys { defaults[t,default:[]].append(pair) }
                    return pair
                }
            }
            var pairs = [Int:Allowance]()
            for (t,fit) in estimates {
                func adjusted(_ value: Int?, _ evidence: [Int], _ baselines: [Int]) -> Int? {
                    guard let value else { return nil }
                    // A manually requested uniform grid retains the existing calibration contract.
                    guard grid == nil else { return value }
                    let base = baselines.isEmpty ? nil : policy.quantize(Double(typical(baselines)))
                    let votes = evidence.filter { y in
                        abs(y-value) <= cutoff && (base.map { abs(y-value) < abs(y-$0) } ?? true)
                    }
                    if votes.count >= policy.independentChanges && votes.count*2 > evidence.count { return value }
                    return base
                }
                let refs = defaults[t] ?? []
                let pair = Allowance(start:adjusted(fit.pair.start,fit.startEvidence,refs.compactMap(\.start)),
                                     stop:adjusted(fit.pair.stop,fit.stopEvidence,refs.compactMap(\.stop)))
                if pair.known { pairs[t] = pair }
            }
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
            guard let centre = directReference((direct.count >= 2 ? direct : samples).map { $0.1 },cutoff:cutoff) else {
                result.evidence.append("区间 \(i+1) 的两个样本中心分离，时分待核")
                continue
            }
            let inliers = samples.filter { abs($0.1-centre) <= cutoff }
            guard inliers.count >= 2 else { continue }
            let time = direct.count >= 2 ? centre : typical(inliers.map { $0.1 })
            result.profile[i] = time
            result.sampleCounts[i] = inliers.count
            if refs[i] == nil { result.inferred.insert(i) }
            for (t,y) in samples { result.errors[t,default:[]].append(y-time) }
        }
        return result
    }
}
