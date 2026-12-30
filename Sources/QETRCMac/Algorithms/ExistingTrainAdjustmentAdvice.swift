import Foundation

/// Suggestions only: try extending an existing booked intermediate stop and
/// shift all its subsequent records by exactly the same amount. Neither the
/// caller's document nor an existing train is mutated. A suggestion needs a
/// full independent recheck of both affected trains.
enum ExistingTrainAdjustmentAdvice {
    struct Suggestion:Equatable {
        let train:String
        let trainID:UUID
        let originalStops:[TimetableStop]
        let adjustedStops:[TimetableStop]
        let station:String
        let waitSeconds:Int64
        let oldDeparture:Int64
        let newDeparture:Int64
    }

    struct Plan:Equatable {
        let adjustments:[Suggestion]
        var totalWait:Int64 { adjustments.reduce(0){$0+$1.waitSeconds} }
        var trainNumbers:String { adjustments.map(\.train).joined(separator:"、") }
    }

    private struct Blocker {
        var stations=Set<String>()
        var minimumDelay:Int64=1
    }
    private struct SearchState {
        var document:DiagramDocument
        var adjustments:[Suggestion]
    }

    static func suggest(document:DiagramDocument,railway:Railway,proposed:Train,
                        maxWait:Int64=600,maxTrials:Int=18)->Suggestion? {
        guard maxWait>0,maxTrials>0,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var base=document
        base.trains.append(proposed)
        let report=DiagramAnalysis.runningLineConflicts(in:base,focusing:proposed.id)
        let gaps=DiagramAnalysis.configuredHeadwayConflicts(in:base,railway:railway,focusing:proposed.id) ?? []
        var blockers:[UUID:(stations:Set<String>,minimumDelay:Int64)]=[:]
        for row in report.bufferDetails {
            let newIsFirst=row.firstID==proposed.id
            let oldID=newIsFirst ? row.secondID:row.firstID
            let offset=max(newIsFirst ? row.firstLeft-row.secondLeft:row.secondLeft-row.firstLeft,newIsFirst ? row.firstRight-row.secondRight:row.secondRight-row.firstRight)
            let delay=max(1,Int64(ceil(offset+Double(row.trackingSeconds)-1e-7)))
            var old=blockers[oldID] ?? ([],1)
            old.stations.formUnion([row.from,row.to]);old.minimumDelay=max(old.minimumDelay,delay)
            blockers[oldID]=old
        }
        for item in gaps {
            let other=item.firstTrain==proposed.number ? item.secondTrain:item.firstTrain
            guard let existing=base.trains.first(where:{$0.number==other && $0.id != proposed.id}) else{continue}
            var old=blockers[existing.id] ?? ([],1)
            old.stations.insert(item.location)
            old.minimumDelay=max(old.minimumDelay,max(1,item.requiredGapSeconds-item.gapSeconds))
            blockers[existing.id]=old
        }
        guard !blockers.isEmpty else{return nil}
        let hours=document.options.periodHours
        var attempts=0
        let ranked=blockers.keys.sorted { (blockers[$0]!.minimumDelay,$0.uuidString)<(blockers[$1]!.minimumDelay,$1.uuidString) }
        for id in ranked.prefix(3) {
            guard let index=base.trains.firstIndex(where:{$0.id==id}),let blocker=blockers[id] else{continue}
            let source=base.trains[index]
            guard let boundary=source.stops.firstIndex(where:{blocker.stations.contains($0.station)}),boundary<source.stops.count-1 else{continue}
            // Extend only an already planned dwell at or before the first
            // conflict; never insert a new stop in the existing train.
            let positions=source.stops.indices.filter{$0>0 && $0<=boundary && $0<source.stops.count-1 && source.stops[$0].hasStop}.reversed()
            let minimum=blocker.minimumDelay
            guard minimum<=maxWait else{continue}
            let shifts=Set([minimum,minimum+15,minimum+30,minimum+60,minimum+120,minimum+180,maxWait]).filter{$0>0 && $0<=maxWait}.sorted()
            for station in positions.prefix(2) {
                guard let oldDeparture=source.stops[station].departureTime.seconds else{continue}
                for delay in shifts {
                    if attempts>=maxTrials{return nil};attempts+=1
                    var adjusted=source
                    var valid=true
                    for i in station..<adjusted.stops.count {
                        if i != station {
                            guard let clock=adjusted.stops[i].arrivalTime.clock?.shifted(bySeconds:delay,periodHours:hours) else{valid=false;break}
                            adjusted.stops[i].arrivalTime=adjusted.stops[i].arrivalTime.replacingClock(clock)
                        }
                        guard let clock=adjusted.stops[i].departureTime.clock?.shifted(bySeconds:delay,periodHours:hours) else{valid=false;break}
                        adjusted.stops[i].departureTime=adjusted.stops[i].departureTime.replacingClock(clock)
                    }
                    guard valid,TrainTimeCalculations.expand(adjusted.stops,periodHours:hours) != nil,
                          let newDeparture=adjusted.stops[station].departureTime.seconds else{continue}
                    var trial=base
                    trial.trains[index]=adjusted
                    if clear(trial,proposed) && clear(trial,adjusted) {
                        return .init(train:source.number,trainID:source.id,originalStops:source.stops,adjustedStops:adjusted.stops,station:source.stops[station].station,waitSeconds:delay,oldDeparture:oldDeparture,newDeparture:newDeparture)
                    }
                }
            }
        }
        return nil
    }

    /// Bounded multi-train search. Intermediate states may still have
    /// conflicts; only a fully audited plan is returned. New train timings
    /// stay fixed, and each affected existing train is changed at most once.
    static func suggestCombined(document:DiagramDocument,railway:Railway,proposed:Train,
                                maxAffected:Int=3,maxWait:Int64=600,maxTrials:Int=60,beamWidth:Int=5)->Plan? {
        guard maxAffected>=2,maxAffected<=5,maxWait>0,maxTrials>0,beamWidth>0,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var occupied=document;occupied.trains.append(proposed)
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
                    let delay=max(1,Int64(ceil(offset+Double(row.trackingSeconds)-1e-7)))
                    var b=blockers[other] ?? Blocker()
                    b.stations.formUnion([row.from,row.to]);b.minimumDelay=max(b.minimumDelay,delay);blockers[other]=b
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
                        b.stations.insert(item.location);b.minimumDelay=max(b.minimumDelay,max(1,item.requiredGapSeconds-item.gapSeconds))
                        blockers[other.id]=b
                    }
                }
            }
            return (score,blockers)
        }
        func adjusted(_ train:Train,position:Int,delay:Int64)->Suggestion? {
            let hours=document.options.periodHours
            guard train.stops.indices.contains(position),position>0,position<train.stops.count-1,
                  train.stops[position].hasStop,let oldDeparture=train.stops[position].departureTime.seconds else{return nil}
            var table=train.stops
            for i in position..<table.count {
                if i != position {
                    guard let clock=table[i].arrivalTime.clock?.shifted(bySeconds:delay,periodHours:hours) else{return nil}
                    table[i].arrivalTime=table[i].arrivalTime.replacingClock(clock)
                }
                guard let clock=table[i].departureTime.clock?.shifted(bySeconds:delay,periodHours:hours) else{return nil}
                table[i].departureTime=table[i].departureTime.replacingClock(clock)
            }
            guard TrainTimeCalculations.expand(table,periodHours:hours) != nil,
                  let newDeparture=table[position].departureTime.seconds else{return nil}
            return .init(train:train.number,trainID:train.id,originalStops:train.stops,adjustedStops:table,
                         station:train.stops[position].station,waitSeconds:delay,oldDeparture:oldDeparture,newDeparture:newDeparture)
        }
        for depth in 0..<maxAffected {
            let layerLimit=depth==maxAffected-1 ? maxTrials:min(maxTrials,tried+max(1,maxTrials/maxAffected))
            var next:[(score:Int,state:SearchState)]=[]
            var feasible:[Plan]=[]
            for (stateIndex,state) in beam.enumerated() {
                let stateLimit=min(layerLimit,tried+max(1,(layerLimit-tried)/max(1,beam.count-stateIndex)))
                let (_,blockers)=measure(state)
                let ranked=blockers.keys.sorted{(blockers[$0]!.minimumDelay,$0.uuidString)<(blockers[$1]!.minimumDelay,$1.uuidString)}
                var candidates:[Suggestion]=[]
                for id in ranked.prefix(5) {
                    guard let source=state.document.trains.first(where:{$0.id==id}),let b=blockers[id],
                          let boundary=source.stops.firstIndex(where:{b.stations.contains($0.station)}), boundary>0 else{continue}
                    let minimum=b.minimumDelay
                    guard minimum<=maxWait else{continue}
                    let positions=source.stops.indices.filter{$0>0 && $0<=boundary && $0<source.stops.count-1 && source.stops[$0].hasStop}.reversed()
                    let shifts=Set([minimum,minimum+15,minimum+30,minimum+60,minimum+120,maxWait]).filter{$0>0 && $0<=maxWait}.sorted()
                    for station in positions.prefix(2) {
                        for delay in shifts.prefix(4) {
                            if let item=adjusted(source,position:station,delay:delay) {candidates.append(item)}
                        }
                    }
                }
                // Interleave by small delay so one blocker does not exhaust
                // the trial budget before other trains have been considered.
                candidates.sort{($0.waitSeconds,$0.train,$0.station)<($1.waitSeconds,$1.train,$1.station)}
                for item in candidates.prefix(beamWidth*3) {
                    if tried>=stateLimit {break}
                    let all=state.adjustments+[item]
                    let signature=all.sorted{$0.trainID.uuidString<$1.trainID.uuidString}.map{"\($0.trainID):\($0.station):\($0.waitSeconds)"}.joined(separator:"|")
                    guard seen.insert(signature).inserted,
                          let index=state.document.trains.firstIndex(where:{$0.id==item.trainID}) else{continue}
                    tried+=1
                    var trial=state.document;trial.trains[index].stops=item.adjustedStops
                    let candidate=SearchState(document:trial,adjustments:all)
                    let affected=Set(all.map(\.trainID)+[proposed.id])
                    let (score,remaining)=measure(candidate)
                    if score==0 && trial.trains.filter({affected.contains($0.id)}).allSatisfy({clear(trial,$0)}) {
                        feasible.append(.init(adjustments:all))
                    } else if !remaining.isEmpty && all.count<maxAffected {
                        next.append((score,candidate))
                    }
                }
                if tried>=layerLimit {break}
            }
            if let best=feasible.min(by:{($0.adjustments.count,$0.totalWait)<($1.adjustments.count,$1.totalWait)}) {return best}
            if tried>=maxTrials || next.isEmpty {break}
            beam=next.sorted {($0.score,$0.state.adjustments.reduce(0){$0+$1.waitSeconds})<($1.score,$1.state.adjustments.reduce(0){$0+$1.waitSeconds})}.prefix(beamWidth).map(\.state)
        }
        return nil
    }

    /// Adopt the whole proposal atomically, after rechecking both trains on
    /// the actual current document. Never apply a stale or partial adjustment.
    static func applying(_ suggestion:Suggestion,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        applying(Plan(adjustments:[suggestion]),proposed:proposed,to:document)
    }

    static func applying(_ plan:Plan,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        guard !plan.adjustments.isEmpty,Set(plan.adjustments.map(\.trainID)).count==plan.adjustments.count,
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
