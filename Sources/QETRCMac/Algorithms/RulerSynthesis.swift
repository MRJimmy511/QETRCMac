import Foundation

enum RulerSynthesis {
    /// Builds an adjacent-station ruler from line mileage and a commercial speed.
    static func fromSpeed(name: String, railway: Railway, speedKPH: Double, startAllowance: Int = 0, stopAllowance: Int = 0) -> Ruler {
        let speed = max(speedKPH, 1)
        let intervals = zip(railway.stations, railway.stations.dropFirst()).map { from, to in
            let seconds = max(1, Int((abs(to.kilometer - from.kilometer) / speed * 3_600).rounded()))
            return RulerInterval(from: from.name, to: to.name, runtime: seconds, startAllowance: startAllowance, stopAllowance: stopAllowance)
        }
        return Ruler(name: name, intervals: intervals)
    }
    struct Options: Equatable {
        var useAverage = false
        var defaultStart = 120
        var defaultStop = 120
        var cutStd = 0
        var cutSeconds = 0
        var precision = 1
        var cutCount = 1
    }
    enum SynthesisError: LocalizedError {
        case invalidOptions, undefinedFourWayModeTie, undefinedIntegerResult
        var errorDescription: String? {
            switch self {
            case .invalidOptions: return "标尺合成参数无效"
            case .undefinedIntegerResult: return "标尺结果超出官方32位有定义计算范围，未修改标尺"
            case .undefinedFourWayModeTie: return "四类样本等频时官方众数实现存在越界路径；未猜测结果，未修改标尺"
            }
        }
    }
    struct Sample { let trainID: UUID; let seconds: Int; let attachment: Int }
    struct IntervalReport {
        let from: String, to: String
        let samples: [Sample]
        let usedTypes: Set<Int>
        let runtime: Int, start: Int, stop: Int
        var hasSamples: Bool { !samples.isEmpty }
        var hasAcceptedSamples: Bool { !usedTypes.isEmpty }
    }

    static func synthesize(name: String, railway: Railway, trains: [Train], periodHours: Int = 24,
                           paths: [TrainPath] = [], allRailways: [Railway] = [], maxPassedStations: Int = 3,
                           bindings: DocumentBindingResult? = nil, options: Options = .init()) throws -> Ruler {
        let reports = try reports(railway: railway, trains: trains, periodHours: periodHours, paths: paths,
            allRailways: allRailways, maxPassedStations: maxPassedStations, bindings: bindings, options: options)
        return Ruler(name: name, intervals: reports.map {
            .init(from: $0.from, to: $0.to, runtime: $0.runtime, startAllowance: $0.start, stopAllowance: $0.stop)
        }, different: true)
    }

    /// Frozen Diagram::rulerFromMultiTrains and __intervalRuler{Mode,Mean}.
    /// One observation per train/directed interval, grouped by actual starting
    /// and stopping attachment. Empty and filtered samples remain distinguishable.
    static func reports(railway: Railway, trains: [Train], periodHours: Int = 24,
                        paths: [TrainPath] = [], allRailways: [Railway] = [], maxPassedStations: Int = 3,
                        bindings: DocumentBindingResult? = nil, options: Options = .init()) throws -> [IntervalReport] {
        guard let period = TrainTimeCalculations.periodSeconds(periodHours), period <= Int64(Int32.max), options.defaultStart >= 0, options.defaultStop >= 0, options.cutStd >= 0,
              options.cutSeconds >= 0, options.precision > 0, options.cutCount > 0,
              [options.defaultStart, options.defaultStop, options.cutSeconds, options.precision].allSatisfy({ $0 <= Int(Int32.max) }) else { throw SynthesisError.invalidOptions }
        try TimeExchangeValidation.requireCalculable(trains.flatMap(\.stops), periodHours: periodHours)
        let graph = bindings ?? TrainRailwayBinding.bind(document: DiagramDocument(title: "", railways: allRailways.isEmpty ? [railway] : allRailways,
            pages: [], trains: trains, options: .init(maxPassedStations: maxPassedStations, periodHours: periodHours), paths: paths))
        func generalEqual(_ a: String, _ b: String) -> Bool {
            let x = a.components(separatedBy: "::"), y = b.components(separatedBy: "::")
            let xf = x.count > 1 ? x[1] : "", yf = y.count > 1 ? y[1] : ""
            return x[0] == y[0] && (xf == yf || xf.isEmpty || yf.isEmpty)
        }
        var result: [IntervalReport] = []
        let down = railway.stations.indices.filter { (railway.stations[$0].direction ?? 3) & 1 != 0 }
        let up = railway.stations.indices.filter { (railway.stations[$0].direction ?? 3) & 2 != 0 }.reversed()
        for indices in [down, Array(up)] {
            for (from, to) in zip(indices, indices.dropFirst()) {
                var samples: [Sample] = []
                for train in trains {
                    var selected: Sample?
                    for run in graph.trains[train.id]?.runs ?? [] where run.railwayID == railway.id {
                        for (first, last) in zip(run.stops, run.stops.dropFirst()) where first.stationIndex == from && last.stationIndex == to {
                            guard selected == nil else { continue }
                            let a = train.stops[first.timetableIndex], b = train.stops[last.timetableIndex]
                            let start = a.hasStop || (run.stops.first == first && generalEqual(train.origin, a.station))
                            let stop = b.hasStop || (run.stops.last == last && generalEqual(train.destination, b.station))
                            let seconds = a.departureTime.clock!.forwardWithinPeriod(to: b.arrivalTime.clock!, periodHours: periodHours)!.seconds
                            selected = .init(trainID: train.id, seconds: Int(seconds), attachment: (start ? 1 : 0) | (stop ? 2 : 0))
                        }
                    }
                    if let selected { samples.append(selected) }
                }
                var groups: [Int: [Int: Int]] = [:]
                for sample in samples { groups[sample.attachment, default: [:]][sample.seconds, default: 0] += 1 }
                var values: [Int: Double] = [:], counts: [Int: Int] = [:]
                for type in groups.keys.sorted() {
                    var observations = groups[type]!
                    if options.useAverage {
                        while observations.count > 1 {
                            let n = observations.values.reduce(0, +)
                            let mean = observations.keys.sorted().reduce(0.0) { $0 + Double($1) * Double(observations[$1]!) } / Double(n)
                            let variance = observations.keys.sorted().reduce(0.0) { $0 + pow(Double($1) - mean, 2) * Double(observations[$1]!) } / Double(n - 1)
                            let low = observations.keys.min()!, high = observations.keys.max()!
                            let far = abs(Double(low) - mean) > abs(Double(high) - mean) ? low : high
                            let distance = abs(Double(far) - mean)
                            let remove = options.cutSeconds > 0 ? distance > Double(options.cutSeconds) :
                                (options.cutStd > 0 && variance > 0 && distance / sqrt(variance) > Double(options.cutStd))
                            if !remove { break }; observations.removeValue(forKey: far)
                        }
                        let count = observations.values.reduce(0, +)
                        if count >= options.cutCount {
                            values[type] = observations.keys.sorted().reduce(0.0) { $0 + Double($1) * Double(observations[$1]!) } / Double(count)
                            counts[type] = count
                        }
                    } else if let mode = observations.keys.sorted().max(by: { observations[$0]! == observations[$1]! ? $0 > $1 : observations[$0]! < observations[$1]! }),
                              observations[mode]! >= options.cutCount {
                        values[type] = Double(mode); counts[type] = observations[mode]!
                    }
                }
                if !options.useAverage && values.count == 4 {
                    let least = counts.values.min()!
                    let tied = counts.keys.filter { counts[$0] == least }.sorted()
                    // Frozen C++ reads tycount[4] when all four tie. Do not
                    // manufacture an equivalence claim for undefined behavior.
                    guard tied.count < 4 else { throw SynthesisError.undefinedFourWayModeTie }
                    let remove = try tied.min { a, b in
                        var av = values, bv = values; av.removeValue(forKey: a); bv.removeValue(forKey: b)
                        let ar = try fit(av, options: options).0, br = try fit(bv, options: options).0
                        return ar == br ? a < b : ar < br
                    }!
                    values.removeValue(forKey: remove)
                }
                let (runtime, start, stop) = try fit(values, options: options)
                result.append(.init(from: railway.stations[from].name, to: railway.stations[to].name,
                    samples: samples, usedTypes: Set(values.keys), runtime: runtime, start: start, stop: stop))
            }
        }
        return result
    }

    private static func fit(_ values: [Int: Double], options o: Options) throws -> (Int, Int, Int) {
        let a = values[0] ?? 0, b = values[1] ?? 0, c = values[2] ?? 0, d = values[3] ?? 0
        let ds = Double(o.defaultStart), dt = Double(o.defaultStop)
        var x = 0.0, y = 0.0, z = 0.0
        switch values.count {
        case 4:
            x = 0.75*a + 0.25*b + 0.25*c - 0.25*d
            y = -0.5*a + 0.5*b - 0.5*c + 0.5*d
            z = -0.5*a - 0.5*b + 0.5*c + 0.5*d
        case 3:
            if a == 0 { x = b+c-d; y = d-c; z = d-b }
            else if b == 0 { x = a; y = d-c; z = c-a }
            else if c == 0 { x = a; y = b-a; z = d-b }
            else { x = a; y = b-a; z = c-a }
        case 2:
            if a != 0 {
                x = a
                if b != 0 { y = b-a; z = dt }
                else if c != 0 { y = ds; z = c-a }
                else { y = ds; z = d-a-ds }
            } else if b == 0 { x = c-dt; y = d-c; z = dt }
            else if c == 0 { x = b-ds; y = ds; z = d-b }
            else { x = b-ds; y = ds; z = c-b+ds }
        default:
            y = ds; z = dt
            if a != 0 { x = a } else if b != 0 { x = b-ds }
            else if c != 0 { x = c-dt } else { x = d-ds-dt }
        }
        func round(_ value: Double) throws -> Int {
            // Frozen C++ converts double to int before clamping and precision
            // rounding. Outside its defined range, refuse instead of trapping
            // or claiming equivalence with C++ undefined conversion/overflow.
            guard value.isFinite, value >= Double(Int32.min), value <= Double(Int32.max) else { throw SynthesisError.undefinedIntegerResult }
            let integer = max(0, Int(value)), remainder = max(0, Int(value)) % o.precision
            let result = remainder == 0 ? integer : (remainder >= o.precision / 2 ? integer + o.precision - remainder : integer - remainder)
            guard result <= Int(Int32.max) else { throw SynthesisError.undefinedIntegerResult }
            return result
        }
        return try (round(x), round(y), round(z))
    }
}
