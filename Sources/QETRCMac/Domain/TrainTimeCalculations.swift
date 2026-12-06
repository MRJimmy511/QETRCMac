import Foundation

/// Expanded coordinates are derived values, never written back as clock fields.
struct ExpandedTimetableStop: Hashable {
    let station: String
    let arrivalSeconds: Int64
    let departureSeconds: Int64
    var arrival: Int { Int(arrivalSeconds / 60) }
    var departure: Int { Int(departureSeconds / 60) }
    var arrivalSecond: Int { Int(arrivalSeconds % 60) }
    var departureSecond: Int { Int(departureSeconds % 60) }
}

enum TrainTimeCalculations {
    static func periodSeconds(_ hours: Int) -> Int64? {
        guard hours > 0 else { return nil }
        let (period, overflow) = Int64(hours).multipliedReportingOverflow(by: 3_600)
        return overflow ? nil : period
    }

    static func expand(_ stops: [TimetableStop], periodHours: Int) -> [ExpandedTimetableStop]? {
        guard let period = periodSeconds(periodHours) else { return nil }
        var previous: Int64 = 0
        var result: [ExpandedTimetableStop] = []
        for stop in stops {
            guard let a = stop.arrivalTime.clock, let d = stop.departureTime.clock,
                  a.isValid(periodHours: periodHours), d.isValid(periodHours: periodHours),
                  let rawA = a.secondsSinceStart, let rawD = d.secondsSinceStart,
                  let arrival = atOrAfter(rawA, previous, period: period),
                  let departure = atOrAfter(rawD, arrival, period: period) else { return nil }
            result.append(.init(station: stop.station, arrivalSeconds: arrival, departureSeconds: departure))
            previous = departure
        }
        return result
    }

    /// Checked constant-time expansion; no loop proportional to input magnitude.
    static func atOrAfter(_ value: Int64, _ lower: Int64, period: Int64) -> Int64? {
        guard value >= 0, lower >= 0, period > 0 else { return nil }
        guard value < lower else { return value }
        let gap = lower - value
        let cycles = gap / period + (gap % period == 0 ? 0 : 1)
        let (extra, productOverflow) = cycles.multipliedReportingOverflow(by: period)
        let (result, overflow) = value.addingReportingOverflow(extra)
        return productOverflow || overflow ? nil : result
    }

    static func displayOffset(_ seconds: Int64) -> String {
        let value = seconds.magnitude
        let clock = String(format: "%02llu:%02llu:%02llu", value / 3_600, value / 60 % 60, value % 60)
        return (seconds < 0 ? "−" : "+") + clock
    }

    static func display(_ seconds: Int64) -> String {
        String(format: "%02lld:%02lld:%02lld", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }
}
