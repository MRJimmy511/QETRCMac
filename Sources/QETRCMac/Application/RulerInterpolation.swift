import Foundation

/// Explicit ruler interpolation is independent of the displayed ordinate and
/// of Qt's simple (geometric) interpolation. Only interpolate between anchors.
enum RulerDistribution: Hashable {
    case qt(Int)
    case weighted

    func offset(pure: Int64, total: Int64, elapsed: Int64, start: Int64, stop: Int64) -> Int64? {
        let net = elapsed - start - stop
        guard net > 0, net <= Int32.max, total > pure, pure > 0, total <= Int32.max else { return nil }
        switch self {
        case .qt(let precision):
            guard [1,5,10,30,60].contains(precision) else { return nil }
            // Frozen trainline.cpp:1592. round_secs takes an int and compares
            // the remainder with integer precision/2 (including 1/2 == 0).
            let raw = Int64(Double(pure) * (Double(net) / Double(total)))
            let p = Int64(precision), rem = raw % p
            return start + raw - rem + (rem >= p / 2 ? p : 0)
        case .weighted:
            return Int64((Double(elapsed) * Double(start + pure) / Double(start + total + stop)).rounded())
        }
    }
}

struct RulerInterpolation {
    struct Instant: Identifiable {
        let station: String
        let seconds: Int64
        let day: Int64
        let from, to: String
        let id: Int
    }
    let documentID: UUID
    let revision: DocumentRevision
    let trainID: UUID
    let railwayID: UUID
    private(set) var issues: [String] = []
    private(set) var instants: [Instant] = []
    private var inserts: [Int: [TimetableStop]] = [:]

    @MainActor static func prepare(_ session: DocumentSession, trainID: UUID, railwayID: UUID,
                                   rulers: [Int: UUID], rule: RulerDistribution) -> Self {
        var draft = Self(documentID: session.documentID, revision: session.revision,
                         trainID: trainID, railwayID: railwayID)
        let doc = session.document, hours = doc.options.periodHours
        guard let train = doc.trains.first(where: { $0.id == trainID }),
              let railway = doc.railways.first(where: { $0.id == railwayID }),
              Set(railway.stations.map(\.name)).count == railway.stations.count,
              let binding = session.bindingResult.trains[trainID], binding.mode != .ambiguous,
              let period = TrainTimeCalculations.periodSeconds(hours), period <= Int32.max else {
            draft.issues.append("请检查列车、线路重名站、周期及绑定。")
            return draft
        }
        let runs = binding.runs.filter { $0.railwayID == railwayID && $0.trainID == trainID }
        var seen = Set<Int>()
        let expanded = TrainTimeCalculations.expand(train.stops, periodHours: hours)
        for run in runs where run.direction == 0 || run.direction == 1 {
            let step = run.direction == 0 ? 1 : -1, mask = step == 1 ? 1 : 2
            let ruler = railway.rulers.first { $0.id == rulers[run.direction] }
            for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                guard (b.stationIndex-a.stationIndex)*step > 1 else { continue }
                let gap = a.stationID + " → " + b.stationID
                let path = stride(from:a.stationIndex, through:b.stationIndex, by:step).filter {
                    (railway.stations[$0].direction ?? 3) & mask != 0
                }
                guard path.count > 2 else { continue }
                guard seen.insert(a.timetableIndex).inserted else {
                    draft.inserts.removeAll()
                    draft.issues = ["同一时刻表位置有多条绑定径路，无法确定 \(gap) 的插入位置。"]
                    return draft
                }
                guard b.timetableIndex == a.timetableIndex+1 else {
                    draft.issues.append(gap + " 之间已有其他记录，保留原顺序。"); continue
                }
                guard let ruler else {
                    draft.issues.append(gap + " 未指定该方向的标尺。"); continue
                }
                guard let sample = SmartRulerDraft.observation(train,a,b,run,hours),
                      let clock = train.stops[a.timetableIndex].departureTime.clock else {
                    draft.issues.append(gap + " 时刻缺失、无效或用时为零。"); continue
                }
                var edges = [RulerInterval]()
                for (i,j) in zip(path,path.dropFirst()) {
                    guard let node = AlgorithmRulerLookup.node(in:ruler,railway:railway,from:i,to:j),
                          node.runtime > 0, [node.runtime,node.startAllowance,node.stopAllowance]
                            .allSatisfy({ $0 >= 0 && $0 < period }) else {
                        draft.issues.append("缺少有效标尺：\(railway.stations[i].name) → \(railway.stations[j].name)")
                        break
                    }
                    edges.append(node)
                }
                guard edges.count == path.count-1, let first = edges.first, let last = edges.last else { continue }
                let start = sample.start ? Int64(first.startAllowance) : 0
                let stop = sample.stop ? Int64(last.stopAllowance) : 0
                let total = edges.reduce(Int64(0)) { $0 + Int64($1.runtime) }
                let elapsed = Int64(sample.seconds)
                var passed = [TimetableStop]()
                var cumulative: Int64 = 0, previous: Int64 = 0
                for i in edges.indices.dropLast() {
                    cumulative += Int64(edges[i].runtime)
                    guard let offset = rule.offset(pure:cumulative,total:total,elapsed:elapsed,start:start,stop:stop),
                          offset > previous, offset < elapsed,
                          let time = clock.shifted(bySeconds:offset,periodHours:hours) else { break }
                    previous = offset
                    passed.append(.init(station: railway.stations[path[i+1]].name,
                                        arrivalTime:.init(time),departureTime:.init(time),note:"推定"))
                }
                guard passed.count == edges.count-1 else {
                    draft.issues.append(gap + " 用时不足、附加过大或取整后时刻重合。"); continue
                }
                draft.inserts[b.timetableIndex] = passed
            }
        }
        for i in draft.inserts.keys.sorted() {
            let before = train.stops[i-1]
            var previous = expanded?[i-1].departureSeconds ?? before.departureTime.seconds!
            for point in draft.inserts[i]! {
                let time = point.arrivalTime.seconds!
                previous = TrainTimeCalculations.atOrAfter(time,previous,period:period) ?? time
                draft.instants.append(.init(station:point.station,seconds:time,day:previous/86400,
                                            from:before.station,to:train.stops[i].station,id:draft.instants.count))
            }
        }
        if draft.inserts.isEmpty && draft.issues.isEmpty {
            draft.issues.append("当前线路没有可补的绑定区间，请检查站序、径路及最大跨站数。")
        }
        return draft
    }

    @MainActor func apply(to session: DocumentSession) -> Bool {
        guard !instants.isEmpty, documentID == session.documentID, revision == session.revision,
              let i = session.document.trains.firstIndex(where: { $0.id == trainID }) else { return false }
        return session.performTransaction(.init("按方向标尺插值")) { doc in
            var result = [TimetableStop]()
            for (index,stop) in doc.trains[i].stops.enumerated() {
                if let extra = inserts[index] { result += extra }
                result.append(stop)
            }
            doc.trains[i].stops = result
            return .changed
        }
    }
}
