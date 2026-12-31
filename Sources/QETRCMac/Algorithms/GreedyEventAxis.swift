import Foundation

/// Frozen station/interval event-axis semantics. This is a derived calculation
/// input keyed by run identity, not train names, and owns no document state.
struct GreedyEventAxis {
    struct Event {
        var line: Int
        var time: Int64
        var direction: Int
        var position: Int // Qt Pre=1, Post=2, Both=3
        var append: Bool
    }
    enum IntervalConflict { case none, left(Event), right(Event), cover }
    var events: [Int: [Event]] = [:]
    let period: Int64
    let defaultGap: Int64
    var constraints: [Int: Int64] = [:]
    var headwayRules: RailwayHeadwayRules? = nil
    var lineTrains: [Int:(id:UUID,name:String)] = [:]

    /// Filter one service from an immutable event-axis snapshot. Event order
    /// and run identities of every other service are preserved exactly.
    func excludingTrain(_ id:UUID)->Self {
        let removed=Set(lineTrains.filter{$0.value.id==id}.keys)
        guard !removed.isEmpty else{return self}
        var copy=self
        copy.events=events.mapValues{$0.filter{!removed.contains($0.line)}}
        copy.lineTrains=lineTrains.filter{!removed.contains($0.key)}
        return copy
    }
    func shifted(_ time: Int64, _ offset: Int64) -> Int64 { let r = (time + offset) % period; return r < 0 ? r + period : r }
    func gap(_ first: Int64, _ last: Int64) -> Int64 { let d = last - first; return d < 0 ? d + period : d }
    func before(_ first: Int64, _ last: Int64) -> Bool {
        let diff = last - first
        return abs(diff) > period / 2 ? !(diff > 0) : diff > 0
    }
    func crossed(_ a: Int64, _ b: Int64, _ c: Int64, _ d: Int64) -> Bool {
        if a == b && c == d { return true }
        return before(a, b) != before(c, d) && ((a != b) == (c != d))
    }
    func minimum(_ first: Event, _ last: Event, single: Bool) -> Int64? {
        if let headwayRules { return headwayRules.minimum(first,last,single:single) }
        if !single && first.direction != last.direction { return nil }
        let base = (first.append ? 1 : 0) | (last.append ? 2 : 0) | (first.direction == 0 ? 4 : 0) | (last.direction == 0 ? 8 : 0)
        let cross = first.position & last.position
        func value(_ left: Int, _ right: Int) -> Int64 { constraints[base | left << 8 | right << 10] ?? defaultGap }
        if cross == 3 { return max(value(1, 1), value(2, 2)) }
        if first.position == 3 { return value(cross, last.position) }
        if last.position == 3 { return value(first.position, cross) }
        return value(first.position, last.position)
    }
    func conflict(station: Int, event: Event, single: Bool) -> Event? {
        let axis = events[station] ?? []
        let bound = max(180, headwayRules?.stationClearanceSeconds ?? 0, headwayRules?.trackingSeconds ?? 0, max(defaultGap, constraints.values.max() ?? 0))
        let left = shifted(event.time, -bound), right = shifted(event.time, bound)
        let split = axis.firstIndex { $0.time > event.time } ?? axis.count
        func conflicts(_ a: Event, _ b: Event) -> Bool {
            guard let limit = minimum(a, b, single: single) else { return false }
            return gap(a.time, b.time) < limit
        }
        let prefix = Array(axis[..<split].reversed())
        if left > event.time {
            for item in prefix where conflicts(item, event) { return item }
            for item in axis.reversed() {
                if item.time < left { break }; if conflicts(item, event) { return item }
            }
        } else {
            for item in prefix {
                if item.time < left { break }; if conflicts(item, event) { return item }
            }
        }
        let suffix = axis[split...]
        if right < event.time {
            for item in suffix where conflicts(event, item) { return item }
            for item in axis {
                if item.time > right { break }; if conflicts(event, item) { return item }
            }
        } else {
            for item in suffix {
                if item.time > right { break }; if conflicts(event, item) { return item }
            }
        }
        return nil
    }
    func interval(from: Int, to: Int, direction: Int, start: Int64, seconds: Int64, single: Bool, backward: Bool) -> IntervalConflict {
        let a = events[from] ?? [], b = events[to] ?? []
        let end = shifted(start, seconds), latter = direction == 0 ? 2 : 1, former = direction == 0 ? 1 : 2
        func check(_ event: Event) -> (Event?, Bool) {
            guard event.position & latter != 0,
                  let other = b.first(where: { $0.position & former != 0 && $0.line == event.line }) else { return (nil, false) }
            guard event.direction == direction || single else { return (nil, false) }
            return crossed(start, event.time, end, other.time) ? (other, false) : (nil, true)
        }
        var split = a.firstIndex { $0.time >= start } ?? a.count
        let reverseSplit = split
        if split < a.count && a[split].time == start {
            if check(a[split]).0 != nil { return .cover }; split += 1
        }
        let left = shifted(start, -seconds * 5), right = shifted(start, seconds * 5)
        let prefix = Array(a[..<reverseSplit].reversed())
        var leftItems: [Event]
        if left < start { leftItems = prefix.prefix { $0.time >= left }.map { $0 } }
        else { leftItems = prefix + a.reversed().prefix { $0.time >= left } }
        for item in leftItems {
            let (match, stop) = check(item)
            if let match { return .left(backward ? item : match) }; if stop { break }
        }
        let suffix = Array(a[split...])
        let rightItems = right > start ? Array(suffix.prefix { $0.time <= right }) : suffix + Array(a[..<split])
        for item in rightItems {
            let (match, stop) = check(item)
            if let match { return .right(backward ? match : item) }; if stop { break }
        }
        return .none
    }

    static func build(document: DiagramDocument, railway: Railway, excluding: UUID?, defaultGap: Int64, constraints: [Int: Int64], headwayRules: RailwayHeadwayRules? = nil, bindings:DocumentBindingResult?=nil) -> Self? {
        guard let period = TrainTimeCalculations.periodSeconds(document.options.periodHours), period <= Int64(Int32.max / 5),
              document.trains.allSatisfy({ $0.stops.allSatisfy { $0.arrivalTime.clock?.isValid(periodHours: document.options.periodHours) == true && $0.departureTime.clock?.isValid(periodHours: document.options.periodHours) == true } }) else { return nil }
        var result = Self(period: period, defaultGap: defaultGap, constraints: constraints,headwayRules:headwayRules)
        let graph = bindings ?? TrainRailwayBinding.bind(document: document), y = InterpolationGeometry.coefficients(on: railway)
        // A monotone ordinate permits one advancing lower bound per run.
        // Keep the original lookup for reordered or incomplete geometries.
        let ordered = y.compactMap{$0}
        let monotone = ordered.count == y.count && zip(ordered,ordered.dropFirst()).allSatisfy{$0 <= $1}
        var lineID = 0
        func general(_ a: String, _ b: String) -> Bool {
            let a = a.components(separatedBy: "::"), b = b.components(separatedBy: "::")
            let af = a.count > 1 ? a[1] : "", bf = b.count > 1 ? b[1] : ""
            return a[0] == b[0] && (af == bf || af.isEmpty || bf.isEmpty)
        }
        for train in document.trains where train.id != excluding {
            if Task.isCancelled {return nil}
            for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                lineID += 1
                result.lineTrains[lineID]=(train.id,train.number)
                let former = run.direction == 0 ? 1 : 2, latter = run.direction == 0 ? 2 : 1
                let forward = run.direction == 0
                let indices = forward ? Array(railway.stations.indices) : Array(railway.stations.indices.reversed())
                var cursor = 0
                for index in indices where (railway.stations[index].direction ?? 3) != 0 {
                    // Qt stationFromYCoeff uses directional lower_bound BEFORE
                    // testing station identity. Equal-y distinct stations can
                    // therefore have a calculated pass at the latter bound.
                    guard let yi=y[index] else {continue}
                    if !monotone {cursor=0}
                    while cursor<run.stops.count {
                        if let bound=y[run.stops[cursor].stationIndex], forward ? bound>=yi : bound<=yi {break}
                        cursor+=1
                    }
                    guard cursor<run.stops.count else {continue}
                    let position=cursor
                    let bound = run.stops[position]
                    if bound.stationIndex == index {
                        let stop = train.stops[bound.timetableIndex]
                        let first = position == 0, last = position == run.stops.count - 1
                        func append(_ time: Int64, _ pos: Int, _ attachment: Bool) {
                            result.events[index, default: []].append(.init(line: lineID, time: time, direction: run.direction, position: pos, append: attachment))
                        }
                        if stop.hasStop {
                            if !first { append(stop.arrivalTime.seconds!, former, true) }
                            if !last { append(stop.departureTime.seconds!, latter, true) }
                        } else if first && general(train.origin, stop.station) { append(stop.departureTime.seconds!, latter, true) }
                        else if last && general(train.destination, stop.station) { append(stop.arrivalTime.seconds!, former, true) }
                        else { append(stop.arrivalTime.seconds!, first ? latter : (last ? former : 3), false) }
                    } else if position > 0 {
                        let a = run.stops[position - 1], b = bound
                        guard let ya = y[a.stationIndex], let yb = y[b.stationIndex], ya != yb else { continue }
                        let first = train.stops[a.timetableIndex], last = train.stops[b.timetableIndex]
                        let duration = result.gap(first.departureTime.seconds!, last.arrivalTime.seconds!)
                        let offset = (Double(duration) * (yi - ya) / (yb - ya)).rounded()
                        guard offset.isFinite, offset >= Double(Int32.min), offset <= Double(Int32.max) else { return nil }
                        result.events[index, default: []].append(.init(line: lineID, time: result.shifted(first.departureTime.seconds!, Int64(offset)), direction: run.direction, position: 3, append: false))
                    }
                }
            }
        }
        for key in result.events.keys { result.events[key]!.sort { $0.time < $1.time } }
        return result
    }
}
