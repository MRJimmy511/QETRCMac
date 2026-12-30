import Foundation

extension SpeedRulerFit {
    /// Build seeds without looking at the held-out services. A singleton is
    /// permitted only inside a fold (e.g. hold one of two identical services).
    private static func seeds(_ profiles: [Profile], ids: [Int], policy p: RulerCalibration,
                              support: Int) -> [Group] {
        var groups = [Group]()
        for t in ids.sorted(by: { (profiles[$0].count,$1) > (profiles[$1].count,$0) }) {
            let profile = profiles[t]
            guard profile.count >= p.minimumCommon else { continue }
            let matches = groups.indices.compactMap { i in
                match(profile,groups[i].centre,tolerance:p.tolerance).map { (i,$0) }
            }.sorted { ($0.1.error,-$0.1.common) < ($1.1.error,-$1.1.common) }
            if let (i,m) = matches.first {
                if matches.count > 1 && matches[1].1.error == m.error { continue }
                groups[i].add(profile,id:t,reason:"样本 #\(t+1) 归并，" + m.reason)
            } else {
                var g = Group()
                g.add(profile,id:t,reason:"样本 #\(t+1) 提供 \(profile.count) 段\(p.fixedPair.known ? "通通或固定附加校正观测" : "通通观测")")
                groups.append(g)
            }
        }
        let eligible = groups.filter { group in
            group.ids.count >= support && group.samples.values.filter { $0.count >= support }.count >= p.minimumCommon
        }.sorted { ($0.ids.count,$0.centre.count) > ($1.ids.count,$1.centre.count) }
        return distinct(eligible,policy:p,support:support)
    }

    private static func distinct(_ eligible:[Group], policy p:RulerCalibration, support:Int) -> [Group] {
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

    /// All model parameters, including the fallback intercepts, are fitted
    /// again inside each train fold. Never carry estimates across a split.
    private static func hypotheses(_ rows: [Series], ids: [Int], policy p: RulerCalibration,
                                   support: Int) -> [Group] {
        var profiles = Array(repeating:Profile(),count:rows.count)
        for t in ids {
            profiles[t] = p.fixedPair.known ? rows[t].compactMapValues(p.fixedPair.pure) : passages(rows[t])
        }
        var groups = seeds(profiles,ids:ids,policy:p,support:support)
        // A well-sampled express must not mask a second, stop-heavy
        // service. Keep through seeds first and only fill missing support.
        let sparse = groups.isEmpty ? ids : ids.filter { profiles[$0].count < p.minimumCommon }
        if groups.count < p.maximumClasses && sparse.count >= p.minimumSupport {
            let joint = jointReference(sparse.map { rows[$0] },policy:p)
            if joint.allowance.known {
                for t in sparse { profiles[t] = rows[t].compactMapValues(joint.allowance.pure) }
                var extra = seeds(profiles,ids:sparse,policy:p,support:support)
                for i in extra.indices {
                    extra[i].evidence = ["通通样本不足，采用区间内起停对比联合估计，支持 \(extra[i].ids.count) 趟"]
                }
                groups = distinct(groups+extra,policy:p,support:support)
            }
        }
        for i in groups.indices {
            let r = jointReference(groups[i].ids.map { rows[$0] },policy:p)
            groups[i].centre = r.profile
            groups[i].direct = r.direct
            groups[i].allowance = r.allowance
        }
        return groups.filter { $0.centre.count >= p.minimumCommon }
    }

    private struct Prediction {
        let model: Int
        let allowance: Allowance
        let error, inliers: Int
    }

    /// Only calibration observations are visible here. Neither class nor
    /// coefficients can be selected by minimizing errors on the exam legs.
    private static func matchesForValidation(_ calibration: Series, models: [Group],
                                     policy p: RulerCalibration) -> [Prediction] {
        var options = [Prediction]()
        for (k,m) in models.enumerated() {
            let fit = estimatePair(calibration,controls:m.centre,policy:p)
            let a = adjusted(fit,typical:m.allowance,policy:p)
            let errors = calibration.compactMap { i,o -> Int? in
                guard let ref = m.centre[i], let pure = a.pure(o) else { return nil }
                return abs(ref-pure)
            }
            let n = errors.filter { $0 <= p.tolerance }.count
            guard n >= p.independentChanges, 3*n >= 2*errors.count else { continue }
            options.append(.init(model:k,allowance:a,error:median(errors),inliers:n))
        }
        return options.sorted { ($0.error,-$0.inliers) < ($1.error,-$1.inliers) }
    }

    private struct Score {
        var wins = Set<Int>(), edges = Set<Int>()
        var old = 0, new = 0, common = 0, added = 0, lost = 0
        mutating func record(_ before: Int?, _ after: Int?, train: Int, edge: Int, policy p: RulerCalibration) {
            var improved = false
            switch (before,after) {
            case let (a?,b?):
                old += min(2*p.cutoff,a)
                new += min(2*p.cutoff,b)
                common += 1
                improved = a-b > p.tolerance && b <= p.tolerance
            case let (nil,b?):
                if b <= p.tolerance { added += 1; improved = true }
                else { lost += 1 }
            case let (a?,nil):
                if a <= p.tolerance { lost += 1 }
            default: break
            }
            if improved { wins.insert(train); edges.insert(edge) }
        }

        func accepted(_ p: RulerCalibration) -> Bool {
            guard wins.count >= p.minimumSupport, edges.count >= p.independentChanges else { return false }
            let gain = Double(old-new)
            // Value one net newly predictable inlier at the matching
            // tolerance. Charge a lost inlier or a bad extrapolation equally.
            // This keeps a tiny intersection from dominating either decision.
            let net = Double(added-lost)
            let benefit = gain + net*Double(p.tolerance)
            let errorGain = common > 0 && gain >= max(p.minimumGain*Double(common),Double(old)*p.relativeGain)
            let coverageGain = net >= max(Double(p.minimumSupport),p.relativeGain*Double(common+lost))
            return (errorGain || coverageGain) && benefit >= p.minimumGain*Double(common+added+lost)
        }
    }

    static func validated(_ rows: [Series], policy p: RulerCalibration) -> [Group] {
        let ids = rows.indices.filter { rows[$0].count >= p.minimumCommon }
        let fitted = hypotheses(rows,ids:ids,policy:p,support:p.minimumSupport)
        guard fitted.count > 1 else { return fitted }
        let folds = ids.count <= 2*p.folds ? ids.count : p.folds
        var scores = Array(repeating:Score(),count:fitted.count)
        for fold in 0..<folds {
            var test = [Int](), train = [Int]()
            for (i,t) in ids.enumerated() {
                if i % folds == fold { test.append(t) } else { train.append(t) }
            }
            let models = hypotheses(rows,ids:train,policy:p,support:1)
            // Fold order can change. Identify a hypothesis by overlapping
            // training services, never by the evaluation train's residuals.
            var indices = [Int:Int]()
            for (j,m) in models.enumerated() {
                let ids = Set(m.ids)
                let overlaps = fitted.map { ids.intersection($0.ids).count }
                guard let n = overlaps.max(), n > 0, overlaps.filter({ $0 == n }).count == 1,
                      let k = overlaps.firstIndex(of:n), k > 0 else { continue }
                indices[j] = k
            }
            guard !indices.isEmpty else { continue }
            for t in test {
                let keys = rows[t].keys.sorted()
                for rotation in 0..<p.minimumCommon {
                    var exam = [Int](), calibration = Series()
                    for (i,key) in keys.enumerated() {
                        if i % p.minimumCommon == rotation { exam.append(key) }
                        else { calibration[key] = rows[t][key] }
                    }
                    let options = matchesForValidation(calibration,models:models,policy:p)
                    func best(_ excluding: Int?) -> Prediction? {
                        let allowed = options.filter { excluding == nil || indices[$0.model] != excluding }
                        guard let first = allowed.first else { return nil }
                        if allowed.count > 1 && first.error == allowed[1].error && first.inliers == allowed[1].inliers { return nil }
                        return first
                    }
                    let after = best(nil)
                    for k in Set(options.compactMap { indices[$0.model] }) {
                        let before = best(k)
                        for i in exam {
                            let o = rows[t][i]!
                            func loss(_ prediction: Prediction?) -> Int? {
                                guard let pred = prediction, let ref = models[pred.model].centre[i],
                                      let adjusted = pred.allowance.pure(o) else { return nil }
                                return abs(adjusted-ref)
                            }
                            scores[k].record(loss(before),loss(after),train:t,edge:i,policy:p)
                        }
                    }
                }
            }
        }
        var accepted = [fitted[0]]
        for k in 1..<fitted.count {
            let s = scores[k], admit = s.accepted(p)
            let n = Double(max(1,s.common))
            let change = s.common > 0 ? String(format:"%.2f → %.2f 秒",Double(s.old)/n,Double(s.new)/n) : "无共同预测"
            accepted[0].evidence.append("按车次留出 \(folds) 折，区间轮换验证候选 \(k+1)，改善 \(s.wins.count) 趟，净增有效覆盖 \(s.added-s.lost) 条，共同 \(s.common) 条截尾绝对误差 \(change)，\(admit ? "保留" : "不增档")")
            if admit { accepted.append(fitted[k]) }
        }
        return accepted
    }
}
