import Foundation

/// Derived timing for copy previews. Recorded clock fields remain the only persisted times.
enum TrainCopyTiming {
    enum Kind: String, Hashable, CaseIterable, Sendable {
        case arrival = "到达", departure = "出发", pass = "通过"
    }

    struct Anchor: Hashable, Identifiable {
        struct ID: Hashable {
            let stopIndex: Int
            let kind: Kind
        }

        let id: ID
        let station: String
        let seconds: Int64
    }

    struct Row {
        let arrival: Int64?
        let departure: Int64?
    }

    enum Failure: LocalizedError {
        case invalidPeriod, outsidePeriod(String), unrepresentable
        var errorDescription: String? {
            switch self {
            case .invalidPeriod: "运行图周期无效，无法计算时刻。"
            case .outsidePeriod(let station): "\(station) 的时刻超出运行图周期，无法安全平移。"
            case .unrepresentable: "此偏移无法在当前运行图周期内保留跨天关系。请调整目标时间，或使用能容纳这些时刻的运行图周期。"
            }
        }
    }

    static func timeline(_ stops: [TimetableStop], periodHours: Int) throws -> [Row] {
        guard let period = TrainTimeCalculations.periodSeconds(periodHours) else { throw Failure.invalidPeriod }
        return try timeline(stops, period: period)
    }

    private static func timeline(_ stops: [TimetableStop], period: Int64) throws -> [Row] {
        var previous: Int64 = 0
        return try stops.map { stop in
            func expand(_ recorded: RecordedTrainTime) throws -> Int64? {
                guard let raw = recorded.seconds else { return nil }
                guard raw < period else { throw Failure.outsidePeriod(stop.station) }
                guard let expanded = TrainTimeCalculations.atOrAfter(raw, previous, period: period) else {
                    throw Failure.unrepresentable
                }
                previous = expanded
                return expanded
            }
            let arrival = try expand(stop.arrivalTime)
            let departure = try expand(stop.departureTime)
            return Row(arrival: arrival, departure: departure)
        }
    }

    static func anchors(_ stops: [TimetableStop], periodHours: Int) throws -> [Anchor] {
        let rows = try timeline(stops, periodHours: periodHours)
        return zip(stops.indices, rows).flatMap { index, row -> [Anchor] in
            func anchor(_ kind: Kind, _ seconds: Int64) -> Anchor {
                Anchor(id: .init(stopIndex: index, kind: kind), station: stops[index].station, seconds: seconds)
            }
            var anchors = [Anchor]()
            if let arrival = row.arrival { anchors.append(anchor(.arrival, arrival)) }
            if let departure = row.departure { anchors.append(anchor(.departure, departure)) }
            // Frozen TrainStation::isStopped compares both stored fields.
            // A single known field is a valid anchor, but is not evidence of passage.
            if let arrival = row.arrival, arrival == row.departure {
                anchors.append(anchor(.pass, arrival))
            }
            return anchors
        }
    }

    static func shift(_ stops: [TimetableStop], by offset: Int64, periodHours: Int, rebaseFirstCycle: Bool = false) throws -> [TimetableStop] {
        guard offset != 0 else { return stops }
        return try prepareShift(stops, periodHours: periodHours)(offset, rebaseFirstCycle)
    }

    /// Reuse the original train's expanded timeline for every independent copy.
    static func prepareShift(_ stops: [TimetableStop], periodHours: Int) throws -> (Int64, Bool) throws -> [TimetableStop] {
        guard let period = TrainTimeCalculations.periodSeconds(periodHours) else { throw Failure.invalidPeriod }
        let source = try timeline(stops, period: period)
        return { offset, rebaseFirstCycle in
            try shift(stops, source: source, by: offset, period: period, rebaseFirstCycle: rebaseFirstCycle)
        }
    }

    private static func shift(_ stops: [TimetableStop], source: [Row], by offset: Int64,
                              period: Int64, rebaseFirstCycle: Bool) throws -> [TimetableStop] {
        guard offset != 0 else { return stops }
        var adjustedOffset = offset
        // Older immediate duplication treats the first clock as periodic.
        // Anchored and Inspector previews keep their absolute timeline.
        if rebaseFirstCycle, let first = source.lazy.compactMap({ $0.arrival ?? $0.departure }).first {
            let (shifted, overflow) = first.addingReportingOverflow(offset % period)
            guard !overflow else { throw Failure.unrepresentable }
            let residue = shifted % period
            let clock = residue < 0 ? residue + period : residue
            adjustedOffset = clock - first
        }
        var previous: Int64 = 0
        return try zip(stops, source).map { original, row in
            func shifted(_ time: RecordedTrainTime, _ expanded: Int64?) throws -> RecordedTrainTime {
                guard let expanded else { return time }
                let (target, overflow) = expanded.addingReportingOverflow(adjustedOffset)
                guard !overflow, target >= 0 else { throw Failure.unrepresentable }
                let raw = target % period
                // Store a cycle clock only if the existing S3 expansion reconstructs
                // its exact target coordinate, including the first recorded day.
                guard TrainTimeCalculations.atOrAfter(raw, previous, period: period) == target,
                      let clock = TrainTimeValue(secondsSinceStart: raw) else { throw Failure.unrepresentable }
                previous = target
                return time.replacingClock(clock)
            }
            var copy = original
            copy.arrivalTime = try shifted(original.arrivalTime, row.arrival)
            copy.departureTime = try shifted(original.departureTime, row.departure)
            return copy
        }
    }
}
