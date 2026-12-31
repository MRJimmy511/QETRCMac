import Foundation

/// Seeds for joint search. A label describes a departure, relative to the
/// unimpeded timetable. Pass and stop labels are distinct because they incur
/// different ruler allowances. A label never authorizes a timetable change.
enum SingleTrackSlots {
    enum Goal { case feasible, conserveWait, reduceCost }
    struct Seed {
        let offset: Int64
        var waits: [String:Int64]
    }

    private struct Label {
        var start: Int
        var spent: Int
        var conflicts: Int
        var halts = 0
        var key: Int { conflicts - start }
    }

    // Backtrack using the preceding departure and the actual dwell, without
    // copying a path for each possible second. The upper half of the grid denotes a stop.
    private struct Link {
        var previous: Int32
        var wait: Int32
    }

    static func seeds(_ request: RulerPaintPlanner.Request, resolved: RulerDirectScheduler.ResolvedRoute,
                      train: Train, axis: GreedyEventAxis,
                      allowed: Set<Int>, budget: Int64, baseline: Int64, goal: Goal) -> [Seed] {
        let rail = ForbidPolicy.filtering(request.rail,request.forbidSelection), stops = train.stops, period = Int(axis.period)
        let path = resolved.path, legs = resolved.legs
        guard let rule = axis.headwayRules, path.count == stops.count, path.count >= 2,
              period <= 172800, request.searchLimit >= 0, request.searchLimit < period else { return [] }
        guard let windows=ForbidPolicy.index(on:rail,period:axis.period) else{return []}
        let down = path[0] < path[1], direction = down ? 0:1
        let pre = down ? 1:2, post = down ? 2:1
        let extra = allowed.reduce(0) { $0 + legs[$1-1].stopAllowance + legs[$1].startAllowance }
        // Leave one headway of lookahead for a meet that needs cooperation
        // from the other service, even if there is only one permitted halt.
        let lookahead = goal == .feasible ? Int(max(rule.trackingSeconds,rule.stationClearanceSeconds)) : 0
        let width = request.searchLimit + min(period-Int(baseline)-1, Int(budget)+extra+lookahead) + 1
        // Keep the predecessor store bounded even on imported huge networks.
        guard width > 0, path.count <= 8_000_000 / width else {return []}
        let single = zip(path,path.dropFirst()).map { a,b in
            RulerDepartureAdvice.isSingle(rail,from:a,to:b)
        }
        let gap = Int(rule.trackingSeconds), clearance = Int(rule.stationClearanceSeconds)
        // Only the ranking of unverified seeds changes. Mixed proposals
        // still have to clear every conflict using real existing-train moves.
        let conserveWait = goal == .conserveWait
        let penalty = goal == .reduceCost ? gap : width + period
        var links = [[Link]]()
        var current = [Label?](repeating:nil,count:2*width)
        for t in 0...request.searchLimit { current[width+t] = Label(start:t,spent:0,conflicts:0) }
        for i in legs.indices {
            if Task.isCancelled {return []}
            let a = path[i], b = path[i+1], leg = legs[i]
            guard let rawDeparture=stops[i].departureTime.seconds else{return []}
            let departure = Int(rawDeparture)
            let destination = i+1 == stops.count-1
            let starts = i == 0 || stops[i].hasStop, ends = destination || stops[i+1].hasStop
            let events = axis.events[a] ?? [], arrivals = axis.events[b] ?? []
            let exit = Dictionary(arrivals.filter{$0.position & pre != 0}.map{($0.line,$0)},uniquingKeysWith:{first,_ in first})
            var next = [Label?](repeating:nil,count:2*width)
            let empty = Link(previous:0,wait:0)
            var parent = [Link](repeating:empty,count:2*width)
            for halt in [false,true] where halt == ends || allowed.contains(i+1) {
                let base = halt ? width : 0
                for stopped in [false,true] where stopped == starts || allowed.contains(i) {
                    let src = stopped ? width : 0
                    let runtime = leg.runtime + (stopped ? leg.startAllowance:0) + (halt ? leg.stopAllowance:0)
                    guard runtime < period else {continue}
                    let added = (stopped && !starts ? leg.startAllowance:0) + (halt && !ends ? leg.stopAllowance:0)
                    guard added < width else {continue}
                    // Project each forbidden interval onto the departure clock.
                    // Strict inequalities preserve an exactly legal headway.
                    var changes = [Int](repeating:0,count:width+1)
                    func block(_ lower:Int,_ upper:Int,weight:Int = 1) {
                        guard lower<=upper else{return}
                        let start = ((lower-departure)%period+period)%period
                        var l = start-period; let length = min(period,upper-lower+1)
                        while l < width {
                            if l+length>0 {
                                changes[max(0,l)] += weight
                                changes[min(width,l+length)] -= weight
                            }
                            l += period
                        }
                    }
                    let fromSingle = single[i] || (!stopped && i>0 && single[i-1])
                    let toSingle = single[i] || (!halt && !destination && single[i+1])
                    for e in events {
                        let same = e.direction == direction
                        let left = Int(e.time)
                        if same || fromSingle {
                            let g = same && (!stopped || e.position & post != 0) ? gap:clearance
                            block(left-g+1,left+g-1)
                        }
                        guard (same || single[i]),e.position & post != 0,let other=exit[e.line] else {continue}
                        let right = left + (same ? Int(axis.gap(e.time,other.time)) : -Int(axis.gap(other.time,e.time))) - runtime
                        let g = same ? gap:clearance
                        block(min(left,right)-g+1,max(left,right)+g-1)
                    }
                    for e in arrivals where e.direction == direction || toSingle {
                        let g = e.direction == direction && (!halt || e.position & pre != 0) ? gap:clearance
                        let t = Int(e.time)-runtime
                        block(t-g+1,t+g-1)
                    }
                    for w in windows.windows(from:a,to:b) where runtime>0 {
                        if let band=w.shiftedBand(departure:0,arrival:Int64(runtime),period:axis.period) {block(Int(band.lowerBound),Int(band.upperBound),weight:1_000_000)}
                    }
                    var count = 0
                    for t in 0..<(width-added) {
                        count += changes[t]
                        guard count < 1_000_000, var label=current[src+t] else {continue}
                        label.conflicts += count*penalty
                        let j = base+t+added
                        if let old=next[j] {
                            if conserveWait ? old.conflicts+old.spent <= label.conflicts+label.spent :
                                (old.key,old.halts) <= (label.key,label.halts) {continue}
                        }
                        next[j]=label
                        parent[j]=Link(previous:Int32(src+t),wait:0)
                    }
                }
                if halt && !ends {
                    // At fixed departure y all arrivals x<y pay the same
                    // elapsed cost y-start. Keep the best prefix, not just
                    // the earliest reachable departure. The optional second
                    // sweep ranks labels by remaining dwell budget instead.
                    var winner:Label?
                    var link=empty, arrival=0, bestKey=Int.max
                    for y in width..<2*width {
                        let incoming=next[y], prior=parent[y]
                        next[y]=nil
                        if var value=winner {
                            value.spent += y-arrival
                            value.halts += 1
                            next[y]=value
                            parent[y]=Link(previous:link.previous,wait:Int32(y-arrival))
                        }
                        if let incoming {
                            let key = conserveWait ? incoming.conflicts+incoming.spent-y : incoming.key
                            // For the same journey cost, prefer fewer technical stops.
                            // Only in the budget pass does residual dwell dominate.
                            if key < bestKey || (key == bestKey && incoming.halts < (winner?.halts ?? Int.max)) {
                                bestKey=key
                                winner=incoming;link=prior;arrival=y
                            }
                        }
                    }
                }
            }
            links.append(parent)
            current=next
        }
        var best = [Int:(rank:Int,index:Int)]()
        var near: (excess:Int,index:Int)?
        for t in 0..<width {
            guard let label=current[width+t],t-label.start+Int(baseline)<period else{continue}
            if label.spent>budget {
                // A meet just beyond the dwell budget can still be useful:
                // move the other service for the remaining seconds. Keep only
                // one such proposal and recheck it from scratch after trimming.
                let excess=label.spent-Int(budget)
                if goal == .feasible && label.conflicts==0 && excess < (near?.excess ?? Int.max) {
                    near=(excess,width+t)
                }
                continue
            }
            let bucket=label.start / max(1,(request.searchLimit+1)/8)
            let rank=label.key+t
            if best[bucket]?.rank ?? Int.max > rank {best[bucket]=(rank,width+t)}
        }
        func backtrack(_ index:Int,trim:Int=0)->Seed {
            var cursor=index, waits=[String:Int64](), remaining=trim
            for i in links.indices.reversed() {
                let edge=links[i][cursor]
                let cut=min(remaining,Int(edge.wait))
                remaining-=cut
                if edge.wait>cut {waits[stops[i+1].station]=Int64(edge.wait)-Int64(cut)}
                cursor=Int(edge.previous)
            }
            return Seed(offset:Int64(cursor-width),waits:waits)
        }
        var result=best.values.sorted{($0.rank,$0.index)<($1.rank,$1.index)}.map{backtrack($0.index)}
        if let near {result.append(backtrack(near.index,trim:near.excess))}
        return result
    }
}
