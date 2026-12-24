import Foundation

extension SpeedRulerFit {
    /// Build seeds without looking at the held-out services. A singleton is
    /// permitted only inside a fold (e.g. hold one of two identical services).
    private static func seeds(_ profiles: [Profile], ids: [Int], policy p: RulerCalibration,
                              support: Int) -> [Group] {
        var groups = [Group]()
        for t in ids.sorted(by: { (profiles[$0].count,$1) > (profiles[$1].count,$0) }) {
            let profile = profiles[t]
            let matches = groups.indices.compactMap { i in
                match(profile,groups[i].centre,tolerance:p.tolerance).map { (i,$0) }
            }.sorted { ($0.1.error,-$0.1.common) < ($1.1.error,-$1.1.common) }
            if let (i,m) = matches.first {
                if matches.count > 1 && matches[1].1.error == m.error { continue }
                groups[i].add(profile,id:t,reason:"样本 #\(t+1) 归并，" + m.reason)
            } else {
                var g = Group()
                g.add(profile,id:t,reason:"样本 #\(t+1) 提供 \(profile.count) 段通通观测")
                groups.append(g)
            }
        }
        let eligible = groups.filter { group in
            group.ids.count >= support && group.samples.values.filter { $0.count >= support }.count >= p.minimumCommon
        }.sorted { ($0.ids.count,$0.centre.count) > ($1.ids.count,$1.centre.count) }
        var kept = [Group]()
        for g in eligible {
            if kept.count >= p.maximumClasses { break }
            if kept.allSatisfy({ old in
                let common = g.samples.keys.filter {
                    g.samples[$0]!.count >= support && (old.samples[$0]?.count ?? 0) >= support
                }
                return common.count >= p.minimumCommon &&
                    common.filter { abs(g.centre[$0]! - old.centre[$0]!) > p.tolerance }.count >= p.independentChanges &&
                    match(g.centre,old.centre,tolerance:p.tolerance) == nil
            }) { kept.append(g) }
        }
        return kept
    }

    /// Compare nested models with paired losses on exactly the same observed
    /// legs. Each train carries one vote, independent of the length of its run.
    static func validated(_ profiles: [Profile], policy p: RulerCalibration) -> [Group] {
        let ids = profiles.indices.filter { profiles[$0].count >= p.minimumCommon }
        var fitted = seeds(profiles,ids:ids,policy:p,support:p.minimumSupport)
        guard fitted.count > 1 else {
            if !fitted.isEmpty { fitted[0].evidence.append("仅一套得到重复通通与共同区间支持，未确认额外分档。") }
            return fitted
        }
        let folds = min(p.folds,ids.count)
        var scores = Array(repeating:[(Double,Double)](),count:fitted.count)
        for fold in 0..<folds {
            var test = [Int](), train = [Int]()
            for (i,t) in ids.enumerated() {
                if i % folds == fold { test.append(t) } else { train.append(t) }
            }
            let models = seeds(profiles,ids:train,policy:p,support:1)
            for k in 1..<fitted.count where k < models.count {
                for t in test {
                    let obs = profiles[t]
                    let next = models[k].centre
                    let keys = obs.keys.filter { next[$0] != nil }
                    guard keys.count >= p.minimumCommon else { continue }
                    let losses = models.prefix(k).compactMap { old -> (Double,Double)? in
                        let common = keys.filter { old.centre[$0] != nil }
                        guard common.count >= p.minimumCommon else { return nil }
                        func loss(_ values: Profile) -> Double {
                            let total = common.reduce(0) { sum,i in sum + min(2*p.cutoff,abs(values[i]!-obs[i]!)) }
                            return Double(total)/Double(common.count)
                        }
                        let improvements = common.filter {
                            abs(old.centre[$0]!-obs[$0]!) - abs(next[$0]!-obs[$0]!) > p.tolerance
                        }
                        let previous = loss(old.centre)
                        return (previous, improvements.count >= p.independentChanges ? loss(next) : previous)
                    }
                    if let pair = losses.min(by: { $0.0 < $1.0 }) {
                        scores[k].append((pair.0,min(pair.0,pair.1)))
                    }
                }
            }
        }
        var accepted = 1
        var evidence = [String]()
        for k in 1..<fitted.count {
            let pairs = scores[k]
            let n = Double(max(1,pairs.count))
            let before = pairs.reduce(0) { $0+$1.0 } / n
            let after = pairs.reduce(0) { $0+$1.1 } / n
            let votes = pairs.filter { $0.0-$0.1 >= p.minimumGain }.count
            let admit = votes >= p.minimumSupport && before-after >= max(p.minimumGain,before*p.relativeGain)
            let change = String(format:"%.2f → %.2f",before,after)
            evidence.append("按车次留出 \(folds) 折，\(k)→\(k+1) 套，共同比较 \(pairs.count) 趟，改善 \(votes) 趟，截尾绝对误差 \(change) 秒，\(admit ? "保留" : "不增档")")
            if !admit { break }
            accepted += 1
        }
        fitted[0].evidence += evidence
        return Array(fitted.prefix(accepted))
    }
}
