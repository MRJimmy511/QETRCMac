import Foundation
import SwiftUI

enum TrainOperations {
    static func copyArrivalToDeparture(_ stop: inout TimetableStop) { stop.departureTime = stop.arrivalTime }
    static func copyDepartureToArrival(_ stop: inout TimetableStop) { stop.arrivalTime = stop.departureTime }

    /// Qt TrainTime::addSecs refines the result into the document's period.
    /// The offset is minute-based here, so existing seconds remain unchanged.
    static func shiftedMinute(_ minute: Int, by offset: Int, periodHours: Int = 24) -> Int {
        guard let time = TrainTimeValue(hours: 0, minutes: Int64(minute)),
              let seconds = minuteOffset(offset),
              let shifted = time.shifted(bySeconds: seconds, periodHours: periodHours)?.secondsSinceStart else { return minute }
        return Int(shifted / 60)
    }

    private static func minuteOffset(_ minutes: Int) -> Int64? {
        let (seconds, overflow) = Int64(minutes).multipliedReportingOverflow(by: 60)
        return overflow ? nil : seconds
    }

    static func shifted(_ time: RecordedTrainTime, by minutes: Int, periodHours: Int) -> RecordedTrainTime? {
        guard let offset = minuteOffset(minutes) else { return nil }
        return shifted(time, bySeconds: offset, periodHours: periodHours)
    }

    private static func shifted(_ time: RecordedTrainTime, bySeconds offset: Int64, periodHours: Int) -> RecordedTrainTime? {
        guard let clock = time.clock, clock.isValid(periodHours: periodHours),
              let result = clock.shifted(bySeconds: offset, periodHours: periodHours) else { return nil }
        return time.replacingClock(result)
    }

    static func shift(trains: inout [Train], identifiers: Set<Train.ID>, by minutes: Int, periodHours: Int = 24) {
        guard let offset = minuteOffset(minutes) else { return }
        shift(trains: &trains, identifiers: identifiers, bySeconds: offset, periodHours: periodHours)
    }

    static func shift(trains: inout [Train], identifiers: Set<Train.ID>, bySeconds offset: Int64, periodHours: Int) {
        var candidate = trains
        for index in candidate.indices where identifiers.isEmpty || identifiers.contains(candidate[index].id) {
            for stopIndex in candidate[index].stops.indices {
                let stop = candidate[index].stops[stopIndex]
                guard let arrival = shifted(stop.arrivalTime, bySeconds: offset, periodHours: periodHours),
                      let departure = shifted(stop.departureTime, bySeconds: offset, periodHours: periodHours) else { return }
                candidate[index].stops[stopIndex].arrivalTime = arrival
                candidate[index].stops[stopIndex].departureTime = departure
            }
        }
        trains = candidate
    }

    static func resetTerminals(trains: inout [Train], identifiers: Set<Train.ID> = []) {
        for index in trains.indices where identifiers.isEmpty || identifiers.contains(trains[index].id) {
            guard let first = trains[index].stops.first, let last = trains[index].stops.last else { continue }
            trains[index].origin = first.station; trains[index].destination = last.station
        }
    }

    static func inferCategories(trains: inout [Train], identifiers: Set<Train.ID> = [], rules: [TrainTypeRule] = []) {
        for index in trains.indices where identifiers.isEmpty || identifiers.contains(trains[index].id) {
            let number = trains[index].number.uppercased()
            let code = TrainPrefix.newTrainType(for: number)
            let rule = rules.first { rule in
                guard rule.matches(number) else { return false }
                // A generic D passenger rule must not consume a two-letter code.
                // Keep specific document rules such as ^DJ82$ intact.
                if rule.passenger, code == .DH || code == .DJ {
                    return !rule.matches("D" + number.dropFirst(2))
                }
                return true
            }
            if let rule {
                trains[index].category = rule.category
                trains[index].passenger = rule.passenger ? 1 : 0
            } else if let prefix = code, prefix != .G && prefix != .D {
                trains[index].applyCategory(prefix.rawValue)
            } else if number.hasPrefix("G") || number.hasPrefix("C") { trains[index].category = "高速" }
            else if number.hasPrefix("D") { trains[index].category = "动车" }
            else if number.hasPrefix("Z") { trains[index].category = "直达" }
            else if number.hasPrefix("T") { trains[index].category = "特快" }
            else if number.hasPrefix("K") { trains[index].category = "快速" }
            else if number.first?.isNumber == true { trains[index].category = "普速" }
        }
    }

    static func autoPenStyles(trains: inout [Train], identifiers: Set<Train.ID> = [], typeStyles: [String: TrainTypeStyle] = [:]) {
        for index in trains.indices where identifiers.isEmpty || identifiers.contains(trains[index].id) {
            let category = trains[index].category
            if let configured = typeStyles[category] ?? typeStyles["default"] {
                let color = Color(hex: configured.colorHex) ?? trains[index].color
                trains[index].color = color; trains[index].colorHex = configured.colorHex
                trains[index].lineStyle = configured.lineStyle; trains[index].lineWidth = configured.lineWidth
                continue
            }
            let style: (Color, Int, Double)
            if category.contains("高速") || category.contains("动车") { style = (.red, 1, 2) }
            else if category.contains("快速") || category.contains("特快") || category.contains("直达") { style = (.blue, 1, 1.7) }
            else if category.contains("货") { style = (.orange, 2, 1.5) }
            else { style = (.green, 3, 1.3) }
            trains[index].color = style.0; trains[index].colorHex = style.0.hexString; trains[index].lineStyle = style.1; trains[index].lineWidth = style.2
        }
    }

    /// Sets passenger business stops from the active railway's station attributes.
    @discardableResult
    static func autoBusiness(trains: inout [Train], on railway: Railway, identifiers: Set<Train.ID> = [], periodHours: Int = 24) -> Int {
        guard TrainTimeCalculations.periodSeconds(periodHours) != nil,
              trains.filter({ identifiers.isEmpty || identifiers.contains($0.id) }).allSatisfy({ TrainTimeCalculations.expand($0.stops, periodHours: periodHours) != nil }) else { return 0 }
        let passengerStations = Dictionary(uniqueKeysWithValues: railway.stations.map { ($0.name, $0.passenger ?? true) })
        var changes = 0
        for trainIndex in trains.indices where identifiers.isEmpty || identifiers.contains(trains[trainIndex].id) {
            for stopIndex in trains[trainIndex].stops.indices {
                let stop = trains[trainIndex].stops[stopIndex]
                let eligible = passengerStations[stop.station] ?? false
                let shouldBeBusiness = eligible && (stopIndex == 0 || stopIndex + 1 == trains[trainIndex].stops.count || stop.hasStop)
                if stop.business != shouldBeBusiness { trains[trainIndex].stops[stopIndex].business = shouldBeBusiness; changes += 1 }
            }
        }
        return changes
    }

    static func removeConsecutiveDuplicateStops(from train: inout Train) {
        guard train.stops.allSatisfy(\.hasKnownTimes) else { return }
        train.stops = train.stops.reduce(into: []) { result, stop in
            if result.last?.station != stop.station { result.append(stop) }
            else if let last = result.indices.last,
                    let old = result[last].departureTime.seconds, let new = stop.departureTime.seconds, new > old {
                result[last].departureTime = stop.departureTime
            }
        }
        if let first = train.stops.first { train.origin = first.station }
        if let last = train.stops.last { train.destination = last.station }
    }

    /// Exchanges two inclusive timetable ranges using qETRC's
    /// `Train::intervalExchange` semantics.  When an endpoint is excluded,
    /// its boundary time remains on the original train while the station row
    /// and the rest of the selected running line move to the other train.
    /// This operation deliberately does not impose direction or topology
    /// validation, matching qETRC's advanced tool.
    @discardableResult
    static func exchangeInterval(_ first: inout Train, range firstRange: ClosedRange<Int>, with second: inout Train, range secondRange: ClosedRange<Int>, includeStart: Bool = true, includeEnd: Bool = true) -> Bool {
        guard firstRange.lowerBound >= 0, secondRange.lowerBound >= 0,
              firstRange.upperBound < first.stops.count,
              secondRange.upperBound < second.stops.count else { return false }

        let firstOriginal = first.stops
        let secondOriginal = second.stops
        let firstSlice = Array(firstOriginal[firstRange])
        let secondSlice = Array(secondOriginal[secondRange])
        first.stops.replaceSubrange(firstRange, with: secondSlice)
        second.stops.replaceSubrange(secondRange, with: firstSlice)

        if !includeStart {
            first.stops[firstRange.lowerBound].arrivalTime = firstOriginal[firstRange.lowerBound].arrivalTime
            second.stops[secondRange.lowerBound].arrivalTime = secondOriginal[secondRange.lowerBound].arrivalTime
        }
        if !includeEnd {
            let firstEnd = firstRange.lowerBound + secondSlice.count - 1
            let secondEnd = secondRange.lowerBound + firstSlice.count - 1
            first.stops[firstEnd].departureTime = firstOriginal[firstRange.upperBound].departureTime
            second.stops[secondEnd].departureTime = secondOriginal[secondRange.upperBound].departureTime
        }
        if let start = first.stops.first { first.origin = start.station }
        if let end = first.stops.last { first.destination = end.station }
        if let start = second.stops.first { second.origin = start.station }
        if let end = second.stops.last { second.destination = end.station }
        return true
    }

    /// qETRC `adjustTimetable` uses a signed offset and refines each changed
    /// clock into the document period. Seconds stay intact for minute shifts.
    @discardableResult
    static func adjustTimetable(_ train: inout Train, range: ClosedRange<Int>, by minutes: Int, includeStartArrival: Bool = true, includeEndDeparture: Bool = true, periodHours: Int = 24) -> Bool {
        guard minutes != 0, range.lowerBound >= 0, range.upperBound < train.stops.count else { return false }
        var candidate = train
        for index in range {
            if includeStartArrival || index != range.lowerBound {
                guard let time = shifted(train.stops[index].arrivalTime, by: minutes, periodHours: periodHours) else { return false }
                candidate.stops[index].arrivalTime = time
            }
            if includeEndDeparture || index != range.upperBound {
                guard let time = shifted(train.stops[index].departureTime, by: minutes, periodHours: periodHours) else { return false }
                candidate.stops[index].departureTime = time
            }
        }
        guard candidate.stops != train.stops else { return false }
        train = candidate
        return true
    }

    /// Frozen TimetableCorrector reorders whole records; it does not rewrite
    /// recorded clocks or infer endpoints. Returns one for a changed train.
    @discardableResult
    static func correctTimetable(_ train: inout Train, periodHours: Int = 24) -> Int {
        TimetableCorrection.correct(&train, periodHours: periodHours) ? 1 : 0
    }

    @discardableResult
    static func correctTimetables(trains: inout [Train], identifiers: Set<Train.ID> = [], periodHours: Int = 24) -> Int {
        var changes = 0
        for index in trains.indices where identifiers.isEmpty || identifiers.contains(trains[index].id) {
            changes += correctTimetable(&trains[index], periodHours: periodHours)
        }
        return changes
    }
}
