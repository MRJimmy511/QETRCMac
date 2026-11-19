import Foundation

/// Port of frozen data/algo/timetablecorrector.cpp (including its 12*3660
/// threshold and 120-cycle limit). Unknown/invalid clocks are rejected by the
/// S3 safety contract, rather than replaced with midnight.
enum TimetableCorrection {
    static func correct(_ train: inout Train, periodHours: Int) -> Bool {
        guard train.stops.count > 1,
              train.stops.allSatisfy({ $0.arrivalTime.clock?.isValid(periodHours: periodHours) == true && $0.departureTime.clock?.isValid(periodHours: periodHours) == true }) else { return false }
        let original = train.stops
        var rows = original
        for _ in 0..<120 {
            if !cycle(&rows, origin: train.origin, periodHours: periodHours) { break }
        }
        guard rows != original else { return false }
        train.stops = rows
        return true
    }

    private static func cycle(_ rows: inout [TimetableStop], origin: String, periodHours: Int) -> Bool {
        func gap(_ first: TimetableStop, _ last: TimetableStop) -> Int64 {
            first.departureTime.clock!.forwardDifferenceOnce(to: last.arrivalTime.clock!, periodHours: periodHours)!.seconds
        }
        func error(_ seconds: Int64) -> Bool { seconds > 12 * 3660 }
        func generalEqual(_ first: String, _ second: String) -> Bool {
            let a = first.components(separatedBy: "::"), b = second.components(separatedBy: "::")
            let af = a.count > 1 ? a[1] : "", bf = b.count > 1 ? b[1] : ""
            return a[0] == b[0] && (af == bf || af.isEmpty || bf.isEmpty)
        }
        var changed = false, unsolved = false, i = -1
        while i < rows.count - 2 {
            i += 1
            let departure = rows[i].departureTime.clock!
            if unsolved {
                var end = i
                if i + 1 < rows.count {
                    for t in (i + 1)..<rows.count {
                        if gap(rows[t - 1], rows[t]) > 1800 { break }
                        end = t
                    }
                }
                if generalEqual(origin, rows[i].station) || gap(rows[end], rows[0]) <= 1800 {
                    rows = Array(rows[i...end]) + Array(rows[..<i]) + Array(rows.dropFirst(end + 1))
                    changed = true
                } else {
                    var t = i
                    while t > 1 {
                        t -= 1
                        if !error(gap(rows[t - 1], rows[t])) && !error(gap(rows[t], rows[t + 1])) {
                            let row = rows.remove(at: i); rows.insert(row, at: t)
                            changed = true; break
                        }
                    }
                }
                unsolved = false; i = end; continue
            }
            if error(gap(rows[i], rows[i + 1])) {
                let before: Int64 = i > 0 ? gap(rows[i - 1], rows[i]) : -1
                var j = i, found = false
                while j < rows.count - 1 {
                    j += 1
                    let next = j < rows.count - 1 ? departure.forwardDifferenceOnce(to: rows[j + 1].arrivalTime.clock!, periodHours: periodHours)!.seconds : 1
                    if !error(next) && (before == -1 || gap(rows[j], rows[i]) < before) { found = true; break }
                }
                if found {
                    let row = rows.remove(at: i); rows.insert(row, at: j); changed = true
                } else { unsolved = true }
            } else { unsolved = false }
        }
        return changed
    }
}
