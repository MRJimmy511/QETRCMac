import Foundation

/// A draft for this fit alone. Never changes a train's actual type.
struct AutomaticGradePlan {
    struct Cohort: Hashable {
        let grade: String
        let down: Bool
    }
    let review: [GradeEvidence]
    var assignments = [UUID:String]()
    var notes = [String]()
    var sparse = Set<UUID>()

    init(rows: [SmartRulerDraft.Row], grades: [UUID:String], method: SmartRulerFit.Method, cutoff: Int) {
        review = GradeEvidence.candidates(rows)
        let cohorts = Dictionary(grouping: rows.filter { $0.valid && $0.include }) {
            Cohort(grade:$0.grade, down:$0.down)
        }
        var memberships = [UUID:Set<Cohort>]()
        for (key, group) in cohorts {
            for row in group {
                for id in row.observations.compactMap(\.trainID) { memberships[id, default: []].insert(key) }
            }
        }
        var used = Set(grades.values.map { $0.trimmingCharacters(in:.whitespacesAndNewlines) })
        for key in cohorts.keys.sorted(by: { ($0.grade, $0.down ? 0 : 1) < ($1.grade, $1.down ? 0 : 1) }) {
            let group = cohorts[key]!
            let title = key.grade + (key.down ? " 下行" : " 上行")
            var ratios = [UUID:[Int:Double]]()
            for (index, row) in group.enumerated() {
                let t = row.interval
                for o in row.observations {
                    guard let id = o.trainID else { continue }
                    let v = o.seconds - (o.start ? t.startAllowance : 0) - (o.stop ? t.stopAllowance : 0)
                    if v > 0 { ratios[id, default: [:]][index] = Double(v) / Double(t.runtime) }
                }
            }
            let eligible = ratios.filter { $0.value.count >= 4 }
            guard eligible.count >= 4 else { continue }
            let common = eligible.values.reduce(Set(group.indices)) { $0.intersection($1.keys) }
            guard common.count >= 4 else {
                notes.append(title + " 共同区间不足 4 段，保留原组")
                continue
            }
            func median(_ a: [Double]) -> Double { (a[(a.count-1)/2]+a[a.count/2])/2 }
            struct Score {
                let id: UUID
                let center, lower, upper: Double
            }
            let scores = eligible.map { id, data -> Score in
                let a = common.compactMap { data[$0] }.sorted()
                return Score(id:id, center:median(a), lower:median(Array(a.dropLast())), upper:median(Array(a.dropFirst())))
            }.sorted { $0.center < $1.center }
            var clusters = [[Score]]()
            for score in scores {
                if let last = clusters.last?.last, score.center - last.center <= 0.08 {
                    clusters[clusters.count-1].append(score)
                } else { clusters.append([score]) }
            }
            guard clusters.count > 1 else { continue }
            guard zip(clusters,clusters.dropFirst()).allSatisfy({ left,right in
                right.map(\.lower).min()! - left.map(\.upper).max()! > 0.08
            }), scores.allSatisfy({ memberships[$0.id]?.count == 1 }) else {
                notes.append(title + " 删段后分界不稳或存在双向车，保留原组")
                continue
            }
            func identifiable(_ ids: Set<UUID>) -> Bool {
                let data = group.map { row in row.observations.filter { $0.trainID.map(ids.contains) == true } }
                    .filter { $0.count >= 3 }
                return !data.isEmpty && SmartRulerFit.estimate(data,method:method,cutoff:cutoff) != nil
            }
            let ids = clusters.map { Set($0.map(\.id)) }
            let summary = title + " · \(common.count) 段 · " + ids.map { String($0.count) }.joined(separator:"+")
            guard ids.allSatisfy(identifiable) else {
                let candidates = Set(review.filter { $0.down == key.down }.map(\.trainID))
                let tiny = Set(ids.filter { $0.count < 3 }.flatMap { $0 })
                if !tiny.isEmpty, tiny.isSubset(of:candidates),
                   identifiable(Set(ratios.keys).subtracting(tiny)) { sparse.formUnion(tiny) }
                notes.append(summary + " · 子组样本或起停组合不足，不独立出尺")
                continue
            }
            for (index, members) in ids.enumerated() {
                let base = title + "·组\(index+1)"
                var name = base, suffix = 1
                while !used.insert(name).inserted { suffix += 1; name = "\(base) (\(suffix))" }
                for id in members { assignments[id] = name }
            }
            notes.append(summary + " · 可拆分，按扣附加后相对用时从短到长")
        }
    }
}
