import Foundation

enum AllowanceGrid: Int, CaseIterable {
    case ten = 10, thirty = 30, second = 1
    func seconds(_ estimate: Double) -> Int {
        // Snap solver noise at exact half-steps. Do not round to seconds first.
        guard estimate.isFinite, estimate >= 0, estimate <= Double(Int32.max) else { return -1 }
        let step = Double(rawValue)
        let midpoint = (estimate / step).rounded(.down) * step + step / 2
        let value = abs(estimate - midpoint) < 1e-7 ? midpoint : estimate
        return Int((value / step).rounded()) * rawValue
    }
}

struct SmartRulerDraft {
    typealias Observation = SmartRulerFit.Observation

    struct Row: Identifiable {
        let id = UUID()
        let grade: String
        let down: Bool
        let observations: [Observation]
        var interval: RulerInterval
        var include = true
        var fittedStart: Double?
        var fittedStop: Double?
        var spanCount = 0

        // A single-anchor GreedyPlanner follows an outgoing edge until a
        // terminal node. Combining reverse edges would create an endless route.
        var rulerKey: String { grade + (down ? " · 下行" : " · 上行") }

        var counts: [Int] {
            var result = Array(repeating: 0, count: 4)
            for o in observations { result[(o.start ? 1 : 0) + (o.stop ? 2 : 0)] += 1 }
            return result
        }
        var predicted: [Int] {
            let t = interval.runtime, a = interval.startAllowance, b = interval.stopAllowance
            return [t, t + a, t + b, t + a + b]
        }
        func residual(_ o: Observation) -> Int {
            o.seconds - interval.runtime - (o.start ? interval.startAllowance : 0) - (o.stop ? interval.stopAllowance : 0)
        }
        var valid: Bool {
            interval.runtime > 0 && [interval.runtime, interval.startAllowance, interval.stopAllowance]
                .allSatisfy { (0...Int(Int32.max)).contains($0) } && predicted.last! <= Int32.max
        }
    }

    // A measured total has one residual, never one fabricated sample per interval.
    struct Span {
        let first, last: Int
        let sample: Observation
    }
    var spans = [Span]()
    var spanResiduals: [(number: String, error: Int)] {
        var prefix = [0], rejected = [0]
        for row in rows {
            prefix.append(prefix.last! + (row.valid ? row.interval.runtime : 0))
            rejected.append(rejected.last! + (row.valid ? 0 : 1))
        }
        return spans.compactMap { span in
            let a = span.first, b = span.last, o = span.sample
            guard rejected[b+1] == rejected[a] else { return nil }
            let t = prefix[b+1]-prefix[a] + (o.start ? rows[a].interval.startAllowance : 0)
                + (o.stop ? rows[b].interval.stopAllowance : 0)
            return (o.number, o.seconds-t)
        }
    }

    let documentID: UUID
    let revision: DocumentRevision
    let railwayID: UUID
    var rows: [Row] = []
    var diagnostics: [String] = []
    var total = 0
    var periodSeconds: Int64 = 0
    var grid: AllowanceGrid = .second
    func accepts(_ row: Row) -> Bool {
        row.valid && row.predicted[3] < periodSeconds &&
        row.interval.startAllowance % grid.rawValue == 0 && row.interval.stopAllowance % grid.rawValue == 0
    }

    private struct Edge: Hashable {
        let from, to: Int
    }

    /// A direct measured line interval may contain timetable-only passage
    /// points that are intentionally absent from the document's railways.
    /// Keep their elapsed running time, but refuse any uncertain stop or
    /// binding, another railway's station, or a second clock wrap.
    static func measuredAdjacent(_ train: Train, _ a: BoundStation, _ b: BoundStation,
                                 binding: TrainBindingResult, knownStationBases: Set<String>, period: Int) -> Bool {
        guard a.timetableIndex < b.timetableIndex,
              train.stops.indices.contains(a.timetableIndex), train.stops.indices.contains(b.timetableIndex) else { return false }
        if b.timetableIndex == a.timetableIndex + 1 { return true }
        guard binding.mode != .ambiguous,
              !binding.diagnostics.contains(where: { [.ambiguousTrain, .ambiguousStation, .ambiguousRailway, .invalidPath, .invalidSegment].contains($0.code) }),
              let departure = train.stops[a.timetableIndex].departureTime.clock,
              let arrival = train.stops[b.timetableIndex].arrivalTime.clock,
              let total = departure.forwardWithinPeriod(to: arrival, periodHours: period)?.seconds,
              total > 0 else { return false }
        let boundIndices = Set((binding.runs + binding.isolatedStations).flatMap { $0.stops.map(\.timetableIndex) }
                               + binding.segments.flatMap { $0.stops.map(\.timetableIndex) })
        var previous: Int64 = 0
        for index in (a.timetableIndex + 1)..<b.timetableIndex {
            let stop = train.stops[index]
            let base = stop.station.components(separatedBy: "::")[0]
            guard !boundIndices.contains(index), !base.isEmpty, !knownStationBases.contains(base),
                  !stop.business, stop.note != "推定",
                  let at = stop.arrivalTime.clock, let dt = stop.departureTime.clock,
                  at == dt, let elapsed = departure.forwardWithinPeriod(to: at, periodHours: period)?.seconds,
                  elapsed >= previous, elapsed <= total else { return false }
            previous = elapsed
        }
        return true
    }

    static func observation(_ train: Train, _ a: BoundStation, _ b: BoundStation,
                                    _ run: BoundTrainRun, _ period: Int) -> Observation? {
        let u = train.stops[a.timetableIndex], v = train.stops[b.timetableIndex]
        func endpoint(_ declared: String, _ actual: String) -> Bool {
            let x = declared.components(separatedBy: "::"), y = actual.components(separatedBy: "::")
            return !declared.isEmpty && x[0] == y[0] && (x.count == 1 || y.count == 1 || x[1] == y[1])
        }
        let origin = run.stops.first == a && endpoint(train.origin, u.station)
        let terminal = run.stops.last == b && endpoint(train.destination, v.station)
        // A missing counterpart is only unambiguous at an explicit endpoint.
        guard u.arrivalTime.clock?.isValid(periodHours: period) == true || (origin && u.arrivalTime.status == .unknown),
              v.departureTime.clock?.isValid(periodHours: period) == true || (terminal && v.departureTime.status == .unknown),
              let departure = u.departureTime.clock, let arrival = v.arrivalTime.clock,
              let duration = departure.forwardWithinPeriod(to: arrival, periodHours: period)?.seconds,
              duration > 0, duration <= Int32.max else { return nil }
        return .init(number: train.number, seconds: Int(duration), start: origin || u.hasStop, stop: terminal || v.hasStop, trainID: train.id)
    }

    @MainActor
    static func prepare(session: DocumentSession, railwayID: UUID, grades: [UUID: String],
                        direction: Int = 2, method: SmartRulerFit.Method = .shared, cutoff: Int = 60, grid: AllowanceGrid = .second,
                        missingArePasses: Bool = false) -> Self {
        var draft = Self(documentID: session.documentID, revision: session.revision, railwayID: railwayID)
        let doc = session.document, period = doc.options.periodHours
        guard let railway = doc.railways.first(where: { $0.id == railwayID }),
              Set(railway.stations.map(\.name)).count == railway.stations.count,
              let seconds = TrainTimeCalculations.periodSeconds(period), cutoff > 0 else {
            draft.diagnostics.append("请检查线路重名站、周期和阈值")
            return draft
        }
        draft.periodSeconds = seconds
        draft.grid = grid
        let graph = session.bindingResult
        let knownStationBases = Set(doc.railways.flatMap { $0.stations.map { $0.name.components(separatedBy: "::")[0] } })
        let selected = doc.trains.filter { grades[$0.id] != nil }
        let groups = Dictionary(grouping: selected) { grades[$0.id]!.trimmingCharacters(in: .whitespacesAndNewlines) }
        for grade in groups.keys.sorted() where !grade.isEmpty {
            for dir in [0, 1] where direction == 2 || direction == dir {
                let down = dir == 0
                var indices = railway.stations.indices.filter { (railway.stations[$0].direction ?? 3) & (down ? 1 : 2) != 0 }
                if !down { indices.reverse() }
                let order = zip(indices, indices.dropFirst()).map { Edge(from: $0, to: $1) }
                let useSpans = missingArePasses && method == .shared
                let positions = Dictionary(uniqueKeysWithValues: indices.enumerated().map { ($0.element,$0.offset) })
                var legs = [SpanRulerFit.Leg]()
                let allowed = Set(order)
                var samples: [Edge: [Observation]] = [:]
                for train in groups[grade]! {
                    guard let binding = graph.trains[train.id], binding.mode != .ambiguous else {
                        draft.diagnostics.append("\(train.number) 绑定不明确")
                        continue
                    }
                    var seen = Set<Edge>()
                    for run in binding.runs where run.railwayID == railwayID && run.direction == dir {
                        var previous: BoundStation?
                        var visited: Int?
                        for b in run.stops {
                            let stop = train.stops[b.timetableIndex]
                            if useSpans {
                                if let visited, b.timetableIndex != visited+1 {
                                    let safeDirect = previous.map { a in
                                        a.timetableIndex == visited && allowed.contains(Edge(from:a.stationIndex,to:b.stationIndex)) &&
                                            measuredAdjacent(train,a,b,binding:binding,knownStationBases:knownStationBases,period:period)
                                    } ?? false
                                    if !safeDirect {
                                    previous = nil
                                    draft.diagnostics.append("\(train.number) 非连续绑定，未跨越")
                                    }
                                }
                                visited = b.timetableIndex
                                if stop.note == "推定" || (stop.arrivalTime.status == .unknown && stop.departureTime.status == .unknown) {
                                    if stop.business || stop.arrivalTime.isInvalid || stop.departureTime.isInvalid ||
                                        stop.hasStop || stop.station == train.origin || stop.station == train.destination {
                                        previous = nil
                                        draft.diagnostics.append("\(train.number) \(stop.station) 停车性质不明，未跨越")
                                    }
                                    // Do not use estimated timestamps as measured observations.
                                    continue
                                }
                            }
                            guard let a = previous else { previous = b; continue }
                            previous = b
                            let key = Edge(from: a.stationIndex, to: b.stationIndex)
                            let direct = allowed.contains(key) && measuredAdjacent(train,a,b,binding:binding,knownStationBases:knownStationBases,period:period)
                            guard direct || useSpans,
                                  let lower = positions[a.stationIndex], let upper = positions[b.stationIndex], upper > lower,
                                  train.stops[a.timetableIndex].note != "推定", train.stops[b.timetableIndex].note != "推定",
                                  let o = observation(train, a, b, run, period) else {
                                draft.diagnostics.append("\(train.number) \(a.stationID)→\(b.stationID) 跨站、缺测或时差无效")
                                continue
                            }
                            if seen.insert(key).inserted {
                                if direct { samples[key, default: []].append(o) }
                                if useSpans { legs.append(.init(from: lower, to: upper, observation: o)) }
                            }
                        }
                    }
                }
                draft.total += order.count
                let hasGaps = legs.contains { $0.to-$0.from > 1 }
                let joint = hasGaps ? SpanRulerFit.estimate(legs, stations: indices.count, cutoff: cutoff) : nil
                let spanLegs = joint?.used.filter { $0.to-$0.from > 1 } ?? []
                if hasGaps {
                    let n = legs.filter { $0.to-$0.from > 1 }.count
                    let label = down ? "下行" : "上行"
                    draft.diagnostics.append("\(grade) \(label) 跨站使用 \(spanLegs.count)/\(n) 条。按缺站通过估计，每对至少 3 趟。")
                    if joint == nil { draft.diagnostics.append("跨站支持不足、不可辨识或求解失败，仅采用相邻站实测。") }
                }
                let eligible = order.filter { (samples[$0]?.count ?? 0) >= 3 }
                let fits = joint == nil ? SmartRulerFit.estimate(eligible.map { samples[$0]! }, method: method, cutoff: cutoff) : nil
                var index = 0
                var rowIndices = [Int:Int]()
                var crossings = Array(repeating: 0, count: indices.count)
                for leg in spanLegs { crossings[leg.from] += 1; crossings[leg.to] -= 1 }
                var count = 0
                for (position,edge) in order.enumerated() {
                    count += crossings[position]
                    let from = railway.stations[edge.from].name, to = railway.stations[edge.to].name
                    let data = samples[edge] ?? []
                    let fit: SmartRulerFit.Estimate
                    if let joint {
                        guard let value = joint.intervals[position] else {
                            draft.diagnostics.append("\(grade) \(from)→\(to) · 缺少独立观测，不能拆分")
                            continue
                        }
                        fit = value
                    } else if data.count >= 3, let fits {
                        fit = fits[index]
                        index += 1
                    } else {
                        let reason = data.count < 3 ? "仅 \(data.count) 条样本" : "秩不足、无有效正解或未收敛"
                        draft.diagnostics.append("\(grade) \(from)→\(to) · \(reason)")
                        continue
                    }
                    rowIndices[position] = draft.rows.count
                    let interval = RulerInterval(from: from, to: to, runtime: joint == nil ? Int(fit.runtime.rounded()) : AllowanceGrid.second.seconds(fit.runtime),
                                                 startAllowance: grid.seconds(fit.start), stopAllowance: grid.seconds(fit.stop))
                    draft.rows.append(.init(grade: grade, down: down, observations: data, interval: interval,
                                             fittedStart: fit.start, fittedStop: fit.stop, spanCount: count))
                }
                for leg in spanLegs {
                    if let first = rowIndices[leg.from], let last = rowIndices[leg.to-1],
                       last-first+1 == leg.to-leg.from {
                        draft.spans.append(.init(first:first,last:last,sample:leg.observation))
                    } else {
                        draft.diagnostics.append("\(leg.observation.number) 跨站总量参与拟合，缺段无法复算分段残差")
                    }
                }
            }
        }
        return draft
    }

    @MainActor
    func apply(to session: DocumentSession) -> Bool {
        let chosen = rows.filter(\.include)
        guard session.documentID == documentID, session.revision == revision, !chosen.isEmpty,
              chosen.allSatisfy({ accepts($0) }),
              let i = session.document.railways.firstIndex(where: { $0.id == railwayID }) else { return false }
        let groups = Dictionary(grouping: chosen, by: \.rulerKey)
        var existing = Set(session.document.railways[i].rulers.map(\.name))
        let rulers = groups.keys.sorted().map { grade in
            let base = "推定 · " + grade
            var name = base, suffix = 1
            while !existing.insert(name).inserted { suffix += 1; name = "\(base) (\(suffix))" }
            return Ruler(name: name, intervals: groups[grade]!.map(\.interval), different: true)
        }
        return session.performTransaction(.init("智能标尺推定")) { doc in
            doc.railways[i].rulers.append(contentsOf: rulers)
            return .changed
        }
    }
}
