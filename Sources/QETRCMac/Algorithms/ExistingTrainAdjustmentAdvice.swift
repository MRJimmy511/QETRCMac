import Foundation

/// Suggestions only: try shifting existing scheduled events in either direction,
/// with all affected prior or subsequent events moved coherently. Neither the
/// caller's document nor an existing train is mutated. A suggestion needs a
/// full independent recheck of both affected trains.
enum ExistingTrainAdjustmentAdvice {
    struct Suggestion:Equatable {
        let train:String
        let trainID:UUID
        let originalStops:[TimetableStop]
        let adjustedStops:[TimetableStop]
        let station:String
        let waitSeconds:Int64 // signed shift of the selected event
        let prefixShiftSeconds:Int64
        let oldDeparture:Int64
        let newDeparture:Int64
        var jointOffsets:[Int64]?=nil
        var adjustmentCost:Int64 {
            if let offsets=jointOffsets,let first=offsets.first {
                return abs(first)+zip(offsets,offsets.dropFirst()).reduce(0){$0+abs($1.1-$1.0)}
            }
            return abs(prefixShiftSeconds)+abs(waitSeconds-prefixShiftSeconds)
        }
        var summary:String {
            func change(_ value:Int64)->String {value==0 ? "恢复原时刻":(value<0 ? "提前 \(abs(value)) 秒":"延后 \(value) 秒")}
            if let offsets=jointOffsets,let first=offsets.first {
                var parts:[String]=[]
                if first != 0 {parts.append("始发时刻\(change(first))")}
                for i in offsets.indices.dropFirst() where offsets[i] != offsets[i-1] {
                    let dwell=offsets[i]-offsets[i-1]
                    parts.append("\(originalStops[i].station) 停车\(dwell>0 ? "增加":"缩短") \(abs(dwell)) 秒，后续时刻\(change(offsets[i]))")
                }
                return parts.joined(separator:"；")
            }
            let prefix=prefixShiftSeconds==0 ? "":"；本站到达及前序事件\(change(prefixShiftSeconds))"
            return "在 \(station) 出发\(change(waitSeconds))，\(TrainTimeCalculations.display(oldDeparture)) → \(TrainTimeCalculations.display(newDeparture))，后续事件等量\(change(waitSeconds))\(prefix)"
        }
    }

    struct Plan:Equatable {
        let adjustments:[Suggestion]
        var totalWait:Int64 { adjustments.reduce(0){sum,item in
            sum+item.adjustmentCost
        } }
        var affectedCount:Int { adjustments.count }
        var changedEventCount:Int {
            adjustments.reduce(0){count,item in count+zip(item.originalStops,item.adjustedStops).reduce(0){
                $0+($1.0.arrivalTime.seconds != $1.1.arrivalTime.seconds ? 1:0)+($1.0.departureTime.seconds != $1.1.departureTime.seconds ? 1:0)
            }}
        }
        var trainNumbers:String { adjustments.map(\.train).joined(separator:"、") }
        static func preferred(_ a:Plan,_ b:Plan)->Bool {
            (a.totalWait,a.affectedCount,a.changedEventCount) <
            (b.totalWait,b.affectedCount,b.changedEventCount)
        }
    }

    private struct Blocker {
        var stations=Set<String>()
        var minimumDelay:Int64=1
        var minimumAdvance:Int64=1
    }
    private struct SearchState {
        var document:DiagramDocument
        var adjustments:[Suggestion]
        var plan:Plan { .init(adjustments:adjustments) }
    }

    static func suggest(document:DiagramDocument,railway:Railway,proposed:Train,
                        maxWait:Int64=600,maxTrials:Int=18,bindings:DocumentBindingResult?=nil)->Suggestion? {
        suggestCombined(document:document,railway:railway,proposed:proposed,maxAffected:1,
                        maxWait:maxWait,maxTrials:maxTrials,beamWidth:6,precomputedBindings:bindings)?.adjustments.first
    }

    /// Bounded multi-train search. Intermediate states may still have
    /// conflicts; only a fully audited plan is returned. New train timings
    /// stay fixed, and each affected existing train is changed at most once.
    static func suggestCombined(document:DiagramDocument,railway:Railway,proposed:Train,
                                maxAffected:Int?=nil,maxWait:Int64=600,maxTrials:Int=96,beamWidth:Int=5,precomputedBindings:DocumentBindingResult?=nil,upperCost:Int64?=nil)->Plan? {
        guard (maxAffected ?? 1)>0,maxWait>0,maxTrials>0,beamWidth>0,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var occupied=document;occupied.trains.append(proposed)
        // All candidates preserve train identity, station order and assigned paths.
        // Bind topology once; only event times need recalculation.
        let bindings=precomputedBindings ?? TrainRailwayBinding.bind(document:occupied)
        let depthLimit=min(maxAffected ?? document.trains.count,maxTrials)
        guard depthLimit>0 else{return nil}
        var beam=[SearchState(document:occupied,adjustments:[])]
        var tried=0
        var bestPlan:Plan?
        var seen=Set<String>()
        func measure(_ state:SearchState)->(Int,[UUID:Blocker]) {
            let affected=Set(state.adjustments.map(\.trainID)+[proposed.id])
            let input=RunningLineInput(state.document,bindings:bindings)
            var axes:[UUID:GreedyEventAxis]=[:]
            var headways:[UUID:[Conflict]]=[:]
            var blockers:[UUID:Blocker]=[:]
            let report=input.analyze(focusingIDs:affected)
            var score=report.count + report.bufferViolations + report.uncertain + (report.validPeriod ? 0:1000)
            // Build continuous-line geometry once per candidate, not per adjusted train.
            for focus in state.document.trains where affected.contains(focus.id) {
                for row in report.bufferDetails where row.firstID==focus.id || row.secondID==focus.id {
                    let first=row.firstID==focus.id
                    let other=first ? row.secondID:row.firstID
                    guard !affected.contains(other) else{continue}
                    let offset=max(first ? row.firstLeft-row.secondLeft:row.secondLeft-row.firstLeft,
                                   first ? row.firstRight-row.secondRight:row.secondRight-row.firstRight)
                    let before=max(first ? row.secondLeft-row.firstLeft:row.firstLeft-row.secondLeft,
                                   first ? row.secondRight-row.firstRight:row.firstRight-row.secondRight)
                    let delay=max(1,Int64(ceil(offset+Double(row.trackingSeconds)-1e-7)))
                    let advance=max(1,Int64(ceil(before+Double(row.trackingSeconds)-1e-7)))
                    var b=blockers[other] ?? Blocker()
                    b.stations.formUnion([row.from,row.to])
                    b.minimumDelay=max(b.minimumDelay,delay);b.minimumAdvance=max(b.minimumAdvance,advance);blockers[other]=b
                }
                // Focusing each affected train also captures propagated conflicts
                // with unrelated existing trains on other bound railways.
                let boundRailways=Set(bindings.trains[focus.id]?.runs.map(\.railwayID) ?? [])
                for rail in state.document.railways where boundRailways.contains(rail.id) {
                    if axes[rail.id]==nil {
                        let rule=rail.headwayRules ?? .legacyDiagnostic
                        axes[rail.id]=GreedyEventAxis.build(document:state.document,railway:rail,excluding:nil,defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings)
                    }
                    guard let axis=axes[rail.id] else{continue}
                    if headways[rail.id]==nil {headways[rail.id]=DiagramAnalysis.configuredHeadwayConflicts(axis:axis,railway:rail)}
                    let gaps=(headways[rail.id] ?? []).filter{$0.firstTrain==focus.number || $0.secondTrain==focus.number}
                    score += gaps.count
                    for item in gaps {
                        let number=item.firstTrain==focus.number ? item.secondTrain:item.firstTrain
                        guard let other=state.document.trains.first(where:{$0.number==number}),!affected.contains(other.id) else{continue}
                        var b=blockers[other.id] ?? Blocker()
                        let otherFirst=item.firstTrain==other.number
                        let gap=item.gapSeconds,required=item.requiredGapSeconds
                        b.stations.insert(item.location)
                        b.minimumDelay=max(b.minimumDelay,max(1,otherFirst ? required+gap:required-gap))
                        b.minimumAdvance=max(b.minimumAdvance,max(1,otherFirst ? required-gap:required+gap))
                        blockers[other.id]=b
                    }
                    if StationOperationPolicy.hasRestrictions(rail) {
                        let policy=StationOperationPolicy.blockers(axis:axis,railway:rail,table:focus.stops,excluding:focus.id)
                        score += policy.values.reduce(0){$0+$1.count}
                        let period=TrainTimeCalculations.periodSeconds(state.document.options.periodHours) ?? 86400
                        let required=(rail.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds
                        func signed(_ value:Int64)->Int64 {
                            var x=value%period
                            if x>period/2 {x-=period}
                            if x < -period/2 {x+=period}
                            return x
                        }
                        for (id,stations) in policy where !affected.contains(id) {
                            var b=blockers[id] ?? Blocker();b.stations.formUnion(stations)
                            if let old=state.document.trains.first(where:{$0.id==id}) {
                                for station in stations {
                                    guard let f=focus.stops.first(where:{$0.station==station}),
                                          let o=old.stops.first(where:{$0.station==station}),
                                          let fa=f.arrivalTime.seconds,let fd=f.departureTime.seconds,
                                          let oa=o.arrivalTime.seconds,let od=o.departureTime.seconds else{continue}
                                    b.minimumDelay=max(b.minimumDelay,max(1,signed(fd-oa)+required))
                                    b.minimumAdvance=max(b.minimumAdvance,max(1,signed(od-fa)+required))
                                }
                            }
                            blockers[id]=b
                        }
                    }
                }
            }
            return (score,blockers)
        }
        func adjusted(_ train:Train,position:Int,delta:Int64,wholeAdvance:Bool=false,forcedPrefix:Int64?=nil)->Suggestion? {
            let hours=document.options.periodHours
            guard train.stops.indices.contains(position),position<train.stops.count-1,delta != 0,
                  position==0 || train.stops[position].hasStop,
                  let oldDeparture=train.stops[position].departureTime.seconds,
                  let arrive=train.stops[position].arrivalTime.clock,
                  let depart=train.stops[position].departureTime.clock,
                  let dwell=arrive.forwardWithinPeriod(to:depart,periodHours:hours)?.seconds else{return nil}
            // A negative shift may propagate to the arrival and all earlier
            // events to retain a nonnegative dwell. Preserve at least a
            // second at a booked intermediate halt. A whole-train option
            // preserves all dwell times, including at the start.
            let prefix:Int64
            if position==0 {prefix=delta}
            else if let forcedPrefix {prefix=forcedPrefix}
            else if delta>=0 {prefix=0}
            else if wholeAdvance {prefix=delta}
            else {prefix=min(0,delta+dwell-1)}
            guard dwell+delta-prefix>=0,position==0 || dwell+delta-prefix>0 else{return nil}
            var table=train.stops
            for i in table.indices {
                let arrivalShift=i<=position ? prefix:delta
                let departureShift=i<position ? prefix:delta
                guard let a=table[i].arrivalTime.clock?.shifted(bySeconds:arrivalShift,periodHours:hours),
                      let d=table[i].departureTime.clock?.shifted(bySeconds:departureShift,periodHours:hours) else{return nil}
                table[i].arrivalTime=table[i].arrivalTime.replacingClock(a)
                table[i].departureTime=table[i].departureTime.replacingClock(d)
            }
            guard TrainTimeCalculations.expand(table,periodHours:hours) != nil,
                  let newDeparture=table[position].departureTime.seconds else{return nil}
            return .init(train:train.number,trainID:train.id,originalStops:train.stops,adjustedStops:table,
                         station:train.stops[position].station,waitSeconds:delta,prefixShiftSeconds:prefix,
                         oldDeparture:oldDeparture,newDeparture:newDeparture)
        }
        for depth in 0..<depthLimit {
            if Task.isCancelled {return nil}
            // Spend a bounded amount per layer rather than imposing a limit
            // on the number of affected trains. Sparse searches can continue
            // to later depths until the shared trial budget is exhausted.
            let layers=max(1,min(8,depthLimit))
            let layerLimit=depth==depthLimit-1 ? maxTrials:min(maxTrials,tried+max(1,maxTrials/layers))
            var next:[(score:Int,state:SearchState)]=[]
            for (stateIndex,state) in beam.enumerated() {
                let stateLimit=min(layerLimit,tried+max(1,(layerLimit-tried)/max(1,beam.count-stateIndex)))
                if Task.isCancelled {return nil}
                let (_,blockers)=measure(state)
                let ranked=blockers.keys.sorted{(min(blockers[$0]!.minimumDelay,blockers[$0]!.minimumAdvance),$0.uuidString)<(min(blockers[$1]!.minimumDelay,blockers[$1]!.minimumAdvance),$1.uuidString)}
                var candidates:[Suggestion]=[]
                var exactWhole:[Suggestion]=[]
                var overtakingWaits:[Suggestion]=[]
                var joint:[Suggestion]=[]
                for id in ranked.prefix(5) {
                    guard let source=state.document.trains.first(where:{$0.id==id}),let b=blockers[id],
                          source.stops.contains(where:{b.stations.contains($0.station)}) else{continue}
                    // A whole-train move can be farther from the original time
                    // than the local dwell/shift heuristic. Search all allowed
                    // seconds using the exact event-axis mask before ranking
                    // the sampled timing actions. Audit the complete plan below.
                    if depth==0, let rule=railway.headwayRules,
                       source.stops.allSatisfy({TrainRailwayBinding.stationIndex(named:$0.station,on:railway) != nil}) {
                        var without=state.document
                        without.trains.removeAll(where:{$0.id==source.id})
                        if let slots=RulerDepartureAdvice.verifiedSuggestion(document:without,railway:railway,proposed:source,
                            rule:rule,windowSeconds:Int(min(maxWait,Int64(Int.max))),bindings:bindings) {
                            for delta in [slots.before,slots.after].compactMap({$0}) {
                                if let candidate=adjusted(source,position:0,delta:delta) {exactWhole.append(candidate)}
                            }
                        }
                    }
                    // An overtake is a change of order at a permitted station, not
                    // a uniform shift large enough to clear every conflicting edge.
                    // Derive the wait from the proposed train's actual passage at
                    // that station. Reserve these candidates even when the generic
                    // edge-based delay is much larger or the station is not among
                    // the last two stops before the first reported conflict.
                    if let rule=railway.headwayRules,
                       let period=TrainTimeCalculations.periodSeconds(document.options.periodHours),
                       let sourceFirst=source.stops.first.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),
                       let sourceLast=source.stops.last.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),
                       let proposedFirst=proposed.stops.first.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),
                       let proposedLast=proposed.stops.last.flatMap({TrainRailwayBinding.stationIndex(named:$0.station,on:railway)}),
                       (sourceFirst<sourceLast)==(proposedFirst<proposedLast) {
                        let gap=max(rule.trackingSeconds,rule.stationClearanceSeconds)
                        func signed(_ t:Int64)->Int64 {var x=t%period;if x>period/2{x-=period};if x < -period/2{x+=period};return x}
                        for i in source.stops.indices.dropFirst().dropLast() where source.stops[i].hasStop {
                            let stop=source.stops[i]
                            guard let idx=TrainRailwayBinding.stationIndex(named:stop.station,on:railway),
                                  railway.stations[idx].allowsOvertaking,
                                  let fast=proposed.stops.first(where:{$0.station==stop.station}),
                                  let a=stop.arrivalTime.seconds,let d=stop.departureTime.seconds,
                                  let fa=fast.arrivalTime.seconds,let fd=fast.departureTime.seconds else{continue}
                            let delay=signed(fd-d)+gap
                            let advance=min(0,signed(fa-a)-gap)
                            guard delay>0,delay<=maxWait,advance >= -maxWait else{continue}
                            if let item=adjusted(source,position:i,delta:delay,forcedPrefix:advance) {overtakingWaits.append(item)}
                        }
                    }
                    // Solve the origin shift and all booked dwell changes on the
                    // same path, against the new train and already adjusted trains.
                    let focusIDs=Set(state.adjustments.map(\.trainID)+[proposed.id])
                    let focus=state.document.trains.filter{focusIDs.contains($0.id)}
                    for result in JointExistingTrainTiming.candidates(source:source,focus:focus,railway:railway,periodHours:document.options.periodHours,maxShift:maxWait) {
                        let pos=result.offsets.indices.dropFirst().first(where:{result.offsets[$0] != result.offsets[$0-1]}) ?? 0
                        guard let old=source.stops[pos].departureTime.seconds,let new=result.stops[pos].departureTime.seconds else{continue}
                        let item=Suggestion(train:source.number,trainID:source.id,originalStops:source.stops,adjustedStops:result.stops,station:source.stops[pos].station,waitSeconds:result.offsets[pos],prefixShiftSeconds:result.offsets[max(0,pos-1)],oldDeparture:old,newDeparture:new,jointOffsets:result.offsets)
                        joint.append(item)
                    }
                    // Every booked intermediate stop participates in candidate
                    // generation, not just two near the reported conflict. A
                    // later stop can also change a propagated prefix shift.
                    let positions=Array(source.stops.indices.dropFirst().dropLast().filter{source.stops[$0].hasStop})
                    let positive=Set([b.minimumDelay,b.minimumDelay+15,b.minimumDelay+30,b.minimumDelay+60,b.minimumDelay+120,maxWait]).filter{$0>0 && $0<=maxWait}.sorted().prefix(4)
                    let negative=Set([b.minimumAdvance,b.minimumAdvance+15,b.minimumAdvance+30,b.minimumAdvance+60,b.minimumAdvance+120,maxWait]).filter{$0>0 && $0<=maxWait}.sorted().prefix(4)
                    for station in positions+[0] {
                        for delta in positive {
                            if let item=adjusted(source,position:station,delta:delta) {candidates.append(item)}
                        }
                        for magnitude in negative {
                            if let item=adjusted(source,position:station,delta:-magnitude) {candidates.append(item)}
                            if station>0,let item=adjusted(source,position:station,delta:-magnitude,wholeAdvance:true),
                               !candidates.contains(item) {candidates.append(item)}
                        }
                    }
                }
                candidates.sort{(abs($0.waitSeconds),abs($0.prefixShiftSeconds),$0.train,$0.station)<(abs($1.waitSeconds),abs($1.prefixShiftSeconds),$1.train,$1.station)}
                exactWhole.sort{(abs($0.waitSeconds),$0.train)<(abs($1.waitSeconds),$1.train)}
                // Reserve actual verified full-shift candidates a place in the
                // bounded action list; small sampled deltas must not crowd out
                // a feasible origin move (e.g. shifting a following local train).
                overtakingWaits.sort{(abs($0.waitSeconds)+abs($0.prefixShiftSeconds),$0.train,$0.station)<(abs($1.waitSeconds)+abs($1.prefixShiftSeconds),$1.train,$1.station)}
                let exact=Array(exactWhole.prefix(max(1,beamWidth)))
                let waits=Array(overtakingWaits.filter{!exact.contains($0)}.prefix(max(1,beamWidth)))
                // Local overtakes are tested first; retain exact whole-train
                // alternatives and enough general actions for propagated conflicts.
                joint.sort{($0.adjustmentCost,$0.train)<($1.adjustmentCost,$1.train)}
                let combined=Array(joint.filter{item in !(waits+exact).contains(where:{$0.trainID==item.trainID && $0.adjustedStops==item.adjustedStops})}.prefix(max(1,beamWidth)))
                let reserved=waits+exact+combined
                let timings=reserved+Array(candidates.filter{!reserved.contains($0)}.prefix(max(0,beamWidth*3-reserved.count)))
                for item in timings {
                    if Task.isCancelled {return nil}
                    if tried>=stateLimit {break}
                    var all=state.adjustments;all.append(item)
                    let plan=Plan(adjustments:all)
                    guard plan.affectedCount<=depthLimit,
                          upperCost.map({plan.totalWait<=$0}) ?? true,
                          bestPlan.map({Plan.preferred(plan,$0)}) ?? true else{continue}
                    let signature=all.sorted{$0.trainID.uuidString<$1.trainID.uuidString}.map{"\($0.trainID):"+$0.adjustedStops.map{"\($0.arrivalTime.seconds ?? -1)/\($0.departureTime.seconds ?? -1)"}.joined(separator:",")}.joined(separator:"|")
                    guard seen.insert(signature).inserted else{continue}
                    var trial=state.document
                    guard let i=trial.trains.firstIndex(where:{$0.id==item.trainID}) else{continue}
                    trial.trains[i].stops=item.adjustedStops
                    tried+=1
                    let candidate=SearchState(document:trial,adjustments:all)
                    let affected=Set(all.map(\.trainID)+[proposed.id])
                    let (score,remaining)=measure(candidate)
                    if score==0 && trial.trains.filter({affected.contains($0.id)}).allSatisfy({clear(trial,$0,bindings:bindings)}) {
                        if bestPlan.map({Plan.preferred(plan,$0)}) ?? true {bestPlan=plan}
                    } else if !remaining.isEmpty && plan.affectedCount<depthLimit {
                        next.append((score,candidate))
                    }
                }
                if tried>=layerLimit {break}
            }
            // A single-train solution need not minimize total seconds. Explore
            // less costly partial plans until the shared bounded budget ends.
            let viable=next.filter{ candidate in
                let cost=candidate.state.plan.totalWait
                return (upperCost.map{cost<$0} ?? true) && (bestPlan.map{cost<$0.totalWait} ?? true)
            }
            if tried>=maxTrials || viable.isEmpty {break}
            let rankedNext=viable.sorted { a,b in a.score==b.score ? Plan.preferred(a.state.plan,b.state.plan) : a.score<b.score }
            beam=rankedNext.prefix(beamWidth).map(\.state)
        }
        return bestPlan
    }

    /// Adopt the whole proposal atomically, after rechecking both trains on
    /// the actual current document. Never apply a stale or partial adjustment.
    static func applying(_ suggestion:Suggestion,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        applying(Plan(adjustments:[suggestion]),proposed:proposed,to:document)
    }

    static func applying(_ plan:Plan,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        guard plan.affectedCount>0,Set(plan.adjustments.map(\.trainID)).count==plan.adjustments.count,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var trial=document
        for suggestion in plan.adjustments {
            guard let index=trial.trains.firstIndex(where:{$0.id==suggestion.trainID && $0.number==suggestion.train}),
                  trial.trains[index].stops==suggestion.originalStops,
                  suggestion.originalStops.count==suggestion.adjustedStops.count else{return nil}
            trial.trains[index].stops=suggestion.adjustedStops
        }
        trial.trains.append(proposed)
        let affected=Set(plan.adjustments.map(\.trainID)+[proposed.id])
        let bindings=TrainRailwayBinding.bind(document:trial)
        guard trial.trains.filter({affected.contains($0.id)}).allSatisfy({clear(trial,$0,bindings:bindings)}) else{return nil}
        return trial
    }

    private static func clear(_ doc:DiagramDocument,_ train:Train,bindings:DocumentBindingResult)->Bool {
        let period=TrainTimeCalculations.periodSeconds(doc.options.periodHours) ?? 0
            let r=DiagramAnalysis.runningLineConflicts(in:doc,bindings:bindings,focusing:train.id)
            guard r.validPeriod,r.count==0,r.bufferViolations==0,r.uncertain==0 else{return false}
            let runs=bindings.trains[train.id]?.runs ?? []
            guard !runs.isEmpty else{return false}
            for rail in doc.railways where runs.contains(where:{$0.railwayID==rail.id}) {
                let rule=rail.headwayRules ?? .legacyDiagnostic
                guard let axis=GreedyEventAxis.build(document:doc,railway:rail,excluding:nil,defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings),
                      DiagramAnalysis.configuredHeadwayConflicts(axis:axis,railway:rail,focusing:train.id).isEmpty,
                      StationOperationPolicy.violations(axis:axis,railway:rail,table:train.stops,excluding:train.id).isEmpty else{return false}
                for run in runs where run.railwayID==rail.id {
                    for (first,last) in zip(run.stops,run.stops.dropFirst()) {
                        guard let a=train.stops[first.timetableIndex].departureTime.seconds,
                              let rawB=train.stops[last.timetableIndex].arrivalTime.seconds else{return false}
                        let b=rawB<a ? rawB+period:rawB
                        let from=rail.stations[first.stationIndex].name,to=rail.stations[last.stationIndex].name
                        for window in rail.forbids where window.from==from && window.to==to {
                            let begin=Int64(window.start)*60,rawEnd=Int64(window.end)*60
                            guard begin != rawEnd else{continue}
                            let end=rawEnd<begin ? rawEnd+period:rawEnd
                            if [-period,Int64(0),period].contains(where:{max(a,begin+$0)<min(b,end+$0)}) {return false}
                        }
                    }
                }
            }
            return true
        }
}
