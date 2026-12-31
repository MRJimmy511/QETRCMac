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
        // Decode each peer event once. The candidate grid can contain many
        // thousands of offsets on a long line; no dictionary or clock decoding
        // should happen inside the offset loops.
        let times = table.map { (arrival:$0.arrivalTime.seconds!, departure:$0.departureTime.seconds!, stops:$0.hasStop) }
        let peerEvents = table.map { stop in
            peers.compactMap { peer -> (arrival:Int64?,departure:Int64?,stops:Bool)? in
                guard let row=peer[stop.station] else{return nil}
                return (row.arrivalTime.seconds,row.departureTime.seconds,row.hasStop)
            }
        }
        func eventChecks(_ index:Int,_ arrival:Bool)->[(difference:Int64,minimum:Int64)] {
            if (arrival && index==0) || (!arrival && index==n-1) {return []}
            let row=times[index], clock=arrival ? row.arrival:row.departure
            return peerEvents[index].flatMap { peer in
                let pass = !peer.stops || !row.stops
                return [(peer.arrival,pass || arrival ? gap:rule.stationClearanceSeconds),
                        (peer.departure,pass || !arrival ? gap:rule.stationClearanceSeconds)].compactMap { value, minimum in
                    value.map { (clock-$0,minimum) }
                }
            }
        }
        let arrivals=table.indices.map { i in
            let checks=eventChecks(i,true)
            return shifts.map { offset in checks.allSatisfy { abs(signed($0.difference+offset)) >= $0.minimum } }
        }
        let departures=table.indices.map { i in
            let checks=eventChecks(i,false)
            return shifts.map { offset in checks.allSatisfy { abs(signed($0.difference+offset)) >= $0.minimum } }
        }
        let allowedLeg=(0..<n-1).map { i in
            let differences=peers.compactMap { peer -> (Int64,Int64)? in
                guard let a=peer[table[i].station]?.departureTime.seconds,let b=peer[table[i+1].station]?.arrivalTime.seconds else{return nil}
                return (times[i].departure-a,times[i+1].arrival-b)
            }
            return shifts.enumerated().map { j,delta -> Bool in
                guard departures[i][j],arrivals[i+1][j] else{return false}
                for (a,b) in differences {
                    let left=signed(a+delta),right=signed(b+delta)
                    // Ignore a spurious half-period order flip between distant runs.
                    if abs(left-right)>period/2 {continue}
                    if !((left >= gap && right >= gap) || (left <= -gap && right <= -gap)){return false}
                }
                return true
            }
        }
        var costs=shifts.indices.map { allowedLeg[0][$0] ? abs(shifts[$0]) : Int64.max }
        var travel=shifts.map { abs($0) }
        var parents=[[Int32]]()
        if n>2 {for i in 1..<n-1 {
            if Task.isCancelled{return []}
            let stop=table[i],row=times[i]
            let dwell=(row.departure-row.arrival+period)%period
            let permission=TrainRailwayBinding.stationIndex(named:stop.station,on:railway).map{railway.stations[$0].allowsOvertaking} ?? false
            let peerDifferences:[(Int64,Int64)]=permission ? []:peerEvents[i].compactMap { peer in
                guard let a=peer.arrival,let d=peer.departure else{return nil}
                return (row.arrival-a,row.departure-d)
            }
            func lawful(_ incoming:Int64,_ outgoing:Int64)->Bool {
                !peerDifferences.contains { a,b in
                    let l=signed(a+incoming),r=signed(b+outgoing)
                    return abs(l-r)<period/2 && (l<0) != (r<0)
                }
            }
            var next=[Int64](repeating:.max,count:m), distance=[Int64](repeating:0,count:m)
            var parent=[Int32](repeating:-1,count:m)
            func consider(_ k:Int,_ j:Int) {
                let cost=costs[k]+abs(shifts[j]-shifts[k])
                guard cost<next[j] || (cost==next[j] && k<Int(parent[j])) else{return}
                next[j]=cost
                distance[j]=travel[k]+abs(shifts[j])
                parent[j]=Int32(k)
            }
            if !row.stops {
                for j in shifts.indices where allowedLeg[i][j] && costs[j] != .max && lawful(shifts[j],shifts[j]) {
                    consider(j,j)
                }
            } else {
                // min(cost[k]+|out-in|) splits into two sliding minima.
                // Require a positive dwell strictly shorter than one period.
                for side:Int64 in [1,-1] {
                    var queue=[Int](),head=0
                    let span=side==1 ? period-dwell : dwell
                    func key(_ k:Int)->Int64 {costs[k]-side*shifts[k]}
                    for step in shifts.indices {
                        let j=side==1 ? step:m-1-step
                        if costs[j] != .max {
                            while queue.count>head,let k=queue.last,
                                  key(k)>key(j) || (key(k)==key(j) && k>j) {queue.removeLast()}
                            queue.append(j)
                        }
                        while head<queue.count && abs(shifts[j]-shifts[queue[head]])>=span {head+=1}
                        guard allowedLeg[i][j],head<queue.count else{continue}
                        let best=queue[head]
                        if lawful(shifts[best],shifts[j]) {
                            consider(best,j)
                        } else {
                            // A no-overtake rule depends on both offsets.
                            // Check alternatives exactly if the minimum is illegal.
                            var k=j
                            while shifts.indices.contains(k), abs(shifts[j]-shifts[k])<span {
                                if costs[k] != .max && lawful(shifts[k],shifts[j]) {consider(k,j)}
                                k-=Int(side)
                            }
                        }
                    }
                }
            }
            parents.append(parent)
            costs=next
            travel=distance
        }}
        let ranked=shifts.indices.filter{costs[$0] != .max && travel[$0]>0}.sorted {
            (costs[$0],travel[$0],$0)<(costs[$1],travel[$1],$1)
        }
        return ranked.prefix(limit).compactMap { end in
            var cursor=end,offsets=[shifts[end]]
            for parent in parents.reversed() {
                cursor=Int(parent[cursor])
                offsets.append(shifts[cursor])
            }
            offsets.reverse()
            var output=table
            for i in output.indices {
                let incoming=offsets[max(0,i-1)],outgoing=offsets[min(i,n-2)]
                guard let a=table[i].arrivalTime.clock?.shifted(bySeconds:incoming,periodHours:periodHours),let d=table[i].departureTime.clock?.shifted(bySeconds:outgoing,periodHours:periodHours) else{return nil}
                output[i].arrivalTime=table[i].arrivalTime.replacingClock(a); output[i].departureTime=table[i].departureTime.replacingClock(d)
            }
            guard TrainTimeCalculations.expand(output,periodHours:periodHours) != nil else{return nil}
            return Candidate(stops:output,offsets:offsets,cost:costs[end])
        }
    }
}
