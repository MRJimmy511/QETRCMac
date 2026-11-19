import Foundation

/// Rendering projection of frozen Railway::calStationYCoeff. Explicitly carries
/// the active unit, including whole-ruler fallback; never infers units from values.
enum DiagramOrdinateGeometry {
    struct Layout { let coefficients: [Double?]; let usesRuler: Bool }
    static func layout(on railway: Railway) -> Layout {
        let stations = railway.stations
        let start = (railway.preservedPayload["start_milestone"] as? NSNumber)?.doubleValue ?? 0
        let mileage = stations.map { Optional($0.kilometer - start) }
        guard let name = railway.ordinateRulerName,
              let ruler = railway.rulers.first(where: { $0.name == name }) else { return Layout(coefficients: mileage, usesRuler: false) }
        let down = stations.indices.filter { (stations[$0].direction ?? 3) & 1 != 0 }
        let up = stations.indices.filter { (stations[$0].direction ?? 3) & 2 != 0 }
        let both = stations.indices.filter { (stations[$0].direction ?? 3) == 3 }
        var y = Array<Double?>(repeating: nil, count: stations.count)
        func interval(_ from: Int, _ to: Int) -> Double? {
            guard let value = AlgorithmRulerLookup.node(in: ruler, railway: railway, from: from, to: to),
                  value.runtime != 0 || value.startAllowance != 0 || value.stopAllowance != 0 else { return nil }
            return Double(value.runtime)
        }
        func walk(_ indices: [Int], from start: Int, reverse: Bool, initial: Double) -> Bool {
            guard let position = indices.firstIndex(of: start) else { return true }
            let sequence = reverse ? Array(indices[...position].reversed()) : Array(indices[position...])
            var previous = start, value = initial
            y[start] = value
            for current in sequence.dropFirst() {
                // Up list is stored in railway order; reverse walking down and
                // forward walking up use the interval's opposite orientation.
                let isDown = indices == down && !reverse
                let isReverseUp = indices == up && reverse
                let from = isDown || isReverseUp ? previous : current
                let to = isDown || isReverseUp ? current : previous
                guard let seconds = interval(from, to) else { return false }
                value += reverse ? -seconds : seconds
                y[current] = value; previous = current
            }
            return true
        }
        if let first = both.first, let last = both.last {
            y[first] = 0
            let middle = down.filter { $0 >= first && $0 <= last }
            for (a, b) in zip(middle, middle.dropFirst()) {
                guard let seconds = interval(a, b), let start = y[a] else { return Layout(coefficients: mileage, usesRuler: false) }
                y[b] = start + seconds
            }
            for station in up where station > first && station < last && y[station] == nil {
                guard let left = both.last(where: { $0 < station }), let right = both.first(where: { $0 > station }),
                      let yl = y[left], let yr = y[right] else { return Layout(coefficients: mileage, usesRuler: false) }
                func total(_ indices: [Int]) -> Double? {
                    var value = 0.0
                    for (a, b) in zip(indices, indices.dropFirst()) {
                        guard let seconds = interval(b, a) else { return nil }; value += seconds
                    }
                    return value
                }
                guard let leftSeconds = total(up.filter { $0 >= left && $0 <= station }),
                      let rightSeconds = total(up.filter { $0 >= station && $0 <= right }),
                      leftSeconds >= 0, rightSeconds >= 0, leftSeconds + rightSeconds > 0 else { return Layout(coefficients: mileage, usesRuler: false) }
                y[station] = yr - (yr - yl) * rightSeconds / (leftSeconds + rightSeconds)
            }
            // Open tails contain only single-direction stations. Use the proper
            // directed ruler even when the down/up station arrays coincide.
            func open(_ indices: [Int], _ origin: Int, _ forward: Bool, _ downDirection: Bool) -> Bool {
                guard let pos = indices.firstIndex(of: origin), var value = y[origin] else { return false }
                let seq = forward ? Array(indices[pos...]) : Array(indices[...pos].reversed())
                var previous = origin
                for next in seq.dropFirst() {
                    let from = downDirection == forward ? previous : next
                    let to = downDirection == forward ? next : previous
                    guard let seconds = interval(from, to) else { return false }
                    value += forward ? seconds : -seconds; y[next] = value; previous = next
                }
                return true
            }
            guard open(down, last, true, true), open(up, last, true, false),
                  open(down, first, false, true), open(up, first, false, false) else { return Layout(coefficients: mileage, usesRuler: false) }
        } else {
            if let first = down.first, !walk(down, from: first, reverse: false, initial: 0) { return Layout(coefficients: mileage, usesRuler: false) }
            // Qt's up-only open-reverse case follows ascending station order,
            // but takes each ruler interval in the up direction.
            if let first = up.first {
                var previous = first, value = 0.0; y[first] = value
                for current in up.dropFirst() {
                    guard let seconds = interval(current, previous) else { return Layout(coefficients: mileage, usesRuler: false) }
                    value += seconds; y[current] = value; previous = current
                }
            }
        }
        let offset = y.compactMap { $0 }.min() ?? 0
        return Layout(coefficients: y.map { $0.map { $0 - offset } }, usesRuler: true)
    }
}
