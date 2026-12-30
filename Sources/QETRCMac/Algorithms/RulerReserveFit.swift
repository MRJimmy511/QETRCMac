import Foundation

extension SpeedRulerFit {
    /// Planned timetable margin is not directly observable. A repeated, less
    /// stopping reference and prescribed allowances make this a conditional
    /// estimate, not a measurement of the physical minimum running time.
    struct ReserveAudit {
        var referenceIDs: Set<Int>
        var raw: [Int:[Int:Int]]
        var predictedMargin: [Int:[Int:Int]]
        var heldOut: [Int:[Int:Int]]

        var margins: [Int] { predictedMargin.values.flatMap { $0.values } }
        var rawMAE: Double? { Self.mae(raw.values.flatMap { $0.values }) }
        var heldOutMAE: Double? { Self.mae(heldOut.values.flatMap { $0.values }) }
        static func mae(_ values: [Int]) -> Double? {
            values.isEmpty ? nil : Double(values.map(abs).reduce(0,+))/Double(values.count)
        }
    }

    /// Both prescribed coefficients are required: without them a uniform
    /// positive margin and the stop allowances are not identifiable.
    static func reserveReference(_ rows: [Series], tolerance: Int, cutoff: Int,
                                 start: Int, stop: Int, limit: Int) -> Result? {
        guard limit > 0, let longest = rows.map(\.count).max(), longest >= 3 else { return nil }
        let pair = Allowance(start:start,stop:stop)
        // Prefer a repeated short-stop pattern over the train number or train
        // type. Short/partial services cannot become the corridor reference.
        let eligible = rows.indices.filter {
            rows[$0].count*5 >= longest*4 && passages(rows[$0]).count >= 3
        }
        guard let top = eligible.map({ Double(passages(rows[$0]).count)/Double(rows[$0].count) }).max() else { return nil }
        let references = eligible.filter {
            Double(passages(rows[$0]).count)/Double(rows[$0].count) >= top-0.02
        }
        guard references.count >= 2 else { return nil }
        let selected = Set(references)
        let filtered = rows.indices.map { selected.contains($0) ? rows[$0] : [:] }
        let fits = estimateDirections([filtered],tolerance:tolerance,cutoff:cutoff,
                                      fixedStart:start,fixedStop:stop)[0]
        // Multiple distinct well-supported reference profiles are ambiguous:
        // retain the standard multi-class fit instead of choosing arbitrarily.
        guard fits.count == 1, var result = fits.first, result.members.count >= 2,
              result.profile.count*5 >= longest*4 else { return nil }
        let benchmark = Set(result.members.keys)
        let referenceProfile = result.profile
        var raw = [Int:[Int:Int]]()
        for t in rows.indices {
            let data = rows[t]
            guard data.count >= 3 else { continue }
            let deltas = data.compactMapValues { pair.pure($0) }
                .compactMap { edge,pure -> (Int,Int)? in
                    referenceProfile[edge].map { (edge,pure-$0) }
                }
            guard deltas.count >= 3 else { continue }
            // A slower true-through pattern is evidence against sharing a
            // ruler. One anomalous interval does not invalidate a service.
            let passageDelta = deltas.filter { edge,_ in
                data[edge].map { !$0.start && !$0.stop } == true
            }.map { $0.1 }
            let matchThreshold = max(tolerance,cutoff)
            let directOK = passageDelta.isEmpty ||
                passageDelta.filter { abs($0) <= matchThreshold }.count*3 >= passageDelta.count*2
            let inliers = deltas.filter { $0.1 >= -matchThreshold && $0.1 <= limit }
            guard benchmark.contains(t) || (directOK && inliers.count*3 >= deltas.count*2) else { continue }
            result.members[t] = data.filter { referenceProfile[$0.key] != nil && pair.pure($0.value) != nil }
            result.allowances[t] = pair
            raw[t] = Dictionary(uniqueKeysWithValues:deltas)
        }
        let nonReference = Set(raw.keys).subtracting(benchmark)
        guard nonReference.count >= 2 else { return nil }

        struct Key: Hashable {
            let edge, pattern: Int
        }
        // Estimate one margin per directed leg and stop pattern, using only
        // other trains. This avoids explaining each positive residual away.
        func key(_ t: Int, _ i: Int) -> Key {
            let o = rows[t][i]!
            return Key(edge:i,pattern:(o.start ? 1 : 0)+(o.stop ? 2 : 0))
        }
        func margins(_ ids: Set<Int>) -> [Key:Int] {
            var samples = [Key:[Int]]()
            for t in ids {
                for (i,e) in raw[t] ?? [:] where e >= -max(tolerance,cutoff) && e <= limit {
                    samples[key(t,i),default:[]].append(e)
                }
            }
            return samples.compactMapValues { es in
                guard es.count >= 2 else { return nil }
                return max(0,min(limit,median(es)))
            }
        }
        let shared = margins(nonReference)
        var predicted = [Int:[Int:Int]](), heldOut = [Int:[Int:Int]]()
        let sorted = nonReference.sorted()
        let folds = min(5,sorted.count)
        for f in 0..<folds {
            let test = Set(sorted.enumerated().filter { $0.offset % folds == f }.map(\.element))
            let trained = margins(nonReference.subtracting(test))
            for t in test {
                for (i,e) in raw[t] ?? [:] {
                    let k = key(t,i)
                    if let m = shared[k] { predicted[t,default:[:]][i] = m }
                    if let m = trained[k] { heldOut[t,default:[:]][i] = e-m }
                }
            }
        }
        guard !predicted.isEmpty else { return nil }
        // Preserve the raw error audit; an inferred margin never deletes the
        // original timetable or silently replaces the published observations.
        result.errors = raw.mapValues { e in e.keys.sorted().compactMap { e[$0] } }
        result.sampleCounts = [:]
        for values in raw.values {
            for (i,e) in values where e >= -max(tolerance,cutoff) && e <= limit {
                result.sampleCounts[i,default:0] += 1
            }
        }
        result.reserveAudit = ReserveAudit(referenceIDs:benchmark,raw:raw,
                                           predictedMargin:predicted,heldOut:heldOut)
        result.evidence.append("机动余量约束：以重复少停站列车 \(benchmark.count) 趟建立参考，其他匹配列车 \(nonReference.count) 趟。")
        result.evidence.append("余量按区间及停站模式共享估计（0–\(limit) 秒），按列车留出验证；仅推定潜在余量，不修改原始时刻。")
        return result
    }

    /// Test the same constraint candidates on a common set of held-out
    /// observations, not on cleaned in-sample times.
    static func reserveComparison(_ rows: [Series], tolerance: Int, cutoff: Int,
                                  limit: Int) -> [String] {
        let options = [5,10,15].map { n in
            (n,reserveReference(rows,tolerance:tolerance,cutoff:cutoff,start:n,stop:n,limit:limit))
        }
        struct Sample: Hashable { let train,edge: Int }
        let common = options.compactMap { _,r -> Set<Sample>? in
            r?.reserveAudit.map { a in
                Set(a.heldOut.flatMap { t,es in es.keys.map { Sample(train:t,edge:$0) } })
            }
        }.reduce(nil as Set<Sample>?) { acc,x in acc.map { $0.intersection(x) } ?? x } ?? []
        func label(_ v: Double?) -> String {
            v.map { String(format:"%.2f",$0) } ?? "—"
        }
        return options.map { n,r in
            guard let r, let a=r.reserveAudit else { return "启停各 \(n) 秒：参考证据不足" }
            let held = common.compactMap { a.heldOut[$0.train]?[$0.edge] }
            let raw = common.compactMap { a.raw[$0.train]?[$0.edge] }
            let mean = a.margins.isEmpty ? nil : Double(a.margins.reduce(0,+))/Double(a.margins.count)
            return "启停各 \(n) 秒：通通合计 \(r.profile.values.reduce(0,+)) 秒（覆盖区间），覆盖 \(r.profile.count) 段，共同验证 \(held.count) 条，原 MAE \(label(ReserveAudit.mae(raw))) 秒，留出余量校正 MAE \(label(ReserveAudit.mae(held))) 秒，平均潜在余量 \(label(mean)) 秒"
        }
    }
}
