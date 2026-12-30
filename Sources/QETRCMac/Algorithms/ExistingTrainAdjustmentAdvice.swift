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
    }

    struct Removal:Equatable {
        let trainID:UUID
        let train:String
        let origin:String
        let destination:String
        let originalStops:[TimetableStop]
        let railwayID:UUID
        let routingNames:[String]
    }
    struct Plan:Equatable {
        let adjustments:[Suggestion]
        let removal:Removal?
        init(adjustments:[Suggestion],removal:Removal?=nil) {self.adjustments=adjustments;self.removal=removal}
        var totalWait:Int64 { adjustments.reduce(0){$0+abs($1.waitSeconds)} }
        var affectedCount:Int { adjustments.count + (removal == nil ? 0:1) }
        var changedEventCount:Int {
            adjustments.reduce(0){count,item in count+zip(item.originalStops,item.adjustedStops).reduce(0){
                $0+($1.0.arrivalTime.seconds != $1.1.arrivalTime.seconds ? 1:0)+($1.0.departureTime.seconds != $1.1.departureTime.seconds ? 1:0)
            }}
        }
        var trainNumbers:String { adjustments.map(\.train).joined(separator:"、") }
        static func preferred(_ a:Plan,_ b:Plan)->Bool {
            (a.affectedCount,a.removal == nil ? 0:1,a.totalWait,a.changedEventCount) <
            (b.affectedCount,b.removal == nil ? 0:1,b.totalWait,b.changedEventCount)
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
        var removal:Removal?=nil
        var plan:Plan { .init(adjustments:adjustments,removal:removal) }
    }

    static func suggest(document:DiagramDocument,railway:Railway,proposed:Train,
                        maxWait:Int64=600,maxTrials:Int=18)->Suggestion? {
        suggestCombined(document:document,railway:railway,proposed:proposed,maxAffected:1,
                        maxWait:maxWait,maxTrials:maxTrials,beamWidth:6)?.adjustments.first
    }

    /// Bounded multi-train search. Intermediate states may still have
    /// conflicts; only a fully audited plan is returned. New train timings
    /// stay fixed, and each affected existing train is changed at most once.
    static func suggestCombined(document:DiagramDocument,railway:Railway,proposed:Train,
                                maxAffected:Int?=nil,maxWait:Int64=600,maxTrials:Int=96,beamWidth:Int=5,allowRemoval:Bool=false)->Plan? {
        guard (maxAffected ?? 1)>0,maxWait>0,maxTrials>0,beamWidth>0,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var occupied=document;occupied.trains.append(proposed)
        let depthLimit=min(maxAffected ?? document.trains.count,maxTrials)
        guard depthLimit>0 else{return nil}
        var beam=[SearchState(document:occupied,adjustments:[])]
        var tried=0
        var seen=Set<String>()
        func measure(_ state:SearchState)->(Int,[UUID:Blocker]) {
            let affected=Set(state.adjustments.map(\.trainID)+[proposed.id])
            var blockers:[UUID:Blocker]=[:]
            var score=0
            for focus in state.document.trains where affected.contains(focus.id) {
                let report=DiagramAnalysis.runningLineConflicts(in:state.document,focusing:focus.id)
                score += report.count + report.bufferViolations + report.uncertain + (report.validPeriod ? 0:1000)
                for row in report.bufferDetails {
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
                for rail in state.document.railways {
                    guard let gaps=DiagramAnalysis.configuredHeadwayConflicts(in:state.document,railway:rail,focusing:focus.id) else{continue}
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
                        let policy=StationOperationPolicy.blockers(document:state.document,railway:rail,table:focus.stops,excluding:focus.id)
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
        func adjusted(_ train:Train,position:Int,delta:Int64,wholeAdvance:Bool=false)->Suggestion? {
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
            // Spend a bounded amount per layer rather than imposing a limit
            // on the number of affected trains. Sparse searches can continue
            // to later depths until the shared trial budget is exhausted.
            let layers=max(1,min(8,depthLimit))
            let layerLimit=depth==depthLimit-1 ? maxTrials:min(maxTrials,tried+max(1,maxTrials/layers))
            var next:[(score:Int,state:SearchState)]=[]
            var feasible:[Plan]=[]
            for (stateIndex,state) in beam.enumerated() {
                let stateLimit=min(layerLimit,tried+max(1,(layerLimit-tried)/max(1,beam.count-stateIndex)))
                let (_,blockers)=measure(state)
                let ranked=blockers.keys.sorted{(min(blockers[$0]!.minimumDelay,blockers[$0]!.minimumAdvance),$0.uuidString)<(min(blockers[$1]!.minimumDelay,blockers[$1]!.minimumAdvance),$1.uuidString)}
                var candidates:[Suggestion]=[]
                var exactWhole:[Suggestion]=[]
                for id in ranked.prefix(5) {
                    guard let source=state.document.trains.first(where:{$0.id==id}),let b=blockers[id],
                          let boundary=source.stops.firstIndex(where:{b.stations.contains($0.station)}), boundary<source.stops.count else{continue}
                    // A whole-train move can be farther from the original time
                    // than the local dwell/shift heuristic. Search all allowed
                    // seconds using the exact event-axis mask before ranking
                    // the sampled timing actions. Audit the complete plan below.
                    if depth==0, let rule=railway.headwayRules,
                       source.stops.allSatisfy({TrainRailwayBinding.stationIndex(named:$0.station,on:railway) != nil}) {
                        var without=state.document
                        without.trains.removeAll(where:{$0.id==source.id})
                        if let slots=RulerDepartureAdvice.verifiedSuggestion(document:without,railway:railway,proposed:source,
                            rule:rule,windowSeconds:Int(min(maxWait,Int64(Int.max)))) {
                            for delta in [slots.before,slots.after].compactMap({$0}) {
                                if let candidate=adjusted(source,position:0,delta:delta) {exactWhole.append(candidate)}
                            }
                        }
                    }
                    let positions=Array(source.stops.indices.filter{$0>0 && $0<=boundary && $0<source.stops.count-1 && source.stops[$0].hasStop}.reversed().prefix(2))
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
                // Both cancellation and timing adjustments compete at the
                // same depth. No existing train is removed automatically.
                candidates.sort{(abs($0.waitSeconds),abs($0.prefixShiftSeconds),$0.train,$0.station)<(abs($1.waitSeconds),abs($1.prefixShiftSeconds),$1.train,$1.station)}
                var actions:[(Suggestion?,Removal?)]=[]
                let removals:[Removal]
                if allowRemoval && state.removal==nil {
                    removals=ranked.prefix(5).compactMap{id in
                        removalCandidate(trainID:id,railway:railway,document:state.document)
                    }.sorted{($0.originalStops.count,$0.train)<($1.originalStops.count,$1.train)}
                } else {removals=[]}
                // Interleave action classes, not just timing candidates, so
                // tight budgets still explore both paths where possible.
                exactWhole.sort{(abs($0.waitSeconds),$0.train)<(abs($1.waitSeconds),$1.train)}
                // Reserve actual verified full-shift candidates a place in the
                // bounded action list; small sampled deltas must not crowd out
                // a feasible origin move (e.g. shifting a following local train).
                let exact=Array(exactWhole.prefix(max(1,beamWidth)))
                let timings=exact+Array(candidates.filter{!exact.contains($0)}.prefix(max(0,beamWidth*3-exact.count)))
                let cancellations=Array(removals.prefix(3))
                for i in 0..<max(timings.count,cancellations.count) {
                    if i<timings.count {actions.append((timings[i],nil))}
                    if i<cancellations.count {actions.append((nil,cancellations[i]))}
                }
                for (item,removal) in actions {
                    if tried>=stateLimit {break}
                    var all=state.adjustments
                    if let item {all.append(item)}
                    let removed=removal ?? state.removal
                    let plan=Plan(adjustments:all,removal:removed)
                    guard plan.affectedCount<=depthLimit else{continue}
                    let signature=all.sorted{$0.trainID.uuidString<$1.trainID.uuidString}.map{"\($0.trainID):\($0.station):\($0.waitSeconds):\($0.prefixShiftSeconds)"}.joined(separator:"|")+"/removed:"+(removed?.trainID.uuidString ?? "")
                    guard seen.insert(signature).inserted else{continue}
                    var trial=state.document
                    if let item {
                        guard let i=trial.trains.firstIndex(where:{$0.id==item.trainID}) else{continue}
                        trial.trains[i].stops=item.adjustedStops
                    }
                    if let removal {
                        guard remove(removal,from:&trial) else{continue}
                    }
                    tried+=1
                    let candidate=SearchState(document:trial,adjustments:all,removal:removed)
                    let affected=Set(all.map(\.trainID)+[proposed.id])
                    let (score,remaining)=measure(candidate)
                    if score==0 && trial.trains.filter({affected.contains($0.id)}).allSatisfy({clear(trial,$0)}) {
                        feasible.append(plan)
                    } else if !remaining.isEmpty && plan.affectedCount<depthLimit {
                        next.append((score,candidate))
                    }
                }
                if tried>=layerLimit {break}
            }
            if let best=feasible.min(by:Plan.preferred) {return best}
            if tried>=maxTrials || next.isEmpty {break}
            let rankedNext=next.sorted { a,b in a.score==b.score ? Plan.preferred(a.state.plan,b.state.plan) : a.score<b.score }
            if allowRemoval,beamWidth>1 {
                let pure=rankedNext.filter{$0.state.removal==nil}.prefix((beamWidth+1)/2)
                let removed=rankedNext.filter{$0.state.removal != nil}.prefix(beamWidth/2)
                beam=Array(pure+removed).map(\.state)
                if beam.count<beamWidth {
                    let chosen=Set(beam.map{state in state.adjustments.map(\.trainID).map(\.uuidString).joined(separator:"|")+(state.removal?.trainID.uuidString ?? "")})
                    beam += rankedNext.filter{state in
                        let key=state.state.adjustments.map(\.trainID).map(\.uuidString).joined(separator:"|")+(state.state.removal?.trainID.uuidString ?? "")
                        return !chosen.contains(key)
                    }.prefix(beamWidth-beam.count).map(\.state)
                }
            } else {beam=rankedNext.prefix(beamWidth).map(\.state)}
        }
        return nil
    }

    private static func removalCandidate(trainID:UUID,railway:Railway,document:DiagramDocument)->Removal? {
        guard let train=document.trains.first(where:{$0.id==trainID}),
              document.trains.filter({$0.number==train.number}).count==1,
              let binding=TrainRailwayBinding.bind(document:document).trains[trainID],binding.mode != .ambiguous,
              binding.runs.count==1,let run=binding.runs.first,run.railwayID==railway.id,
              run.stops.count==train.stops.count else{return nil}
        let routes=document.routings.filter{$0.entries.contains(where:{$0.trainNumber==train.number && !$0.virtual})}.map(\.name)
        return .init(trainID:train.id,train:train.number,origin:train.origin,destination:train.destination,
                     originalStops:train.stops,railwayID:railway.id,routingNames:routes)
    }

    private static func remove(_ proposal:Removal,from document:inout DiagramDocument)->Bool {
        guard let railway=document.railways.first(where:{$0.id==proposal.railwayID}),
              let current=removalCandidate(trainID:proposal.trainID,railway:railway,document:document),
              current==proposal,
              let index=document.trains.firstIndex(where:{$0.id==proposal.trainID}) else{return false}
        document.removePathAssignments(for:[proposal.trainID])
        document.trains.remove(at:index)
        // Mirror the explicit train-deletion semantics: retain routing
        // declarations as virtual entries so an undo restores everything.
        for r in document.routings.indices {
            for e in document.routings[r].entries.indices where document.routings[r].entries[e].trainNumber==proposal.train {
                document.routings[r].entries[e].virtual=true
            }
        }
        return true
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
        if let removal=plan.removal { guard remove(removal,from:&trial) else{return nil} }
        for suggestion in plan.adjustments {
            guard let index=trial.trains.firstIndex(where:{$0.id==suggestion.trainID && $0.number==suggestion.train}),
                  trial.trains[index].stops==suggestion.originalStops,
                  suggestion.originalStops.count==suggestion.adjustedStops.count else{return nil}
            trial.trains[index].stops=suggestion.adjustedStops
        }
        trial.trains.append(proposed)
        let affected=Set(plan.adjustments.map(\.trainID)+[proposed.id])
        guard trial.trains.filter({affected.contains($0.id)}).allSatisfy({clear(trial,$0)}) else{return nil}
        return trial
    }

    private static func clear(_ doc:DiagramDocument,_ train:Train)->Bool {
        let period=TrainTimeCalculations.periodSeconds(doc.options.periodHours) ?? 0
            let r=DiagramAnalysis.runningLineConflicts(in:doc,focusing:train.id)
            guard r.validPeriod,r.count==0,r.bufferViolations==0,r.uncertain==0 else{return false}
            let bindings=TrainRailwayBinding.bind(document:doc)
            let runs=bindings.trains[train.id]?.runs ?? []
            guard !runs.isEmpty else{return false}
            for rail in doc.railways where runs.contains(where:{$0.railwayID==rail.id}) {
                guard let gs=DiagramAnalysis.configuredHeadwayConflicts(in:doc,railway:rail,focusing:train.id),gs.isEmpty,
                      StationOperationPolicy.violations(document:doc,railway:rail,table:train.stops,excluding:train.id).isEmpty else{return false}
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
