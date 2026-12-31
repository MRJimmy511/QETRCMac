import Foundation

/// Advisory only. Preserve the original timetable exactly, shifting the full
/// route earlier/later to search for a nearby slot. The legacy greedy painter
/// remains responsible for its own technical stops and waiting.
enum RulerDepartureAdvice {
    /// A direction-specific bypass is not an opposing single-track leg.
    static func isSingle(_ railway:Railway,from:Int,to:Int)->Bool {
        let a=min(from,to),b=max(from,to),opposite=from<to ? 2:1
        return a<b && (railway.stations[a].direction ?? 3)==3 && (railway.stations[b].direction ?? 3)==3 &&
            railway.stations[b].prevSingle==true &&
            !(a+1..<b).contains(where:{ (railway.stations[$0].direction ?? 3) & opposite != 0 })
    }

    struct Result {
        let before: Int64?
        let after: Int64?
        let originalFeasible: Bool
    }

    static func suggest(document: DiagramDocument, railway: Railway, table: [TimetableStop],
                        gapSeconds: Int64,headwayRules:RailwayHeadwayRules?=nil, windowSeconds: Int = 1800,forwardOnly:Bool=false,
                        bindings:DocumentBindingResult?=nil, cachedAxis:GreedyEventAxis?=nil, validate: (([TimetableStop]) -> Bool)? = nil) -> Result? {
        let periodHours=document.options.periodHours
        let path=table.compactMap { TrainRailwayBinding.stationIndex(named:$0.station,on:railway) }
        guard path.count == table.count,path.count>=2,gapSeconds>0,windowSeconds>=0,
              let axis=cachedAxis ?? GreedyEventAxis.build(document:document,railway:railway,excluding:nil,defaultGap:gapSeconds,constraints:[:],headwayRules:headwayRules,bindings:bindings),
              axis.period==TrainTimeCalculations.periodSeconds(periodHours),axis.defaultGap==gapSeconds,axis.headwayRules==headwayRules,axis.period<=172800,gapSeconds<axis.period/2,
              table.allSatisfy({ $0.arrivalTime.clock?.isValid(periodHours:periodHours)==true && $0.departureTime.clock?.isValid(periodHours:periodHours)==true }) else {return nil}
        guard let windows=ForbidPolicy.index(on:railway,period:axis.period) else{return nil}
        let direction=path.first!<path.last! ? 0:1
        let former=direction==0 ? 1:2,latter=direction==0 ? 2:1
        let singles=zip(path,path.dropFirst()).map { isSingle(railway,from:$0,to:$1) }
        struct Check {let station:Int,time:Int64,position:Int,append:Bool,single:Bool}
        var checks:[Check]=[]
        for i in table.indices {
            let stop=table[i],previous=i>0 && singles[i-1],next=i<singles.count && singles[i]
            if i==0 { checks.append(.init(station:path[i],time:stop.departureTime.seconds!,position:latter,append:true,single:next)) }
            else if i==table.count-1 { checks.append(.init(station:path[i],time:stop.arrivalTime.seconds!,position:former,append:true,single:previous)) }
            else if stop.hasStop {
                checks.append(.init(station:path[i],time:stop.arrivalTime.seconds!,position:former,append:true,single:previous))
                checks.append(.init(station:path[i],time:stop.departureTime.seconds!,position:latter,append:true,single:next))
            } else {checks.append(.init(station:path[i],time:stop.arrivalTime.seconds!,position:3,append:false,single:previous || next))}
        }
        // A uniform event gap yields a circular range of forbidden shifts for
        // each event. Build the union once and test only remaining seconds.
        let n=Int(axis.period)
        var bands=[Int](repeating:0,count:n+1)
        func forbid(_ lower:Int64,_ upper:Int64) {
            guard lower<=upper else{return}
            if upper-lower+1>=axis.period {bands[0]+=1;bands[n]-=1;return}
            let a=Int(axis.shifted(lower,0)),b=Int(axis.shifted(upper,0))
            if a<=b {bands[a]+=1;bands[b+1]-=1}
            else {bands[a]+=1;bands[n]-=1;bands[0]+=1;bands[b+1]-=1}
        }
        for c in checks {
            let probe=GreedyEventAxis.Event(line:-1,time:c.time,direction:direction,position:c.position,append:c.append)
            for e in axis.events[c.station] ?? [] {
                guard let before=axis.minimum(probe,e,single:c.single),let after=axis.minimum(e,probe,single:c.single) else{continue}
                let center=e.time-c.time
                forbid(center-before+1,center+after-1)
            }
        }
        for i in 0..<path.count-1 {
            let a=table[i].departureTime.seconds!,b=table[i+1].arrivalTime.seconds!,duration=axis.gap(a,b)
            for w in windows.windows(from:path[i],to:path[i+1]) where duration>0 {
                if let band=w.shiftedBand(departure:a,arrival:b,period:axis.period) {forbid(band.lowerBound,band.upperBound)}
            }
        }
        var mask=[Bool](repeating:false,count:n),covered=0
        for i in 0..<n {covered+=bands[i];mask[i]=covered==0}
        func feasible(_ delta:Int64)->Bool {
            guard mask[Int(axis.shifted(delta,0))] else{return false}
            for i in 0..<path.count-1 {
                let a=table[i].departureTime.seconds!,b=table[i+1].arrivalTime.seconds!
                if case .none=axis.interval(from:path[i],to:path[i+1],direction:direction,start:axis.shifted(a,delta),seconds:axis.gap(a,b),single:singles[i],backward:false) {} else{return false}
            }
            if StationOperationPolicy.hasRestrictions(railway) || validate != nil {
                guard let shifted=shift(table:table,by:delta,periodHours:periodHours) else{return false}
                if StationOperationPolicy.hasRestrictions(railway) {
                    guard StationOperationPolicy.violations(axis:axis,railway:railway,table:shifted).isEmpty else{return false}
                }
                if let validate, !validate(shifted) {return false}
            }
            return true
        }
        if feasible(0) {return .init(before:nil,after:nil,originalFeasible:true)}
        let limit=min(windowSeconds,forwardOnly ? n-1:n/2-1)
        guard limit>=1 else{return .init(before:nil,after:nil,originalFeasible:false)}
        var earlier:Int64?,later:Int64?
        for delta in 1...limit {
            if Task.isCancelled {return nil}
            let d=Int64(delta)
            if !forwardOnly && earlier==nil && feasible(-d) {earlier = -d}
            if later==nil && feasible(d) {later = d}
            if later != nil && (forwardOnly || earlier != nil) {break}
        }
        return .init(before:earlier,after:later,originalFeasible:false)
    }

    /// Shift every time by the same signed amount, preserving the original
    /// timetable including each prescribed zero/nonzero dwell.
    static func shift(table:[TimetableStop],by delta:Int64,periodHours:Int) -> [TimetableStop]? {
        var result:[TimetableStop]=[]
        for stop in table {
            guard let a=stop.arrivalTime.clock?.shifted(bySeconds:delta,periodHours:periodHours),
                  let d=stop.departureTime.clock?.shifted(bySeconds:delta,periodHours:periodHours) else{return nil}
            var value=stop
            value.arrivalTime=stop.arrivalTime.replacingClock(a)
            value.departureTime=stop.departureTime.replacingClock(d)
            result.append(value)
        }
        return result
    }

    /// Reject initial event-axis candidates unless the full independent
    /// audit also confirms station, tracking and continuous-line constraints.
    static func verifiedSuggestion(document:DiagramDocument,railway:Railway,proposed:Train,
                                   rule:RailwayHeadwayRules,windowSeconds:Int=1800,forwardOnly:Bool=false,bindings:DocumentBindingResult?=nil,cachedAxis:GreedyEventAxis?=nil) -> Result? {
        guard rule.valid,!document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var configured=document
        var active=railway;active.headwayRules=rule
        guard let index=configured.railways.firstIndex(where:{$0.id==active.id}) else{return nil}
        configured.railways[index]=active
        var occupied=configured;occupied.trains.append(proposed)
        let cached=bindings ?? TrainRailwayBinding.bind(document:occupied)
        return suggest(document:configured,railway:active,table:proposed.stops,gapSeconds:rule.trackingSeconds,
                       headwayRules:rule,windowSeconds:windowSeconds,forwardOnly:forwardOnly,bindings:cached,cachedAxis:cachedAxis) { table in
            var train=proposed;train.stops=table
            var trial=configured;trial.trains.append(train)
            let r=DiagramAnalysis.runningLineConflicts(in:trial,bindings:cached,focusing:train.id)
            return r.validPeriod && r.count==0 && r.bufferViolations==0 && r.uncertain==0 &&
                DiagramAnalysis.configuredHeadwayConflicts(in:trial,railway:active,focusing:train.id,bindings:cached)?.isEmpty==true &&
                ForbidPolicy.permits(document:trial,train:train,bindings:cached)
        }
    }

    /// Compare measured dwell to the user's requested dwell, including
    /// technical waiting at a nominal pass station.
    static func dwellChanges(planned:[TimetableStop],actual:[TimetableStop],periodHours:Int)->[String] {
        guard planned.map(\.station)==actual.map(\.station) else{return []}
        func dwell(_ stop:TimetableStop)->Int64? {
            guard let a=stop.arrivalTime.clock,let d=stop.departureTime.clock else{return nil}
            return a.forwardWithinPeriod(to:d,periodHours:periodHours)?.seconds
        }
        return zip(planned.dropFirst().dropLast(),actual.dropFirst().dropLast()).compactMap { a,b in
            guard let expected=dwell(a),let observed=dwell(b),observed != expected else{return nil}
            if expected==0 {return "\(b.station)：新增技术停车 \(observed) 秒"}
            return "\(b.station)：停车 \(expected) → \(observed) 秒（\(observed-expected>0 ? "+" : "")\(observed-expected) 秒）"
        }
    }
    static func runningChanges(planned:[TimetableStop],actual:[TimetableStop],periodHours:Int)->[String] {
        guard planned.map(\.station)==actual.map(\.station) else{return []}
        return (0..<max(0,planned.count-1)).compactMap { i in
            guard let a=planned[i].departureTime.clock,let b=planned[i+1].arrivalTime.clock,
                  let c=actual[i].departureTime.clock,let d=actual[i+1].arrivalTime.clock,
                  let p=a.forwardWithinPeriod(to:b,periodHours:periodHours)?.seconds,
                  let q=c.forwardWithinPeriod(to:d,periodHours:periodHours)?.seconds,p != q else{return nil}
            return "\(planned[i].station)→\(planned[i+1].station)：运行时分 \(p) → \(q) 秒（\(q-p>0 ? "+" : "")\(q-p) 秒）"
        }
    }

}
