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

    /// Adopt the whole proposal atomically, after rechecking both trains on
    /// the actual current document. Never apply a stale or partial adjustment.
    static func applying(_ suggestion:Suggestion,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        guard !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}),
              let index=document.trains.firstIndex(where:{$0.id==suggestion.trainID && $0.number==suggestion.train}),
              document.trains[index].stops==suggestion.originalStops,
              suggestion.originalStops.count==suggestion.adjustedStops.count else{return nil}
        var trial=document
        trial.trains[index].stops=suggestion.adjustedStops
        trial.trains.append(proposed)
        guard clear(trial,trial.trains[index]),clear(trial,proposed) else{return nil}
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
