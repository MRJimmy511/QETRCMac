import Foundation

/// Frozen TrainLine::detectPassStationTimes + timetableInterpolationSimple.
/// Existing records are merged by qeutil::timeCompare, not discarded when an
/// unbound timetable row lies between two bound stations.
enum TimetableInterpolation {
    static func interpolate(train: inout Train, on railway: Railway, periodHours: Int = 24, boundRuns: [BoundTrainRun]? = nil, rowPositions: (([Int: Int]) -> Void)? = nil) -> Int {
        let runs = boundRuns ?? TrainRailwayBinding.bind(document: DiagramDocument(title: "", railways: [railway], pages: [], trains: [train])).trains[train.id]?.runs ?? []
        guard let period = TrainTimeCalculations.periodSeconds(periodHours), train.stops.count >= 2,
              train.stops.allSatisfy({ $0.arrivalTime.clock?.isValid(periodHours: periodHours) == true && $0.departureTime.clock?.isValid(periodHours: periodHours) == true }) else { return 0 }
        let original = train.stops
        let y = InterpolationGeometry.coefficients(on: railway)
        // Original row identities remain stable throughout all line insertions.
        var output = original.enumerated().map { (original: Optional($0.offset), stop: $0.element) }
        var inserted = 0
        for run in runs where run.railwayID == railway.id {
            let step = run.direction == 0 ? 1 : -1
            let mask = run.direction == 0 ? 1 : 2
            for (first, last) in zip(run.stops, run.stops.dropFirst()) {
                guard original.indices.contains(first.timetableIndex), original.indices.contains(last.timetableIndex),
                      first.timetableIndex < last.timetableIndex,
                      railway.stations.indices.contains(first.stationIndex), railway.stations.indices.contains(last.stationIndex),
                      (last.stationIndex - first.stationIndex) * step > 0,
                      let y0 = y[first.stationIndex], let yn = y[last.stationIndex], y0 != yn else { continue }
                let start = original[first.timetableIndex].departureTime.clock!
                let signed = start.signedDifference(to: original[last.timetableIndex].arrivalTime.clock!)!.seconds
                let duration = signed <= 0 ? signed + period : signed
                var generated: [TimetableStop] = []
                var index = first.stationIndex + step
                while index != last.stationIndex {
                    if (railway.stations[index].direction ?? 3) & mask != 0, let yi = y[index] {
                        let offset = (Double(duration) * (yi - y0) / (yn - y0)).rounded()
                        guard offset.isFinite, offset >= Double(Int64.min), offset < Double(Int64.max),
                              let time = start.shifted(bySeconds: Int64(offset), periodHours: periodHours) else { return 0 }
                        generated.append(.init(station: railway.stations[index].name, arrivalTime: .init(time), departureTime: .init(time), note: "推定"))
                    }
                    index += step
                }
                guard let left = output.firstIndex(where: { $0.original == first.timetableIndex }),
                      let right = output.firstIndex(where: { $0.original == last.timetableIndex }) else { return 0 }
                var cursor = left + 1, end = right
                for stop in generated {
                    while cursor < end {
                        let diff = output[cursor].stop.arrivalTime.seconds! - stop.departureTime.seconds!
                        let before = abs(diff) > period / 2 ? !(diff > 0) : diff > 0
                        if before { break }; cursor += 1
                    }
                    output.insert((nil, stop), at: cursor)
                    cursor += 1; end += 1; inserted += 1
                }
            }
        }
        guard inserted > 0 else { return 0 }
        train.stops = output.map(\.stop)
        rowPositions?(Dictionary(uniqueKeysWithValues: output.enumerated().compactMap { index, row in row.original.map { ($0, index) } }))
        return inserted
    }

    /// Frozen PathAdapter interpolation additionally bridges transfer stations
    /// across empty/single segments using directed interval mileage. All index
    /// remapping is derived from stable original row ordinals, never names.
    static func interpolateGlobally(train: inout Train, document: DiagramDocument, binding: TrainBindingResult) -> Int {
        guard TrainTimeCalculations.periodSeconds(document.options.periodHours) != nil,
              train.stops.allSatisfy({ $0.arrivalTime.clock?.isValid(periodHours: document.options.periodHours) == true && $0.departureTime.clock?.isValid(periodHours: document.options.periodHours) == true }) else { return 0 }
        let original = train.stops
        var candidate = train, positions = Dictionary(uniqueKeysWithValues: original.indices.map { ($0, $0) })
        var count = 0
        func intra(_ runs: [BoundTrainRun], _ rail: Railway) {
            let current = runs.map { run -> BoundTrainRun in
                var run = run
                run.stops = run.stops.compactMap { stop in
                    guard let index = positions[stop.timetableIndex] else { return nil }
                    var stop = stop; stop.timetableIndex = index; return stop
                }
                return run
            }
            count += interpolate(train: &candidate, on: rail, periodHours: document.options.periodHours, boundRuns: current) { updated in
                positions = positions.compactMapValues { updated[$0] }
            }
        }
        if binding.mode == .automatic {
            for rail in document.railways {
                intra(binding.runs.filter { $0.railwayID == rail.id }, rail)
            }
        } else if binding.mode == .explicit {
            for pathID in binding.assignedPathIDs {
                guard let path = document.paths.first(where: { $0.id == pathID }) else { continue }
                let validated = TrainRailwayBinding.validate(path: path, railways: document.railways)
                guard validated.isValid else { continue }
                let segments = binding.segments.filter { $0.pathID == pathID }.sorted { $0.segmentIndex < $1.segmentIndex }
                guard segments.count == path.segments.count else { continue }
                for segment in segments {
                    let i = segment.segmentIndex
                    guard validated.segments.indices.contains(i), let railID = segment.railwayID,
                          let rail = document.railways.first(where: { $0.id == railID }) else { continue }
                    intra(binding.runs.filter { $0.pathID == pathID && $0.segmentIndex == i }, rail)
                    guard let last = segment.stops.last, let end = validated.segments[i].endStationIndex,
                          last.stationIndex != end,
                          let next = segments.first(where: { $0.segmentIndex > i && !$0.stops.isEmpty }),
                          let first = next.stops.first else { continue }
                    var bridge: [(String, Double)] = [], distance = 0.0, denominator = 0.0
                    // Include each segment's terminal transfer station once;
                    // omit the final already-bound destination of the bridge.
                    for j in i...next.segmentIndex {
                        let v = validated.segments[j]
                        guard let id = v.railwayID, let railway = document.railways.first(where: { $0.id == id }),
                              let start = (j == i ? last.stationIndex : v.startStationIndex),
                              let stop = (j == next.segmentIndex ? first.stationIndex : v.endStationIndex) else { return 0 }
                        // Qt's skip-info denominator uses mileBetween for the
                        // first/last partial legs, separately from interval-mile
                        // accumulation used by the interpolation numerators.
                        if j == i || j == next.segmentIndex {
                            let a = railway.stations[start], b = railway.stations[stop]
                            if v.direction == 1, let ac = a.counter, let bc = b.counter { denominator += abs(ac - bc) }
                            else { denominator += abs(a.kilometer - b.kilometer) }
                        } else {
                            guard let mile = v.mileage else { return 0 }
                            denominator += mile
                        }
                        let step = v.direction == 0 ? 1 : -1, mask = v.direction == 0 ? 1 : 2
                        guard (stop - start) * step >= 0 else { return 0 }
                        let sequence = railway.stations.indices.filter {
                            ($0 - start) * step >= 0 && (stop - $0) * step >= 0 && (railway.stations[$0].direction ?? 3) & mask != 0
                        }.sorted { step > 0 ? $0 < $1 : $0 > $1 }
                        var previous = start
                        for index in sequence.dropFirst() {
                            let a = railway.stations[previous], b = railway.stations[index]
                            distance += v.direction == 0 ? b.kilometer - a.kilometer : (a.counter ?? a.kilometer) - (b.counter ?? b.kilometer)
                            if j != next.segmentIndex || index != stop { bridge.append((b.name, distance)) }
                            previous = index
                        }
                    }
                    guard let row = positions[last.timetableIndex], let clock = original[last.timetableIndex].departureTime.clock,
                          let seconds = clock.forwardWithinPeriod(to: original[first.timetableIndex].arrivalTime.clock!, periodHours: document.options.periodHours)?.seconds else { return 0 }
                    let divisor = denominator == 0 ? 1 : denominator
                    var cursor = row + 1
                    for (station, mile) in bridge {
                        let offset = (mile / divisor * Double(seconds)).rounded()
                        guard offset.isFinite, offset >= Double(Int64.min), offset < Double(Int64.max),
                              let time = clock.shifted(bySeconds: Int64(offset), periodHours: document.options.periodHours) else { return 0 }
                        candidate.stops.insert(.init(station: station, arrivalTime: .init(time), departureTime: .init(time), note: "推定"), at: cursor)
                        positions = positions.mapValues { $0 >= cursor ? $0 + 1 : $0 }
                        cursor += 1; count += 1
                    }
                }
            }
        }
        guard count > 0 else { return 0 }
        train = candidate
        return count
    }

}
