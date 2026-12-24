import Foundation

extension Station {
    var mileageLabel: String? {
        switch direction ?? 3 {
        case 1: "下行里程"
        case 2: "上行里程"
        case 3: "里程"
        default: nil
        }
    }

    // DiagramWidget::setHLines labels every station with mile, even
    // when a separate counter mileage is recorded for the up direction.
    var diagramMileageText: String { String(format:"%.1f",kilometer) }

    var displayedMileage: Double { direction == 2 ? counter ?? kilometer : kilometer }
}

/// Indices belong to a single ordered station list. Each direction skips
/// stations that it does not serve. The higher index owns prevSingle.
struct RailwayLeg: Hashable {
    let from, to: Int
    var endpoint: Int { max(from, to) }
    var isDown: Bool { from < to }

    static func chain(_ stations: [Station], down: Bool) -> [Self] {
        let mask = down ? 1 : 2
        let indices = stations.indices.filter { (stations[$0].direction ?? 3) & mask != 0 }
        let ordered = down ? indices : Array(indices.reversed())
        return zip(ordered, ordered.dropFirst()).map { Self(from: $0, to: $1) }
    }
}

struct RailwayTrackGroup: Equatable {
    let down, up: RailwayLeg?
    var endpoints: [Int] { Array(Set([down?.endpoint, up?.endpoint].compactMap { $0 })).sorted() }
    var split: Bool {
        guard let down, let up else { return true }
        return down.from != up.to || down.to != up.from
    }

    /// Pair branches in line order, restarting at every common station.
    /// A shared endpoint always has one stored value, even if its two
    /// directional neighbours differ. Never infer a leg for a missing side.
    static func rows(_ stations: [Station]) -> [Int: Self] {
        let down = RailwayLeg.chain(stations, down: true)
        let up = RailwayLeg.chain(stations, down: false).reversed()
        var result: [Int: Self] = [:]
        var d = down.makeIterator(), u = up.makeIterator()
        var a = d.next(), b = u.next()
        while a != nil || b != nil {
            let left = a?.endpoint ?? Int.max, right = b?.endpoint ?? Int.max
            let pair = left == right || (a != nil && b != nil &&
                (stations[min(left, right)].direction ?? 3) != 3 &&
                (stations[max(left, right)].direction ?? 3) != 3)
            let takeDown = pair || left < right, takeUp = pair || right < left
            result[pair ? max(left, right) : min(left, right)] = Self(down: takeDown ? a : nil, up: takeUp ? b : nil)
            if takeDown { a = d.next() }
            if takeUp { b = u.next() }
        }
        return result
    }

    func names(_ stations: [Station]) -> [String] {
        func name(_ leg: RailwayLeg) -> String { "\(stations[leg.from].name) — \(stations[leg.to].name)" }
        if !split, let down { return [name(down)] }
        return [down.map { "下行  " + name($0) }, up.map { "上行  " + name($0) }].compactMap { $0 }
    }

    enum Tracks: Hashable {
        case mixed
        case value(Int?)
    }

    func tracks(_ stations: [Station]) -> Tracks {
        let counts = Set(endpoints.map { stations[$0].previousTrackCount })
        return counts.count > 1 ? .mixed : .value(counts.first ?? nil)
    }

    func warnsAboutSingle(_ stations: [Station]) -> Bool {
        split && endpoints.contains { stations[$0].previousTrackCount == 1 }
    }
}
