import Foundation

enum GreedyPlanner {
    struct Result: Hashable {
        var departure: Int
        var departureSeconds: Int64
        var attempts: Int
    }

    /// Compatibility entry: first station is a departure anchor. A complete
    /// native GreedyPainter candidate is committed atomically; partial results
    /// never replace existing rows. Minute grid scanning is no longer used.
    static func plan(trainID: Train.ID, ruler: Ruler, in document: inout DiagramDocument,
                     earliestDeparture: Int, railwayID: UUID? = nil, maxBackoffs: Int = 3,headwayRules:RailwayHeadwayRules?=nil,fixedDeparture:Bool=false) -> Result? {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }),
              let first = document.trains[index].stops.first,
              let startClock = first.departureTime.clock,
              let period = TrainTimeCalculations.periodSeconds(document.options.periodHours),
              earliestDeparture >= 0, earliestDeparture <= Int(Int32.max) / 60,
              let clock = TrainTimeValue(hours: 0, minutes: Int64(earliestDeparture), seconds: (startClock.secondsSinceStart ?? 0) % 60),
              clock.isValid(periodHours: document.options.periodHours) else { return nil }
        let original = document.trains[index]
        let graph = TrainRailwayBinding.bind(document: document)
        let candidates = document.railways.filter { railway in
            if let railwayID { return railway.id == railwayID }
            return TrainRailwayBinding.stationIndex(named: first.station, on: railway) != nil &&
                ruler.intervals.allSatisfy { TrainRailwayBinding.stationIndex(named: $0.from, on: railway) != nil && TrainRailwayBinding.stationIndex(named: $0.to, on: railway) != nil }
        }
        guard candidates.count == 1, let railway = candidates.first,
              let start = TrainRailwayBinding.stationIndex(named: first.station, on: railway) else { return nil }
        guard let binding = graph.trains[trainID], binding.mode != .ambiguous else { return nil }
        let runs = binding.runs.filter { $0.railwayID == railway.id }
        guard binding.mode != .explicit || runs.count == 1 else { return nil }
        let direction: Int, end: Int
        var mapped: [Int: Int] = [:]
        if runs.count == 1, let run = runs.first, let last = run.stops.last,
           run.stops.count == original.stops.count, run.stops.first?.timetableIndex == 0 {
            direction = run.direction; end = last.stationIndex
            for st in run.stops { mapped[st.stationIndex] = st.timetableIndex }
        } else if original.stops.count == 1 {
            // The legacy generate-from-anchor action intentionally starts with
            // one row. Its ruler supplies an explicit directed destination.
            var current = first.station, visited = Set<String>()
            while let next = ruler.intervals.first(where: { $0.from == current }) {
                guard visited.insert(current).inserted else { return nil }; current = next.to
            }
            guard let destination = TrainRailwayBinding.stationIndex(named: current, on: railway), destination != start else { return nil }
            end = destination; direction = destination > start ? 0 : 1; mapped[start] = 0
        } else { return nil } // No guessed route, no loss of unmatched records.
        func general(_ a: String, _ b: String) -> Bool {
            let a = a.components(separatedBy: "::"), b = b.components(separatedBy: "::")
            let af = a.count > 1 ? a[1] : "", bf = b.count > 1 ? b[1] : ""
            return a[0] == b[0] && (af == bf || af.isEmpty || bf.isEmpty)
        }
        var configs: [Int: GreedyPaintEngine.StationConfig] = [:]
        for (station, row) in mapped {
            let stop = original.stops[row]
            guard let arrival = stop.arrivalTime.clock, let departure = stop.departureTime.clock,
                  let dwell = arrival.forwardWithinPeriod(to: departure, periodHours: document.options.periodHours)?.seconds else { return nil }
            configs[station] = .init(stopSeconds: dwell, track: stop.track)
        }
        if fixedDeparture { var anchor=configs[start] ?? .init();anchor.fixed=true;configs[start]=anchor }
        let activeRules=headwayRules ?? railway.headwayRules
        let request = GreedyPaintEngine.Request(railway: railway, ruler: ruler, direction: direction, start: start, end: end,
            anchor: start, anchorTime: clock,
            localStarting: general(original.origin, first.station),
            localTerminal: general(original.destination, original.stops.count == 1 ? railway.stations[end].name : original.stops.last!.station), stations: configs, gapSeconds:activeRules?.trackingSeconds ?? 360,headwayRules:activeRules,maxBackoffs: maxBackoffs)
        guard let engine = GreedyPaintEngine(document: document, request: request, excluding: trainID) else { return nil }
        let output = engine.paint()
        guard output.status == .complete, let departure = output.stops.first?.departureTime.seconds,
              output.stops.allSatisfy({ $0.arrivalTime.clock?.isValid(periodHours: document.options.periodHours) == true && $0.departureTime.clock?.isValid(periodHours: document.options.periodHours) == true }) else { return nil }
        var candidate = original
        candidate.stops = output.stops.map { stop in
            var stop = stop
            if let station = TrainRailwayBinding.stationIndex(named: stop.station, on: railway), let old = mapped[station] {
                let source = original.stops[old]
                let generated = stop
                stop = source
                stop.business = source.business || generated.business
                stop.arrivalTime = source.arrivalTime.replacingClock(generated.arrivalTime.clock!)
                stop.departureTime = source.departureTime.replacingClock(generated.departureTime.clock!)
            }
            return stop
        }
        // Independent safety check: the frozen half-open window helper has an
        // hours-vs-seconds cross-cycle defect. Preserve its reference result,
        // but never publish a candidate that crosses an actual selected window.
        let route = candidate.stops.compactMap { TrainRailwayBinding.stationIndex(named: $0.station, on: railway) }
        guard route.count == candidate.stops.count else { return nil }
        for (a, b) in zip(candidate.stops.indices, candidate.stops.indices.dropFirst()) {
            for window in railway.forbids where window.from == railway.stations[route[a]].name && window.to == railway.stations[route[b]].name {
                let begin = Int64(window.start) * 60, rawEnd = Int64(window.end) * 60
                guard begin != rawEnd else { continue }
                let end = rawEnd < begin ? rawEnd + period : rawEnd
                let departure = candidate.stops[a].departureTime.seconds!, rawArrival = candidate.stops[b].arrivalTime.seconds!
                let arrival = rawArrival < departure ? rawArrival + period : rawArrival
                for shift in [-period, Int64(0), period] where max(departure, begin + shift) < min(arrival, end + shift) { return nil }
            }
        }
        guard StationOperationPolicy.violations(document:document,railway:railway,table:candidate.stops,excluding:trainID).isEmpty else{return nil}
        var checkDocument=document
        checkDocument.trains[index]=candidate
        var checkRail=railway
        if let activeRules {checkRail.headwayRules=activeRules; if let i=checkDocument.railways.firstIndex(where:{$0.id==railway.id}) {checkDocument.railways[i].headwayRules=activeRules}}
        guard let gaps=DiagramAnalysis.configuredHeadwayConflicts(in:checkDocument,railway:checkRail,focusing:trainID),gaps.isEmpty else{return nil}
        let report=DiagramAnalysis.runningLineConflicts(in:checkDocument,focusing:trainID)
        guard report.validPeriod,report.count==0,report.bufferViolations==0,report.uncertain==0 else{return nil}
        document.trains[index] = candidate
        return .init(departure: Int(departure / 60), departureSeconds: departure, attempts: output.iterations)
    }
}
