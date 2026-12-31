import Foundation

/// A revision-scoped study. Its per-service allowances cannot be represented
/// by the single start/stop pair on a Qt ruler node. Keep it separate from
/// the user's rulers and expose the full audit as selectable text.
struct SpeedRulerStudy {
    let id = UUID()
    let documentID: UUID
    let revision: DocumentRevision
    let railwayID: UUID
    var rulers: [SidebarRuler] = []
    var paintAllowances: [UUID: [Bool: SpeedRulerFit.Allowance]] = [:]
    var report = ""

    struct Share {
        let prefix: String
        let matched, total: Int
        var qualifies: Bool { prefix != "无字头" && total >= 3 && matched * 5 >= total * 3 }
    }

    static func shares(numbers: [String], comparable: Set<Int>, matched: Set<Int>) -> [Share] {
        let groups = Dictionary(grouping: comparable) { i in
            let prefix = numbers[i].prefix { $0.isASCII && $0.isLetter }
            return prefix.isEmpty ? "无字头" : prefix.uppercased()
        }
        return groups.keys.sorted().map { key in
            let ids = groups[key]!
            return Share(prefix:key, matched:ids.filter(matched.contains).count, total:ids.count)
        }
    }

    private struct Direction {
        let down: Bool
        let result: SpeedRulerFit.Result
        let edges: [RailwayLeg]
        let shares: [Share]
        var times: [RailwayLeg:Int] {
            Dictionary(uniqueKeysWithValues: result.profile.map { (edges[$0.key],$0.value) })
        }
    }

    @MainActor
    static func prepare(session: DocumentSession, railwayID: UUID, selected: Set<UUID>,
                        direction: Int = 2, tolerance: Int = 30, cutoff: Int = 60,
                        candidates: [Int] = RulerCalibration.standard, fixedStart: Int? = nil, fixedStop: Int? = nil,
                        departureWait: Int = 0, reserveLimit: Int? = nil) -> Self {
        var study = Self(documentID:session.documentID, revision:session.revision, railwayID:railwayID)
        let doc = session.document
        guard let rail = doc.railways.first(where: { $0.id == railwayID }),
              Set(rail.stations.map(\.name)).count == rail.stations.count,
              TrainTimeCalculations.periodSeconds(doc.options.periodHours) != nil,
              cutoff > 0, tolerance > 0, departureWait >= 0 else {
            study.report = "请检查线路站名、周期及阈值。"
            return study
        }
        let trains = doc.trains.filter { selected.contains($0.id) }
        let graph = session.bindingResult
        let knownStationBases = Set(doc.railways.flatMap { $0.stations.map { $0.name.components(separatedBy: "::")[0] } })
        let numbers = trains.map(\.number)
        var directions: [Direction] = []
        var notes = [String]()
        var seenTrains = Set<Int>()
        let requested = [0,1].filter { direction == 2 || direction == $0 }
        var observations = [[SpeedRulerFit.Series]]()
        for dir in requested {
            let edges = RailwayLeg.chain(rail.stations, down: dir == 0)
            let positions = Dictionary(uniqueKeysWithValues: edges.enumerated().map { ($1,$0) })
            var samples = Array(repeating: SpeedRulerFit.Series(), count: trains.count)
            for (i,train) in trains.enumerated() {
                guard let binding = graph.trains[train.id], binding.mode != .ambiguous else { continue }
                var seen = Set<Int>()
                for run in binding.runs where run.railwayID == railwayID && run.direction == dir {
                    for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                        guard let edge = positions[RailwayLeg(from:a.stationIndex,to:b.stationIndex)],
                              SmartRulerDraft.measuredAdjacent(train,a,b,binding:binding,knownStationBases:knownStationBases,period:doc.options.periodHours),
                              train.stops[a.timetableIndex].note != "推定", train.stops[b.timetableIndex].note != "推定",
                              let observation = SmartRulerDraft.observation(train,a,b,run,doc.options.periodHours),
                              let o = observation.removingDepartureWait(departureWait) else { continue }
                        if seen.insert(edge).inserted { samples[i][edge] = o }
                        else { samples[i][edge] = nil }
                    }
                }
                if !samples[i].isEmpty { seenTrains.insert(i) }
            }
            observations.append(samples)
        }
        let fitted = SpeedRulerFit.estimateDirections(observations,tolerance:tolerance,cutoff:cutoff,candidates:candidates,fixedStart:fixedStart,fixedStop:fixedStop,reserveLimit:reserveLimit)
        for (index,dir) in requested.enumerated() {
            let samples = observations[index], results = fitted[index]
            let edges = RailwayLeg.chain(rail.stations,down:dir == 0)
            let label = dir == 0 ? "下行" : "上行"
            var used = Array(repeating: Set<Int>(), count: trains.count)
            for r in results {
                let comparable = Set(samples.indices.filter { i in
                    samples[i].keys.filter { r.profile[$0] != nil }.count >= 3
                })
                for (i,data) in r.members { used[i].formUnion(data.keys) }
                let ratios = shares(numbers:numbers,comparable:comparable,matched:Set(r.members.keys))
                directions.append(Direction(down:dir == 0, result:r, edges:edges, shares:ratios))
            }
            notes.append("\(label) · 实测 \(samples.reduce(0) { $0 + $1.count }) 条，候选 \(results.count) 套")
            if fixedStart != nil, fixedStop != nil, let limit = reserveLimit {
                if !results.contains(where: { $0.reserveAudit != nil }) {
                    notes.append("参考证据不足，保留原固定附加标尺推定，不估计机动余量。")
                }
                notes += SpeedRulerFit.reserveComparison(samples,tolerance:tolerance,cutoff:cutoff,limit:limit)
            }
            for i in samples.indices where samples[i].count > used[i].count {
                let missing = Set(samples[i].keys).subtracting(used[i]).sorted().map { String($0+1) }.joined(separator:",")
                notes.append("\(label) #\(i+1) \(numbers[i]) 归属不确定，区间序号 \(missing)")
            }
        }
        for i in trains.indices where !seenTrains.contains(i) {
            notes.append("#\(i+1) \(numbers[i]) 无可用相邻区间或绑定不明确")
        }
        study.assemble(directions,rail:rail,numbers:numbers,tolerance:tolerance,cutoff:cutoff,candidates:candidates,fixedStart:fixedStart,fixedStop:fixedStop,departureWait:departureWait,notes:notes)
        return study
    }

    private mutating func assemble(_ directions: [Direction], rail: Railway, numbers: [String],
                                   tolerance: Int, cutoff: Int, candidates: [Int], fixedStart: Int?, fixedStop: Int?, departureWait: Int, notes: [String]) {
        // Opposite directions stay distinct. Pair for display only on mutual,
        // unique agreement over symmetric legs. Never transfer runtime values.
        var links: [Int:[Int]] = [:]
        for i in directions.indices where directions[i].down {
            for j in directions.indices where !directions[j].down {
                let reverse = directions[j].times
                var other: [Int:Int] = [:]
                for (k,e) in directions[i].edges.enumerated() {
                    other[k] = reverse[RailwayLeg(from:e.to,to:e.from)]
                }
                if SpeedRulerFit.match(directions[i].result.profile,other,tolerance:tolerance) != nil {
                    links[i,default:[]].append(j)
                    links[j,default:[]].append(i)
                }
            }
        }
        var sets = [[Direction]](), consumed = Set<Int>()
        for i in directions.indices where !consumed.contains(i) {
            var group = [directions[i]]
            if let list = links[i], list.count == 1, let j = list.first, links[j] == [i] {
                group.append(directions[j])
                consumed.insert(j)
            }
            sets.append(group)
        }
        sets.sort {
            let a = $0.flatMap { $0.result.profile.values }, b = $1.flatMap { $0.result.profile.values }
            if a.count != b.count { return a.count > b.count }
            return a.reduce(0,+) < b.reduce(0,+)
        }
        // Letters only enter after the numerical profiles are final.
        let named = sets.map { group -> String in
            let shares = group.flatMap(\.shares)
            var names = Set(shares.filter(\.qualifies).map(\.prefix))
            if names.isEmpty {
                // A split 50/50 prefix can still label both standards, but
                // never award a name on a tie between weak prefixes.
                let supported = Set(shares.filter {
                    $0.prefix != "无字头" && $0.matched >= 3 && $0.matched * 3 >= $0.total
                }.map(\.prefix))
                if supported.count == 1 { names = supported }
            }
            return names.isEmpty ? "方案" : names.sorted().joined(separator:"/")
        }
        var base = named
        for i in sets.indices where sets[i].count == 1 {
            let down = sets[i][0].down
            if sets.indices.contains(where:{ named[$0] == named[i] && sets[$0].count == 1 && sets[$0][0].down != down }) {
                base[i] += down ? "·下行" : "·上行"
            }
        }
        var labels = base
        for name in Set(base) {
            let indices = base.indices.filter { base[$0] == name }
            guard indices.count > 1 else { continue }
            let profiles = indices.map { i in
                sets[i].reduce(into:[RailwayLeg:Int]()) { $0.merge($1.times) { a,_ in a } }
            }
            let shared = profiles.dropFirst().reduce(Set(profiles[0].keys)) { $0.intersection($1.keys) }
            let sums = profiles.map { p in shared.reduce(0) { $0 + (p[$1] ?? 0) } }
            let order = shared.count < 3 ? Array(indices.indices) : indices.indices.sorted { (sums[$0],$0) < (sums[$1],$1) }
            for (position,j) in order.enumerated() { labels[indices[j]] += String(position+1) }
        }
        let startLabel = fixedStart.map { "固定 \($0) 秒" } ?? "由列车推定"
        let stopLabel = fixedStop.map { "固定 \($0) 秒" } ?? "由列车推定"
        var lines = ["\(rail.name) · 按方向候选 \(directions.count) 组，双向配对后 \(sets.count) 套",
            "单位为秒。至少 3 个共同区间，差值中位数 ≤ \(tolerance)，至少 2/3 在阈值内，常规推定连续 3 段同号超限不合并；启停及潜在机动余量均约束时另按参考匹配和留出验证。",
            "起车附加：\(startLabel)；停车附加：\(stopLabel)；余量时间：\(departureWait) 秒（仅停车后发车）。未指定项按车次估计，候选 \(candidates.map(String.init).joined(separator:",")) 秒\(candidates == RulerCalibration.standard ? "，其后每 30 秒扩展" : "")，残差阈值 \(cutoff) 秒。每段至少 2 个有效样本。字头命名需样本 ≥ 3、比例 ≥ 60%。无优势字头时，唯一匹配 ≥ 3 趟且占比 ≥ 1/3 的字头可标记分档。共同段不足 3 段时编号只表区分。"]
        for (i,group) in sets.enumerated() {
            let name = labels[i]
            var times = [RailwayLeg:Int]()
            var representative = [Bool: SpeedRulerFit.Allowance]()
            lines.append("\n\(name) · " + (group.count == 2 ? "双向共同区间互为唯一匹配" : "单方向，未推断反向时分"))
            for side in group {
                let r = side.result
                let starts = r.allowances.values.compactMap(\.start), stops = r.allowances.values.compactMap(\.stop)
                let allowance = SpeedRulerFit.Allowance(start: fixedStart ?? (starts.isEmpty ? nil : SpeedRulerFit.median(starts)),
                                                         stop: fixedStop ?? (stops.isEmpty ? nil : SpeedRulerFit.median(stops)))
                representative[side.down] = allowance
                lines.append("\(side.down ? "下行" : "上行") 排图代表附加：\(allowance.description)（已知逐车值中位数或固定值，不代表每趟列车）")
                times.merge(side.times) { first,_ in first }
                let errors = r.errors.values.flatMap { $0 }
                let mae = errors.isEmpty ? "—" : String(format:"%.1f",Double(errors.map(abs).reduce(0,+))/Double(errors.count))
                lines.append("\(side.down ? "下行" : "上行")　\(r.members.count) 趟　覆盖 \(r.profile.count)/\(side.edges.count) 段　MAE \(mae) 秒　超阈 \(errors.filter { abs($0)>cutoff }.count) 条")
                if let audit = r.reserveAudit {
                    let m = audit.margins
                    let avg = m.isEmpty ? "—" : String(format:"%.2f",Double(m.reduce(0,+))/Double(m.count))
                    let held = audit.heldOut.values.flatMap { $0.values }
                    let raw = audit.heldOut.flatMap { t,es in es.keys.compactMap { audit.raw[t]?[$0] } }
                    let before = SpeedRulerFit.ReserveAudit.mae(raw).map { String(format:"%.2f",$0) } ?? "—"
                    let after = SpeedRulerFit.ReserveAudit.mae(held).map { String(format:"%.2f",$0) } ?? "—"
                    lines.append("平均潜在机动余量 \(avg) 秒（\(m.count) 条）；相同留出样本 \(held.count) 条，原 MAE \(before) → 余量校正 MAE \(after) 秒。")
                }
                if r.members.count < 4 || r.profile.count < 5 || r.sampleCounts.values.allSatisfy({ $0 < 3 }) {
                    lines.append("低置信度 · 可比较区间或重复样本较少，套数待核")
                }
                lines.append(side.shares.map { "\($0.prefix) \($0.matched)/\($0.total) " + String(format:"%.1f%%",100*Double($0.matched)/Double($0.total)) }.joined(separator:"　"))
                for (j,e) in side.edges.enumerated() {
                    let time = r.profile[j].map { String($0) } ?? "—"
                    lines.append("\(j+1)　\(rail.stations[e.from].name) → \(rail.stations[e.to].name)　\(time)　有效样本 \(r.sampleCounts[j] ?? 0) \(r.inferred.contains(j) ? "反推" : "")")
                }
                for t in r.members.keys.sorted() {
                    let ab = r.allowances[t]?.description ?? "起停不可辨识，仅采用实测通通"
                    let obs = r.members[t]!.keys.sorted().map { String($0+1) }.joined(separator:",")
                    lines.append("#\(t+1) \(numbers[t])　\(ab)　区间 \(obs)")
                }
                lines += r.evidence
            }
            let id = UUID()
            rulers.append(SidebarRuler(id: id, title:"拟合标尺", name:name, seconds:times))
            paintAllowances[id] = representative
        }
        report = (lines + ["\n覆盖及待核记录"] + notes).joined(separator:"\n")
    }
}
