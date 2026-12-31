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
        let resolved = try resolve(railway:railway,ruler:ruler,origin:origin,destination:destination)
        return try generate(resolved,departure:departure,dwell:dwell,periodHours:periodHours)
    }

    /// Immutable for one request. No clock or trial dwell is cached.
    struct ResolvedRoute {
        let path:[Int]
        let names:[String]
        let legs:[RulerInterval]
        fileprivate init(path:[Int],names:[String],legs:[RulerInterval]) {
            self.path=path;self.names=names;self.legs=legs
        }
    }

    static func resolve(railway:Railway,ruler:Ruler,origin:String,destination:String) throws -> ResolvedRoute {
        let path=route(railway:railway,origin:origin,destination:destination)
        guard path.count>=2 else {throw Failure.route}
        let legs=try zip(path,path.dropFirst()).map { from,to -> RulerInterval in
            let name=railway.stations[from].name+" → "+railway.stations[to].name
            guard let node=AlgorithmRulerLookup.node(in:ruler,railway:railway,from:from,to:to) else {throw Failure.missing(name)}
            guard node.runtime > 0, node.startAllowance >= 0, node.stopAllowance >= 0,
                  node.runtime <= Int32.max, node.startAllowance <= Int32.max, node.stopAllowance <= Int32.max else {throw Failure.invalid(name)}
            return node
        }
        return ResolvedRoute(path:path,names:path.map{railway.stations[$0].name},legs:legs)
    }

    static func generate(_ resolved:ResolvedRoute,departure:TrainTimeValue,dwell:[String:Int64],periodHours:Int) throws -> [TimetableStop] {
        let origin=resolved.names[0],destination=resolved.names[resolved.names.count-1]
        guard let period = TrainTimeCalculations.periodSeconds(periodHours),
              departure.isValid(periodHours:periodHours), let initial = departure.secondsSinceStart else { throw Failure.time }
        let intermediate = Set(resolved.names.dropFirst().dropLast())
        guard dwell.allSatisfy({ intermediate.contains($0.key) && $0.value >= 0 && $0.value < period }) else { throw Failure.dwell }
        var clock = departure
        var elapsed: Int64 = 0
        var result: [TimetableStop] = [.init(station:origin,arrivalTime:.init(clock),departureTime:.init(clock),business:true)]
        for (i,node) in resolved.legs.enumerated() {
            let a=resolved.names[i],b=resolved.names[i+1]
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

    /// Rebuild an existing local service with the same calculator as new
    /// trains. Preserve the actual stop durations, notes and track records;
    /// never confuse a ruler allowance with a dwell or extrapolate beyond
    /// the selected train. A one-row seed needs an explicit destination.
    static func rebuildExisting(_ train:Train,railway:Railway,ruler:Ruler,periodHours:Int) throws -> Train {
        guard let first=train.stops.first,let last=train.stops.last,
              let departure=first.departureTime.clock,
              train.origin.isEmpty || train.origin==first.station else {throw Failure.route}
        let destination=train.stops.count==1 ? train.destination:last.station
        guard !destination.isEmpty,train.destination.isEmpty || train.destination==destination else {throw Failure.route}
        let routeNames=route(railway:railway,origin:first.station,destination:destination).map{railway.stations[$0].name}
        guard routeNames.count>=2,Set(train.stops.map(\.station)).count==train.stops.count else{throw Failure.route}
        let positions=train.stops.compactMap{routeNames.firstIndex(of:$0.station)}
        guard positions.count==train.stops.count,zip(positions,positions.dropFirst()).allSatisfy({$0<$1}) else{throw Failure.route}
        func dwell(_ stop:TimetableStop)throws->Int64 {
            guard let a=stop.arrivalTime.clock,let d=stop.departureTime.clock,
                  let value=a.forwardWithinPeriod(to:d,periodHours:periodHours)?.seconds else {throw Failure.time}
            return value
        }
        var durations:[String:Int64]=[:]
        for stop in train.stops.dropFirst().dropLast() { durations[stop.station]=try dwell(stop) }
        var table=try generate(railway:railway,ruler:ruler,origin:first.station,destination:destination,
                               departure:departure,dwell:durations,periodHours:periodHours)
        let originals=Dictionary(uniqueKeysWithValues:train.stops.map{($0.station,$0)})
        for index in table.indices {
            guard let old=originals[table[index].station] else{continue}
            let generated=table[index]
            var row=old
            row.arrivalTime=old.arrivalTime.replacingClock(generated.arrivalTime.clock!)
            row.departureTime=old.departureTime.replacingClock(generated.departureTime.clock!)
            if index==0 {
                guard let arrived=departure.shifted(bySeconds:-(try dwell(old)),periodHours:periodHours) else{throw Failure.time}
                row.arrivalTime=old.arrivalTime.replacingClock(arrived)
            } else if index==table.count-1 {
                guard let left=generated.arrivalTime.clock?.shifted(bySeconds:try dwell(old),periodHours:periodHours) else{throw Failure.time}
                row.departureTime=old.departureTime.replacingClock(left)
            }
            table[index]=row
        }
        guard TrainTimeCalculations.expand(table,periodHours:periodHours) != nil else{throw Failure.time}
        var result=train;result.stops=table
        if result.origin.isEmpty {result.origin=first.station}
        if result.destination.isEmpty {result.destination=destination}
        return result
    }
}
