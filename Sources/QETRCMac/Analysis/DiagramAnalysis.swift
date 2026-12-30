import Foundation

struct Conflict: Identifiable, Hashable {
    enum Kind: String, Hashable { case station = "车站", interval = "区间", forbid = "天窗" }
    let id = UUID()
    var kind: Kind
    var location: String
    var firstTrain: String
    var secondTrain: String
    var gapSeconds: Int64
    var requiredGapSeconds: Int64
    var gap: Int { Int(gapSeconds / 60) }
    var requiredGap: Int { Int(requiredGapSeconds / 60) }
    /// Station alarm follows the selected station clearance, not a fixed value.
    var stationGapAlarm: Bool { kind == .station && gapSeconds < requiredGapSeconds }

    var message: String { "\(location)：\(firstTrain) 与 \(secondTrain) 间隔 \(gapSeconds) 秒（要求 ≥ \(requiredGapSeconds) 秒）" }
}

struct DiagramStatistics: Hashable {
    var trainCount: Int
    var visibleTrainCount: Int
    var stationCount: Int
    var conflictCount: Int
}

struct ValidationIssue: Identifiable, Hashable {
    enum Severity: String, Hashable { case warning = "警告", error = "错误" }
    let id = UUID()
    var severity: Severity
    var subject: String
    var message: String
}

struct IntervalCount: Identifiable, Hashable {
    var id: String { "\(from)→\(to)" }
    var direction: String
    var from: String
    var to: String
    var total: Int
    var byCategory: [String: Int]
}

struct IntervalPairCount: Identifiable, Hashable {
    var id: String { station }
    var station: String
    var total: Int
    var startCount: Int
    var endCount: Int
    var startEndCount: Int
    var trains: [IntervalPairTrain]
    var trainNumbers: [String] { trains.map(\.number) }
}

struct IntervalPairTrain: Hashable {
    var number: String
    var departureSeconds: Int64
    var arrivalSeconds: Int64
    var departure: Int { Int(departureSeconds / 60) }
    var arrival: Int { Int(arrivalSeconds / 60) }
    var dayOffset: Int
    var isStarting: Bool
    var isTerminal: Bool
}

enum EventDirection: Int, Hashable {
    case down = 0, up = 1
    var title: String { self == .down ? "下行" : "上行" }
}

enum StationActivity: String, Hashable {
    case arrival = "到达", departure = "出发", pass = "通过"
}

struct SectionEvent: Identifiable, Hashable {
    let direction: EventDirection
    let id = UUID()
    var train: String
    var from: String
    var to: String
    var departureSeconds: Int64
    var arrivalSeconds: Int64
    var departure: Int { Int(departureSeconds / 60) }
    var arrival: Int { Int(arrivalSeconds / 60) }
}

struct StationEvent: Identifiable, Hashable {
    let direction: EventDirection
    let activity: StationActivity
    let id = UUID()
    var train: String
    var station: String
    var kind: String { activity.rawValue }
    var timeSeconds: Int64
    var time: Int { Int(timeSeconds / 60) }
}

enum DiagramAnalysis {
    /// Finds same-station occupation and same-direction interval headway conflicts.
    /// Times are normalised across midnight before comparison.
    static func conflicts(in document: DiagramDocument, minimumStationGap: Int = 2, minimumIntervalGap: Int = 3,
                          bindings: DocumentBindingResult? = nil) -> [Conflict] {
        guard let period = TrainTimeCalculations.periodSeconds(document.options.periodHours),
              minimumStationGap >= 0, minimumIntervalGap >= 0,
              minimumStationGap <= Int.max / 60, minimumIntervalGap <= Int.max / 60 else { return [] }
        let graph = bindings ?? TrainRailwayBinding.bind(document: document)
        var result: [Conflict] = []
        var stationEvents: [String: [(time: Int64, train: String, trainID: UUID)]] = [:]
        var intervalEvents: [String: [(time: Int64, train: String, trainID: UUID)]] = [:]
        var labels: [String: String] = [:]
        var seenStations = Set<String>()
        for railway in document.railways {
            for train in document.trains where train.visible {
                let stops = normalised(train.stops, periodHours: document.options.periodHours)
                guard stops.count == train.stops.count else { continue }
                for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                    for mapped in run.stops {
                        guard stops.indices.contains(mapped.timetableIndex), railway.stations.indices.contains(mapped.stationIndex) else { continue }
                        let key = "\(railway.id):\(mapped.stationIndex)"
                        let occurrence = "\(key):\(train.id):\(mapped.timetableIndex)"
                        guard seenStations.insert(occurrence).inserted else { continue }
                        labels[key] = railway.stations[mapped.stationIndex].name
                        let stop = stops[mapped.timetableIndex]
                        stationEvents[key, default: []].append((stop.arrivalSeconds, train.number, train.id))
                        if stop.departureSeconds != stop.arrivalSeconds { stationEvents[key, default: []].append((stop.departureSeconds, train.number, train.id)) }
                    }
                    for (first, last) in zip(run.stops, run.stops.dropFirst()) {
                        guard stops.indices.contains(first.timetableIndex), stops.indices.contains(last.timetableIndex),
                              railway.stations.indices.contains(first.stationIndex), railway.stations.indices.contains(last.stationIndex) else { continue }
                        let from = railway.stations[first.stationIndex].name, to = railway.stations[last.stationIndex].name
                        let key = "\(railway.id):\(first.stationIndex)→\(last.stationIndex)"
                        labels[key] = "\(from)→\(to)"
                        let departure = stops[first.timetableIndex].departureSeconds, arrival = stops[last.timetableIndex].arrivalSeconds
                        intervalEvents[key, default: []].append((departure, train.number, train.id))
                        for window in railway.forbids where window.from == from && window.to == to {
                            guard window.start >= 0, window.end >= 0,
                                  window.start <= Int.max / 60, window.end <= Int.max / 60 else { continue }
                            let start = Int64(window.start) * 60, rawEnd = Int64(window.end) * 60
                            let (wrappedEnd, overflow) = rawEnd.addingReportingOverflow(period)
                            guard rawEnd >= start || !overflow else { continue }
                            let end = rawEnd >= start ? rawEnd : wrappedEnd
                            if departure < end && arrival > start {
                                result.append(Conflict(kind: .forbid, location: "\(window.name)：\(from)→\(to)", firstTrain: train.number, secondTrain: "天窗", gapSeconds: 0, requiredGapSeconds: 0))
                            }
                        }
                    }
                }
            }
        }
        for (key, events) in stationEvents { result += compare(events, kind: .station, location: labels[key] ?? "", requiredGap: minimumStationGap) }
        for (key, events) in intervalEvents { result += compare(events, kind: .interval, location: labels[key] ?? "", requiredGap: minimumIntervalGap) }
        return result.sorted { $0.gapSeconds < $1.gapSeconds }
    }

    static func statistics(for document: DiagramDocument, bindings: DocumentBindingResult? = nil) -> DiagramStatistics {
        DiagramStatistics(trainCount: document.trains.count, visibleTrainCount: document.trains.filter(\.visible).count,
                          stationCount: document.railway.stations.count, conflictCount: conflicts(in: document, bindings: bindings).count)
    }

    static func validate(_ document: DiagramDocument) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if TrainTimeCalculations.periodSeconds(document.options.periodHours) == nil {
            issues.append(.init(severity: .error, subject: "运行图周期", message: "周期无效，已保留原值；依赖周期的计算不可执行。"))
        }
        for railway in document.railways {
            var seen = Set<String>(); var lastMileage = -Double.infinity
            for station in railway.stations {
                if !seen.insert(station.name).inserted { issues.append(ValidationIssue(severity: .warning, subject: railway.name, message: "车站 \(station.name) 重复。")) }
                if station.kilometer < lastMileage { issues.append(ValidationIssue(severity: .error, subject: railway.name, message: "车站 \(station.name) 里程小于前一站。")) }
                lastMileage = station.kilometer
            }
        }
        let hasRailways = !document.railways.isEmpty
        for train in document.trains {
            for stop in train.stops where stop.arrivalTime.clock?.isValid(periodHours: document.options.periodHours) != true || stop.departureTime.clock?.isValid(periodHours: document.options.periodHours) != true {
                issues.append(.init(severity: .error, subject: train.number, message: "\(stop.station) 存在未知、非法或周期外时刻；未按午夜参与计算。"))
            }
            if train.stops.isEmpty { issues.append(ValidationIssue(severity: .warning, subject: train.number, message: "时刻表为空。")); continue }
            let normalised = normalised(train.stops, periodHours: document.options.periodHours)
            for (raw, checked) in zip(train.stops, normalised) where raw.arrival != checked.arrival {
                issues.append(ValidationIssue(severity: .warning, subject: train.number, message: "\(raw.station) 时刻跨日，已按次日处理。"))
            }
            for stop in train.stops where hasRailways && !document.railways.contains(where: { TrainRailwayBinding.stationIndex(named: stop.station, on: $0) != nil }) {
                issues.append(ValidationIssue(severity: .warning, subject: train.number, message: "\(stop.station) 未在线路中定义。"))
            }
        }
        for path in document.paths {
            var current = path.startStation
            if !path.segments.isEmpty && current.isEmpty { issues.append(ValidationIssue(severity: .error, subject: path.name, message: "径路缺少起点站。")) }
            for (index, segment) in path.segments.enumerated() {
                let candidates = document.railways.filter { $0.id == segment.railwayReference.resolvedID(in: document.railways) }
                guard candidates.count == 1, let railway = candidates.first else {
                    issues.append(ValidationIssue(severity: .error, subject: path.name, message: "第 \(index + 1) 段引用了不存在的线路 \(segment.railwayName)。")); continue
                }
                if TrainRailwayBinding.stationIndex(named: current, on: railway, exact: true) == nil { issues.append(ValidationIssue(severity: .error, subject: path.name, message: "第 \(index + 1) 段起点 \(current) 不在线路 \(railway.name) 上。")) }
                if TrainRailwayBinding.stationIndex(named: segment.endStation, on: railway, exact: true) == nil { issues.append(ValidationIssue(severity: .error, subject: path.name, message: "第 \(index + 1) 段终点 \(segment.endStation) 不在线路 \(railway.name) 上。")) }
                current = segment.endStation
            }
            for ruler in path.rulers where ruler.rulerNames.count != path.segments.count {
                issues.append(ValidationIssue(severity: .warning, subject: path.name, message: "径路标尺 \(ruler.name) 的分段数与径路不一致。"))
            }
        }
        return issues
    }

    static func intervalCounts(on railway: Railway, trains: [Train], paths: [TrainPath] = [],
                               allRailways: [Railway] = [], maxPassedStations: Int = 3,
                               bindings: DocumentBindingResult? = nil) -> [IntervalCount] {
        let graph = bindings ?? bindingGraph(trains: trains, paths: paths, railways: allRailways.isEmpty ? [railway] : allRailways, maximum: maxPassedStations)
        let downStations = stationNames(on: railway, direction: 1)
        let upStations = stationNames(on: railway, direction: -1)
        let downKeys = zip(downStations, downStations.dropFirst()).map { "\($0)→\($1)" }
        let upKeys = zip(upStations, upStations.dropFirst()).map { "\($0)→\($1)" }
        let keys = downKeys + upKeys
        var counts: [String: [String: Int]] = [:]
        for key in keys { counts[key] = [:] }
        // Qt's sectionTrainCount reads bound train lines, including lines
        // hidden from the current page. Visibility is a drawing choice.
        for train in trains {
            for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                for interval in traversedIntervals(on: railway, run: run) {
                    let key = "\(interval.from)→\(interval.to)"
                    if counts[key] != nil { counts[key]?[train.category, default: 0] += 1 }
                }
            }
        }
        return keys.enumerated().map { index, key in
            let parts = key.split(separator: "→", maxSplits: 1).map(String.init)
            let types = counts[key] ?? [:]
            return IntervalCount(direction: index < downKeys.count ? "下行" : "上行",
                                 from: parts[0], to: parts[1], total: types.values.reduce(0, +), byCategory: types)
        }
    }

    /// Qt's 区间对数 requires an actual timetable record at both endpoints.
    /// It therefore differs from the section count, which includes trains
    /// passing an unlisted intermediate station.
    static func intervalPairCounts(on railway: Railway, trains: [Train], centerStation: String,
                                   asSource: Bool, passengerStationsOnly: Bool = false,
                                   freightStationsOnly: Bool = false, businessOnly: Bool = false,
                                   stopOnly: Bool = false, category: String? = nil,
                                   paths: [TrainPath] = [], allRailways: [Railway] = [],
                                   maxPassedStations: Int = 3, periodHours: Int = 24,
                                   bindings: DocumentBindingResult? = nil) -> [IntervalPairCount] {
        let graph = bindings ?? bindingGraph(trains: trains, paths: paths, railways: allRailways.isEmpty ? [railway] : allRailways, maximum: maxPassedStations)
        var counts: [String: IntervalPairCount] = [:]
        for station in railway.stations {
            counts[station.name] = IntervalPairCount(station: station.name, total: 0,
                                                     startCount: 0, endCount: 0, startEndCount: 0,
                                                     trains: [])
        }
        guard counts[centerStation] != nil, let period = TrainTimeCalculations.periodSeconds(periodHours) else { return [] }
        for train in trains where category == nil || train.category == category {
            for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                let ordered = asSource ? run.stops : Array(run.stops.reversed())
                var center: TimetableStop?
                for mapped in ordered {
                    guard train.stops.indices.contains(mapped.timetableIndex), railway.stations.indices.contains(mapped.stationIndex) else { continue }
                    let stop = train.stops[mapped.timetableIndex]
                    let station = railway.stations[mapped.stationIndex]
                    if station.name == centerStation { center = stop; continue }
                    guard let center,
                          (!passengerStationsOnly || station.passenger == true),
                          (!freightStationsOnly || station.freight == true) else { continue }
                    let from = asSource ? center : stop
                    let to = asSource ? stop : center
                    let startsHere = from.station == train.origin
                    let endsHere = to.station == train.destination
                    let fromStopped = from.hasStop
                    let toStopped = to.hasStop
                    guard (!businessOnly || (from.business && to.business)),
                          (!stopOnly || ((fromStopped || startsHere) && (toStopped || endsHere))),
                          let departure = from.departureTime.clock, let arrivalClock = to.arrivalTime.clock,
                          let elapsed = departure.forwardWithinPeriod(to: arrivalClock, periodHours: periodHours)?.seconds,
                          let rawDeparture = departure.secondsSinceStart, let rawArrival = arrivalClock.secondsSinceStart else { continue }
                    guard var count = counts[station.name] else { continue }
                    count.total += 1
                    if startsHere { count.startCount += 1 }
                    if endsHere { count.endCount += 1 }
                    if startsHere && endsHere { count.startEndCount += 1 }
                    let arrival = rawDeparture + elapsed
                    count.trains.append(IntervalPairTrain(number: train.number, departureSeconds: rawDeparture,
                                                          arrivalSeconds: arrival, dayOffset: Int((arrival - rawArrival) / period),
                                                          isStarting: startsHere, isTerminal: endsHere))
                    counts[station.name] = count
                }
            }
        }
        return railway.stations.compactMap { counts[$0.name] }
    }

    /// Compatibility projection of the shared graph; it never resolves station
    /// names or chooses a preferred path independently.
    static func boundTimetableRuns(of train: Train, on railway: Railway,
                                   paths: [TrainPath], allRailways: [Railway],
                                   maxPassedStations: Int, bindings: DocumentBindingResult? = nil) -> [[TimetableStop]] {
        let graph = bindings ?? bindingGraph(trains: [train], paths: paths,
                                             railways: allRailways.isEmpty ? [railway] : allRailways,
                                             maximum: maxPassedStations)
        return (graph.trains[train.id]?.runs ?? []).filter { $0.railwayID == railway.id }
            .map { $0.timetableStops(in: train) }
    }

    static func bindingGraph(trains: [Train], paths: [TrainPath], railways: [Railway], maximum: Int) -> DocumentBindingResult {
        var document = DiagramDocument(title: "绑定投影", railways: railways, pages: [], trains: trains)
        document.paths = paths; document.options.maxPassedStations = maximum
        return TrainRailwayBinding.bind(document: document)
    }

    /// Canonical directional intervals come from mapped station occurrences.
    /// Clock status is deliberately irrelevant to this topological projection.
    static func traversedIntervals(on railway: Railway, run: BoundTrainRun) -> [(from: String, to: String)] {
        guard run.railwayID == railway.id, run.direction == 0 || run.direction == 1 else { return [] }
        let mask = run.direction == 0 ? 1 : 2
        let indices = railway.stations.indices.filter { ((railway.stations[$0].direction ?? 3) & mask) != 0 }
        let chain = run.direction == 0 ? indices : Array(indices.reversed())
        var result: [(String, String)] = []
        for (from, to) in zip(run.stops, run.stops.dropFirst()) {
            guard let first = chain.firstIndex(of: from.stationIndex), let last = chain.firstIndex(of: to.stationIndex), first < last else { continue }
            for index in first..<last { result.append((railway.stations[chain[index]].name, railway.stations[chain[index + 1]].name)) }
        }
        return result
    }

    /// Qt's railway creates a separate interval chain for each direction.
    /// One-way stations are omitted from the opposite chain.
    static func stationNames(on railway: Railway, direction: Int) -> [String] {
        let mask = direction >= 0 ? 1 : 2
        let names = railway.stations.filter { (($0.direction ?? 3) & mask) != 0 }.map(\.name)
        return direction >= 0 ? names : Array(names.reversed())
    }

    /// A bound train line spans every directional railway interval between
    /// its timetable endpoints, even when non-stop stations are unlisted.
    static func traversedIntervals(on railway: Railway, stops: [TimetableStop]) -> [(from: String, to: String)] {
        let train = Train(number: "绑定投影", category: "", origin: "", destination: "", color: .clear, stops: stops)
        let graph = bindingGraph(trains: [train], paths: [], railways: [railway], maximum: Int.max)
        return (graph.trains[train.id]?.runs ?? []).flatMap { traversedIntervals(on: railway, run: $0) }
    }

    static func sectionEvents(on railway: Railway, trains: [Train], at kilometer: Double, periodHours: Int = 24,
                              paths: [TrainPath] = [], allRailways: [Railway] = [], maxPassedStations: Int = 3,
                              bindings: DocumentBindingResult? = nil, direction: EventDirection? = nil) -> [SectionEvent] {
        let stations = railway.stations
        guard let index = Array(zip(stations, stations.dropFirst())).firstIndex(where: { min($0.kilometer, $1.kilometer) <= kilometer && kilometer <= max($0.kilometer, $1.kilometer) }) else { return [] }
        let graph = bindings ?? bindingGraph(trains: trains, paths: paths, railways: allRailways.isEmpty ? [railway] : allRailways, maximum: maxPassedStations)
        var events: [SectionEvent] = []
        for train in trains {
            let stops = normalised(train.stops, periodHours: periodHours)
            guard stops.count == train.stops.count else { continue }
            for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                guard let travel = EventDirection(rawValue: run.direction),
                      direction == nil || direction == travel else { continue }
                for (first, last) in zip(run.stops, run.stops.dropFirst()) {
                    let i = first.stationIndex, j = last.stationIndex
                    guard min(i,j) <= index, max(i,j) > index,
                          stations.indices.contains(i), stations.indices.contains(j),
                          stops.indices.contains(first.timetableIndex), stops.indices.contains(last.timetableIndex) else { continue }
                    events.append(SectionEvent(direction: travel, train: train.number, from: stations[i].name, to: stations[j].name,
                                               departureSeconds: stops[first.timetableIndex].departureSeconds, arrivalSeconds: stops[last.timetableIndex].arrivalSeconds))
                }
            }
        }
        return events.sorted { $0.departureSeconds < $1.departureSeconds }
    }

    // Preserve the legacy clock-record projection for existing consumers.
    // The station event panel follows TrainLine's incoming/outgoing run semantics.
    enum StationEventMode { case recorded, traffic }

    static func stationEvents(on railway: Railway, trains: [Train], station: String, periodHours: Int = 24,
                              paths: [TrainPath] = [], allRailways: [Railway] = [], maxPassedStations: Int = 3,
                              bindings: DocumentBindingResult? = nil, mode: StationEventMode = .recorded,
                              direction: EventDirection? = nil, activity: StationActivity? = nil) -> [StationEvent] {
        guard let stationIndex = TrainRailwayBinding.stationIndex(named: station, on: railway, exact: true) else { return [] }
        let graph = bindings ?? bindingGraph(trains: trains, paths: paths, railways: allRailways.isEmpty ? [railway] : allRailways, maximum: maxPassedStations)
        var events: [StationEvent] = []
        for train in trains {
            let stops = normalised(train.stops, periodHours: periodHours)
            guard stops.count == train.stops.count else { continue }
            var seen = [Int: Set<StationActivity>]()
            for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                guard let travel = EventDirection(rawValue: run.direction),
                      direction == nil || direction == travel else { continue }
                for (position, mapped) in run.stops.enumerated() where mapped.stationIndex == stationIndex {
                    let index = mapped.timetableIndex
                    guard stops.indices.contains(index) else { continue }
                    let stop = stops[index]
                    func add(_ kind: StationActivity) {
                        guard activity == nil || activity == kind,
                              seen[index, default: []].insert(kind).inserted else { return }
                        events.append(StationEvent(direction: travel, activity: kind, train: train.number,
                                                   station: station, timeSeconds: kind == .departure ? stop.departureSeconds : stop.arrivalSeconds))
                    }
                    let first = position == 0, last = position + 1 == run.stops.count
                    if mode == .recorded {
                        add(.arrival)
                        if stop.departureSeconds != stop.arrivalSeconds { add(.departure) }
                    } else if stop.departureSeconds != stop.arrivalSeconds {
                        if !first { add(.arrival) }
                        if !last { add(.departure) }
                    } else if first && stop.station == train.origin {
                        add(.departure)
                    } else if last && stop.station == train.destination {
                        add(.arrival)
                    } else {
                        add(.pass)
                    }
                }
            }
        }
        return events.sorted { $0.timeSeconds < $1.timeSeconds }
    }

    static func normalised(_ stops: [TimetableStop], periodHours: Int = 24) -> [ExpandedTimetableStop] {
        TrainTimeCalculations.expand(stops, periodHours: periodHours) ?? []
    }

    private static func compare(_ events: [(time: Int64, train: String, trainID: UUID)], kind: Conflict.Kind, location: String, requiredGap: Int) -> [Conflict] {
        let sorted = events.sorted { $0.time < $1.time }
        return zip(sorted, sorted.dropFirst()).compactMap { first, second in
            let gap = second.time - first.time
            guard first.trainID != second.trainID, gap < Int64(requiredGap) * 60 else { return nil }
            return Conflict(kind: kind, location: location, firstTrain: first.train, secondTrain: second.train, gapSeconds: gap, requiredGapSeconds: Int64(requiredGap) * 60)
        }
    }
}

enum RulerScheduler {
    /// Creates a through timetable from a selected ruler. Existing first-stop time is
    /// retained and every following station is calculated from the ruler runtime.
    @discardableResult
    static func apply(ruler: Ruler, to train: inout Train, periodHours: Int = 24) -> Bool {
        guard let first = train.stops.first, let departure = first.departureTime.clock,
              departure.isValid(periodHours: periodHours) else { return false }
        var result = [first]
        var current = departure
        var station = first.station
        var visited = Set<String>()
        while let interval = ruler.intervals.first(where: { $0.from == station }) {
            guard visited.insert(station).inserted, interval.runtime >= 0, interval.stopAllowance >= 0,
                  let arrival = current.shifted(bySeconds: Int64(interval.runtime), periodHours: periodHours),
                  let next = arrival.shifted(bySeconds: Int64(interval.stopAllowance), periodHours: periodHours) else { return false }
            result.append(TimetableStop(station: interval.to, arrivalTime: .init(arrival), departureTime: .init(next)))
            current = next
            station = interval.to
            if result.count > ruler.intervals.count + 1 { break }
        }
        guard result.count > 1 else { return false }
        train.stops = result
        train.origin = result.first?.station ?? train.origin
        train.destination = result.last?.station ?? train.destination
        return true
    }
}
