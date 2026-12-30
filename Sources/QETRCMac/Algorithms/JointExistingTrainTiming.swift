import Foundation

/// Jointly choose an origin shift and each booked station's dwell change.
/// An offset is attached to the entire next running interval, so interval
/// runtimes remain unchanged. This is a bounded candidate generator; the
/// independent document audit must still accept every candidate.
enum JointExistingTrainTiming {
    struct Candidate {
        let stops:[TimetableStop]
        let offsets:[Int64] // one offset per interval
        let cost:Int64
    }
    private struct State {let cost:Int64;let offsets:[Int64]}
    static func candidates(source:Train,focus:[Train],railway:Railway,periodHours:Int,maxShift:Int64,limit:Int=3)->[Candidate] {
        guard let period=TrainTimeCalculations.periodSeconds(periodHours),let rule=railway.headwayRules,
              source.stops.count>=2,maxShift>0,limit>0,
              let first=source.stops.first.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),
              let last=source.stops.last.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),first != last else{return []}
        let table=source.stops,n=table.count,gap=rule.trackingSeconds
        let peers=focus.compactMap { train -> [String:TimetableStop]? in
            guard let a=train.stops.first.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),
                  let b=train.stops.last.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),a != b,(a<b)==(first<last) else{return nil}
            return Dictionary(train.stops.map{($0.station,$0)},uniquingKeysWith:{a,_ in a})
        }
        guard !peers.isEmpty,table.allSatisfy({$0.arrivalTime.seconds != nil && $0.departureTime.seconds != nil}) else{return []}
        func signed(_ t:Int64)->Int64 {var x=t%period;if x>period/2{x-=period};if x < -period/2{x+=period};return x}
        var values:Set<Int64>=[-maxShift,0,maxShift]
        // Event-gap boundaries identify candidate origin offsets and interval
        // offsets. Include both sides of each peer event, not just one station.
        for stop in table {for peer in peers {guard let other=peer[stop.station] else{continue}
            for t in [stop.arrivalTime.seconds!,stop.departureTime.seconds!] {for v in [other.arrivalTime.seconds,other.departureTime.seconds].compactMap({$0}) {
                let center=signed(v-t)
                for g in [rule.stationClearanceSeconds,gap] {for x in [center-g,center+g] where abs(x)<=maxShift {values.insert(x)}}
            }}
        }}
        let shifts=values.sorted(),m=shifts.count
        // Precompute arrival/departure event feasibility. A pass is an event on
        // both sides; stopping arrival/departure use distinct event sides.
        func eventClear(_ index:Int,_ delta:Int64,_ arrival:Bool)->Bool {
            if (arrival && index==0) || (!arrival && index==n-1) {return true}
            let stop=table[index],t=arrival ? stop.arrivalTime.seconds!:stop.departureTime.seconds!
            for peer in peers {guard let other=peer[stop.station] else{continue}
                let pass = !other.hasStop
                for (v,sameSide) in [(other.arrivalTime.seconds,arrival),(other.departureTime.seconds,!arrival)] {
                    guard let v else{continue}
                    let req=pass || !stop.hasStop || sameSide ? gap:rule.stationClearanceSeconds
                    if abs(signed(t+delta-v))<req{return false}
                }
            }
            return true
        }
        let arrivals=table.indices.map{i in shifts.map{eventClear(i,$0,true)}}
        let departures=table.indices.map{i in shifts.map{eventClear(i,$0,false)}}
        let allowedLeg=(0..<n-1).map { i in shifts.enumerated().map { j,delta -> Bool in
            guard departures[i][j],arrivals[i+1][j] else{return false}
            for peer in peers {
                guard let a=peer[table[i].station]?.departureTime.seconds,let b=peer[table[i+1].station]?.arrivalTime.seconds else{continue}
                let left=signed(table[i].departureTime.seconds!+delta-a),right=signed(table[i+1].arrivalTime.seconds!+delta-b)
                // Ignore a spurious half-period order flip between distant runs.
                if abs(left-right)>period/2 {continue}
                if !((left >= gap && right >= gap) || (left <= -gap && right <= -gap)){return false}
            }
            return true
        }}
        var states:[State?]=shifts.enumerated().map { j,d in allowedLeg[0][j] ? State(cost:abs(d),offsets:[d]):nil }
        if n>2 {for i in 1..<n-1 {
            if Task.isCancelled{return []}
            let stop=table[i],a=stop.arrivalTime.seconds!,d=stop.departureTime.seconds!
            let dwell=(d-a+period)%period
            let permission=TrainRailwayBinding.stationIndex(named:stop.station,on:railway).map{railway.stations[$0].allowsOvertaking} ?? false
            var next=[State?](repeating:nil,count:m)
            for j in 0..<m where allowedLeg[i][j] {
                let out=shifts[j]
                for k in 0..<m {guard let previous=states[k] else{continue};let incoming=shifts[k]
                    guard stop.hasStop ? dwell+out-incoming>0 : out==incoming else{continue}
                    if !permission && peers.contains(where:{peer in
                        guard let p=peer[stop.station],let pa=p.arrivalTime.seconds,let pd=p.departureTime.seconds else{return false}
                        let l=signed(a+incoming-pa),r=signed(d+out-pd)
                        return abs(l-r)<period/2 && (l<0) != (r<0)
                    }) {continue}
                    let cost=previous.cost+abs(out-incoming)
                    if let existing=next[j],existing.cost<=cost {continue}
                    next[j]=State(cost:cost,offsets:previous.offsets+[out])
                }
            }
            states=next
        }}
        return states.compactMap{$0}.filter{$0.offsets.contains(where:{$0 != 0})}.sorted{($0.cost,$0.offsets.map{abs($0)}.reduce(0,+))<($1.cost,$1.offsets.map{abs($0)}.reduce(0,+))}.prefix(limit).compactMap { state in
            var output=table
            for i in output.indices {
                let incoming=state.offsets[max(0,i-1)],outgoing=state.offsets[min(i,n-2)]
                guard let a=table[i].arrivalTime.clock?.shifted(bySeconds:incoming,periodHours:periodHours),let d=table[i].departureTime.clock?.shifted(bySeconds:outgoing,periodHours:periodHours) else{return nil}
                output[i].arrivalTime=table[i].arrivalTime.replacingClock(a); output[i].departureTime=table[i].departureTime.replacingClock(d)
            }
            guard TrainTimeCalculations.expand(output,periodHours:periodHours) != nil else{return nil}
            return Candidate(stops:output,offsets:state.offsets,cost:state.cost)
        }
    }
}
