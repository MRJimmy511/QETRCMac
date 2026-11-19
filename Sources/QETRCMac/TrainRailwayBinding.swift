import Foundation

/// Compatibility projection; the records belong to the caller's snapshot.
struct RailwayTrainRun {
    var railwayName: String
    var stops: [(index: Int, stop: TimetableStop)]
}

enum TrainRailwayBinding {
    /// Pure binding graph. Clock validity remains the responsibility of S3
    /// consumers and never changes station topology or declared endpoints.
    static func bind(document: DiagramDocument) -> DocumentBindingResult {
        var result = DocumentBindingResult()
        var assigned: [UUID: [(path: TrainPath, order: Int, tie: Int)]] = [:]
        var ambiguous = Set<UUID>()
        let byName = Dictionary(grouping: document.trains, by: \.number)
        let ids = Set(document.trains.map(\.id))
        for path in document.paths {
            for reference in path.trainReferences {
                switch reference {
                case let .resolved(trainID, _, order):
                    if ids.contains(trainID) {
                        let tie = assigned[trainID, default: []].count
                        assigned[trainID, default: []].append((path, order ?? tie, tie))
                    }
                    else { result.diagnostics.append(.init(code: .missingTrain, trainID: trainID, pathID: path.id, message: "径路引用的列车对象不存在")) }
                case let .named(name):
                    let matches = byName[name] ?? []
                    if matches.count == 1 {
                        let id = matches[0].id, tie = assigned[matches[0].id, default: []].count
                        assigned[id, default: []].append((path, tie, tie))
                    }
                    else if matches.isEmpty { result.diagnostics.append(.init(code: .missingTrain, pathID: path.id, message: "径路引用不存在的全车次：\(name)")) }
                    else {
                        for train in matches { ambiguous.insert(train.id) }
                        result.diagnostics.append(.init(code: .ambiguousTrain, pathID: path.id, message: "全车次不唯一，拒绝猜测径路成员：\(name)"))
                    }
                case let .unresolved(name, reason):
                    // Import failures are sticky. A later new object with the
                    // same spelling must not silently acquire the old relation.
                    for train in byName[name] ?? [] { ambiguous.insert(train.id) }
                    result.diagnostics.append(.init(code: reason == .ambiguous ? .ambiguousTrain : .missingTrain, pathID: path.id, message: "保留未解析的原始径路引用，未自动重新匹配：\(name)"))
                }
            }
        }
        for train in document.trains {
            if ambiguous.contains(train.id) {
                result.trains[train.id] = .init(mode: .ambiguous, diagnostics: [.init(code: .ambiguousTrain, trainID: train.id, message: "存在无法唯一解析的径路引用")])
            } else if let paths = assigned[train.id], !paths.isEmpty {
                var bound = TrainBindingResult(mode: .explicit)
                let ordered = paths.sorted(by: { $0.order == $1.order ? $0.tie < $1.tie : $0.order < $1.order })
                bound.assignedPathIDs = ordered.map { $0.path.id }
                for entry in ordered {
                    let next = bindExplicit(train: train, path: entry.path, railways: document.railways)
                    bound.runs += next.runs; bound.segments += next.segments; bound.diagnostics += next.diagnostics
                }
                result.trains[train.id] = bound
            } else {
                var bound = TrainBindingResult(mode: .automatic)
                if document.options.maxPassedStations >= 0 {
                    for railway in document.railways {
                        let next = bindAutomatic(train: train, railway: railway, maximum: document.options.maxPassedStations)
                        bound.runs += next.runs; bound.diagnostics += next.diagnostics
                        bound.isolatedStations += next.isolatedStations
                    }
                }
                result.trains[train.id] = bound
            }
        }
        result.diagnostics += document.trains.flatMap { result.trains[$0.id]?.diagnostics ?? [] }
        return result
    }

    static func pathRuns(for train: Train, path: TrainPath, railways: [Railway]) -> [RailwayTrainRun] {
        bindExplicit(train: train, path: path, railways: railways).runs.compactMap { run in
            guard let railway = railways.first(where: { $0.id == run.railwayID }) else { return nil }
            return RailwayTrainRun(railwayName: railway.name, stops: run.stops.map { ($0.timetableIndex, train.stops[$0.timetableIndex]) })
        }
    }

    /// Frozen Qt uses exact names first, then Railway::stationByGeneralName.
    /// A bare railway name contains a fielded query, not the reverse.
    static func stationIndex(named name: String, on railway: Railway, exact: Bool = false) -> Int? {
        let query = stationName(name)
        let exactMatches = railway.stations.indices.filter { stationName(railway.stations[$0].name) == query }
        if exactMatches.count == 1 { return exactMatches[0] }
        if exactMatches.count > 1 || exact { return nil }
        let matches = railway.stations.indices.filter {
            let candidate = stationName(railway.stations[$0].name)
            return candidate.station == query.station && (candidate.field == query.field || candidate.field.isEmpty)
        }
        return matches.count == 1 ? matches[0] : nil
    }
    private struct Name: Equatable, Hashable { var station: String; var field: String }
    private static func stationName(_ string: String) -> Name {
        let parts = string.components(separatedBy: "::")
        return Name(station: parts.first ?? "", field: parts.count > 1 ? parts[1] : "")
    }
    private static func uniqueStations(_ railway: Railway) -> Bool {
        Set(railway.stations.map { stationName($0.name) }).count == railway.stations.count
    }
    private static func via(_ station: Station, _ direction: Int) -> Bool {
        let mask = station.direction ?? 3
        return direction == 0 ? mask == 1 || mask == 3 : direction == 1 ? mask == 2 || mask == 3 : false
    }
    private static func intersects(_ a: Station, _ b: Station) -> Bool { ((a.direction ?? 3) & (b.direction ?? 3)) != 0 }
    private static func gapDirection(_ railway: Railway, _ a: Int, _ b: Int) -> Int { railway.stations[a].kilometer <= railway.stations[b].kilometer ? 0 : 1 }
    private static func bound(_ trainIndex: Int, _ railIndex: Int, _ railway: Railway) -> BoundStation {
        .init(timetableIndex: trainIndex, stationID: railway.stations[railIndex].id, stationIndex: railIndex)
    }
    /// Directional chain, excluding one-way stations not traversable that way.
    private static func stationsBetween(_ railway: Railway, _ a: Int, _ b: Int) -> Int {
        func traverse(_ direction: Int) -> (found: Bool, count: Int) {
            guard via(railway.stations[a], direction) else { return (false, 0) }
            let step = direction == 0 ? 1 : -1
            var index = a + step, count = 0
            while railway.stations.indices.contains(index) {
                if via(railway.stations[index], direction) {
                    if index == b { return (true, count) }; count += 1
                }
                index += step
            }
            return (false, count)
        }
        let direction = gapDirection(railway, a, b), forward = traverse(gapDirection(railway, a, b))
        return forward.found ? forward.count : traverse(1 - direction).count
    }

    private static func bindAutomatic(train: Train, railway: Railway, maximum: Int) -> TrainBindingResult {
        var result = TrainBindingResult(mode: .automatic)
        guard uniqueStations(railway) else {
            result.diagnostics.append(.init(code: .ambiguousStation, trainID: train.id, message: "线路 \(railway.name) 中站名身份重复，拒绝猜测")); return result
        }
        var line = BoundTrainRun(trainID: train.id, railwayID: railway.id, direction: 2, stops: [])
        var last: Int?, passed = 0
        for index in train.stops.indices {
            var didBind = false
            if let current = stationIndex(named: train.stops[index].station, on: railway) {
                let currentStation = railway.stations[current]
                if line.stops.isEmpty {
                    line.stops.append(bound(index, current, railway)); didBind = true
                } else if let previous = last {
                    let previousStation = railway.stations[previous], direction = gapDirection(railway, previous, current)
                    if line.stops.count == 1 && (current == previous || !intersects(previousStation, currentStation) || !via(previousStation, direction)) {
                        line.stops.removeLast(); line.stops.append(bound(index, current, railway)); didBind = true
                        result.diagnostics.append(.init(code: .withdrawFirstBinding, trainID: train.id, message: "首站绑定因重复站或行别不匹配撤回"))
                    } else if via(currentStation, direction) {
                        if passed > maximum || (previous != current && stationsBetween(railway, previous, current) + passed > maximum) {
                            if line.stops.count >= 2 { result.runs.append(line) }
                            else {
                                if line.stops.count == 1 { result.isolatedStations.append(line) }
                                if !line.startLabel && !result.runs.isEmpty { result.runs[result.runs.count - 1].endLabel = true }
                            }
                            line = BoundTrainRun(trainID: train.id, railwayID: railway.id, direction: 2, stops: [bound(index, current, railway)])
                            didBind = true
                        } else if current == previous {
                            line.stops.append(bound(index, current, railway)); didBind = true
                        } else if line.direction != 2 && !intersects(previousStation, currentStation) {
                            result.runs.append(line)
                            let mask = currentStation.direction ?? 3
                            line = BoundTrainRun(trainID: train.id, railwayID: railway.id, direction: mask == 1 ? 0 : mask == 2 ? 1 : 2, stops: [bound(index, current, railway)])
                            didBind = true
                        } else if line.direction != 2 && line.direction != direction {
                            line.endLabel = false; result.runs.append(line)
                            line = BoundTrainRun(trainID: train.id, railwayID: railway.id, direction: direction, stops: [line.stops.last!, bound(index, current, railway)], startLabel: false)
                            didBind = true
                        } else {
                            line.direction = direction; line.stops.append(bound(index, current, railway)); didBind = true
                        }
                    }
                }
                if didBind { last = current; passed = 0 }
            }
            if !didBind {
                passed += 1
                result.diagnostics.append(.init(code: .unboundStation, trainID: train.id, message: "第 \(index + 1) 条时刻记录未绑定到 \(railway.name)"))
            }
        }
        if line.stops.count >= 2 { result.runs.append(line) }
        else if line.stops.count == 1 { result.isolatedStations.append(line) }
        return result
    }

    static func validate(path: TrainPath, railways: [Railway]) -> ValidatedTrainPath {
        var result = ValidatedTrainPath(isValid: true,
            segments: path.segments.map { .init(direction: $0.direction, mileage: $0.mileage) }, diagnostics: [])
        // Qt checkIsValid recomputes the persisted flag; an empty explicit path
        // is valid and still suppresses automatic binding.
        var startName = path.startStation
        for (index, segment) in path.segments.enumerated() {
            let candidates: [Railway]
            if let id = segment.railwayReference.resolvedID(in: railways) {
                candidates = railways.filter { $0.id == id }
            } else {
                candidates = []
            }
            guard candidates.count == 1, let railway = candidates.first, uniqueStations(railway),
                  let start = stationIndex(named: startName, on: railway, exact: true),
                  let end = stationIndex(named: segment.endStation, on: railway, exact: true),
                  railway.stations[start].kilometer != railway.stations[end].kilometer else {
                result.isValid = false
                result.diagnostics.append(.init(code: railways.filter({ $0.name == segment.railwayName }).count > 1 ? .ambiguousRailway : .invalidPath, pathID: path.id, segmentIndex: index, message: "径路区段线路或端点无效，整条径路不参与绑定"))
                return result
            }
            result.segments[index].railwayID = railway.id
            result.segments[index].startStationIndex = start
            result.segments[index].endStationIndex = end
            let direction = gapDirection(railway, start, end)
            guard via(railway.stations[start], direction), via(railway.stations[end], direction) else {
                result.isValid = false
                result.diagnostics.append(.init(code: .invalidSegment, pathID: path.id, segmentIndex: index, message: "径路端点不能通过区段方向"))
                return result
            }
            let a = railway.stations[start], b = railway.stations[end]
            let mileage = direction == 1 && a.counter != nil && b.counter != nil ? abs(a.counter! - b.counter!) : abs(a.kilometer - b.kilometer)
            result.segments[index].direction = direction
            result.segments[index].mileage = mileage
            startName = segment.endStation
        }
        return result
    }

    private struct ValidSegment { var railway: Railway; var start: Int; var end: Int; var direction: Int; var mileage: Double }
    private static func bindExplicit(train: Train, path: TrainPath, railways: [Railway]) -> TrainBindingResult {
        let validation = validate(path: path, railways: railways)
        var result = TrainBindingResult(mode: .explicit)
        result.diagnostics = validation.diagnostics.map { value in var value = value; value.trainID = train.id; return value }
        guard validation.isValid else {
            result.segments = validation.segments.enumerated().map { index, value in
                .init(pathID: path.id, segmentIndex: index, railwayID: value.railwayID, state: .invalid,
                      direction: value.direction, mileage: value.mileage, stops: [])
            }
            return result
        }
        let validated: [ValidSegment] = validation.segments.compactMap { segment in
            guard let railway = railways.first(where: { $0.id == segment.railwayID }),
                  let start = segment.startStationIndex, let end = segment.endStationIndex,
                  let mileage = segment.mileage else { return nil }
            return ValidSegment(railway: railway, start: start, end: end, direction: segment.direction, mileage: mileage)
        }
        var cursor = 0, matchedBefore = false
        for (index, segment) in validated.enumerated() {
            let oldCursor = cursor, railway = segment.railway
            let startMile = railway.stations[segment.start].kilometer, endMile = railway.stations[segment.end].kilometer
            var stops: [BoundStation] = []
            if cursor < train.stops.count {
                for record in cursor..<train.stops.count {
                    guard let station = stationIndex(named: train.stops[record].station, on: railway) else { continue }
                    let mile = railway.stations[station].kilometer
                    if segment.direction == 0 { if mile < startMile { continue }; if mile > endMile { break } }
                    else { if mile > startMile { continue }; if mile < endMile { break } }
                    stops.append(bound(record, station, railway)); cursor = record
                    if station == segment.end { break }
                }
            }
            let state: BoundPathSegment.State = stops.isEmpty ? .empty : stops.count == 1 ? .single : .line
            result.segments.append(.init(pathID: path.id, segmentIndex: index, railwayID: railway.id, state: state, direction: segment.direction, mileage: segment.mileage, stops: stops))
            if stops.count > 1 {
                var run = BoundTrainRun(trainID: train.id, railwayID: railway.id, pathID: path.id, segmentIndex: index, direction: segment.direction, stops: stops)
                if let previous = result.runs.lastIndex(where: { $0.railwayID == railway.id }), result.runs[previous].stops.last == stops.first, result.runs[previous].direction != segment.direction {
                    result.runs[previous].endLabel = false; run.startLabel = false
                }
                result.runs.append(run)
                if matchedBefore && stops.first?.stationIndex != segment.start { result.diagnostics.append(.init(code: .pathLateStart, trainID: train.id, pathID: path.id, segmentIndex: index, message: "径路区段起点缺少可绑定时刻记录")) }
                if stops.last?.timetableIndex != train.stops.indices.last && stops.last?.stationIndex != segment.end { result.diagnostics.append(.init(code: .pathEarlyStop, trainID: train.id, pathID: path.id, segmentIndex: index, message: "径路区段终点缺少可绑定时刻记录")) }
            } else if stops.count == 1 { cursor = oldCursor }
            if !stops.isEmpty { matchedBefore = true }
        }
        let nonempty = result.segments.indices.filter { !result.segments[$0].stops.isEmpty }
        if let first = nonempty.first, let last = nonempty.last {
            for index in first...last {
                let segment = result.segments[index]
                if segment.state == .empty { result.diagnostics.append(.init(code: .emptySegment, trainID: train.id, pathID: path.id, segmentIndex: index, message: "径路中间区段没有可绑定记录")) }
                else if segment.state == .single {
                    let endpoint = segment.stops[0].stationIndex
                    let suppress = first != last && ((index == first && endpoint == validated[index].end) || (index == last && endpoint == validated[index].start))
                    if !suppress { result.diagnostics.append(.init(code: .singleStation, trainID: train.id, pathID: path.id, segmentIndex: index, message: "径路区段只有一个绑定站，不能形成运行线")) }
                }
            }
        }
        return result
    }
}
