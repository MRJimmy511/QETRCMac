import Foundation

/// Strict, fixed-departure timetable construction. The endpoints and all
/// intermediate records come exclusively from the selected directed railway.
enum RulerDirectScheduler {
    enum Failure: Error, CustomStringConvertible {
        case route, time, dwell, missing(String), invalid(String)
        var description: String {
            switch self {
            case .route: return "起讫站或线路方向无效。"
            case .time: return "出发时间无效，或全程超过运行图周期。"
            case .dwell: return "停站时间须为所选经停站的非负整数秒。"
            case .missing(let name): return "标尺缺少区间：\(name)"
            case .invalid(let name): return "标尺区间时分无效：\(name)"
            }
        }
    }
    static func route(railway: Railway, origin: String, destination: String) -> [Int] {
        guard origin != destination,
              let start = TrainRailwayBinding.stationIndex(named: origin, on: railway),
              let end = TrainRailwayBinding.stationIndex(named: destination, on: railway),
              railway.stations[start].name == origin, railway.stations[end].name == destination,
              start != end else { return [] }
        let mask = start < end ? 1 : 2
        let indices = railway.stations.indices.filter { i in
            (min(start,end)...max(start,end)).contains(i) && (railway.stations[i].direction ?? 3) & mask != 0
        }
        let directed = start < end ? indices : Array(indices.reversed())
        return directed.first == start && directed.last == end ? directed : []
    }
    static func generate(railway: Railway, ruler: Ruler, origin: String, destination: String,
                         departure: TrainTimeValue, dwell: [String:Int64], periodHours: Int) throws -> [TimetableStop] {
        let path = route(railway:railway,origin:origin,destination:destination)
        guard path.count >= 2 else { throw Failure.route }
        guard let period = TrainTimeCalculations.periodSeconds(periodHours),
              departure.isValid(periodHours:periodHours), let initial = departure.secondsSinceStart else { throw Failure.time }
        let intermediate = Set(path.dropFirst().dropLast().map { railway.stations[$0].name })
        guard dwell.allSatisfy({ intermediate.contains($0.key) && $0.value >= 0 && $0.value < period }) else { throw Failure.dwell }
        var clock = departure
        var elapsed: Int64 = 0
        var result: [TimetableStop] = [.init(station:origin,arrivalTime:.init(clock),departureTime:.init(clock),business:true)]
        for (from,to) in zip(path,path.dropFirst()) {
            let a=railway.stations[from].name,b=railway.stations[to].name, name="\(a) → \(b)"
            guard let node=AlgorithmRulerLookup.node(in:ruler,railway:railway,from:from,to:to) else { throw Failure.missing(name) }
            guard node.runtime > 0, node.startAllowance >= 0, node.stopAllowance >= 0,
                  node.runtime <= Int32.max, node.startAllowance <= Int32.max, node.stopAllowance <= Int32.max else { throw Failure.invalid(name) }
            let stopping = b == destination || (dwell[b] ?? 0) > 0
            let starting = a == origin || (dwell[a] ?? 0) > 0
            let travel = Int64(node.runtime) + (starting ? Int64(node.startAllowance) : 0) + (stopping ? Int64(node.stopAllowance) : 0)
            let stop = b == destination ? 0 : (dwell[b] ?? 0)
            guard travel > 0, travel < period, elapsed + travel + stop < period,
                  let arrival = clock.shifted(bySeconds:travel,periodHours:periodHours),
                  let leave = arrival.shifted(bySeconds:stop,periodHours:periodHours) else { throw Failure.time }
            result.append(.init(station:b,arrivalTime:.init(arrival),departureTime:.init(leave),business:stopping))
            clock = leave; elapsed += travel + stop
        }
        guard result.first?.departureTime.seconds == initial else { throw Failure.time }
        return result
    }
}
