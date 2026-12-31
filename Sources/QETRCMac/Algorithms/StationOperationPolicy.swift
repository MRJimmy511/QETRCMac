import Foundation

/// Optional per-station operating permissions. Older pyetgr files lack the
/// extension keys and therefore preserve the historical permissive behavior.
extension Station {
    var allowsMeeting: Bool {
        get { preservedPayload["qetrcmac_allow_meeting"] as? Bool ?? true }
        set { preservedPayload["qetrcmac_allow_meeting"] = newValue }
    }
    var allowsOvertaking: Bool {
        get { preservedPayload["qetrcmac_allow_overtaking"] as? Bool ?? true }
        set { preservedPayload["qetrcmac_allow_overtaking"] = newValue }
    }
}

enum StationOperationPolicy {
    static func hasRestrictions(_ railway:Railway)->Bool {
        railway.stations.contains{ !$0.allowsMeeting || !$0.allowsOvertaking }
    }
    static func violations(document:DiagramDocument,railway:Railway,table:[TimetableStop],excluding:UUID?=nil)->[String] {
        guard hasRestrictions(railway) else{return []}
        guard let axis=GreedyEventAxis.build(document:document,railway:railway,excluding:excluding,defaultGap:0,constraints:[:]) else{return ["存在禁止会让或超越的车站，但事件数据不完整，无法核查。"]}
        if let excluding, let train=document.trains.first(where:{$0.id==excluding && $0.stops==table}) {
            let bindings=TrainRailwayBinding.bind(document:document)
            return boundEvaluation(axis:axis,railway:railway,train:train,binding:bindings.trains[train.id],
                                   knownStationBases:stationBases(document),periodHours:document.options.periodHours).messages
        }
        return violations(axis:axis,railway:railway,table:table)
    }

    static func violations(axis:GreedyEventAxis,railway:Railway,table:[TimetableStop],excluding:UUID?=nil)->[String] {
        evaluate(axis:axis,railway:railway,table:table,excluding:excluding).messages
    }

    /// Identify the actual opposing train in a forbidden station operation so
    /// the adjustment search can resolve policy-only conflicts as well.
    static func blockers(document:DiagramDocument,railway:Railway,table:[TimetableStop],excluding:UUID?=nil)->[UUID:Set<String>] {
        guard hasRestrictions(railway),
              let axis=GreedyEventAxis.build(document:document,railway:railway,excluding:excluding,defaultGap:0,constraints:[:]) else{return [:]}
        return evaluate(axis:axis,railway:railway,table:table).blockers
    }

    static func blockers(axis:GreedyEventAxis,railway:Railway,table:[TimetableStop],excluding:UUID?=nil)->[UUID:Set<String>] {
        evaluate(axis:axis,railway:railway,table:table,excluding:excluding).blockers
    }

    static func stationBases(_ document:DiagramDocument)->Set<String> {
        Set(document.railways.flatMap{$0.stations.map{$0.name.components(separatedBy:"::")[0]}})
    }

    /// Existing services often include timetable rows before or after the
    /// displayed railway. Check only verified runs on this railway, never
    /// silently discard a same-line row or an unverified intervening stop.
    static func boundEvaluation(axis:GreedyEventAxis,railway:Railway,train:Train,binding:TrainBindingResult?,
                                knownStationBases:Set<String>,periodHours:Int)->(messages:[String],blockers:[UUID:Set<String>]) {
        guard hasRestrictions(railway) else{return ([],[:])}
        let failed=(["运行径路绑定不完整，无法核查车站作业限制。"],[UUID:Set<String>]())
        guard let binding,binding.mode != .ambiguous,
              !binding.diagnostics.contains(where:{[.ambiguousTrain,.ambiguousStation,.ambiguousRailway,.invalidPath,.invalidSegment].contains($0.code)}),
              !binding.isolatedStations.contains(where:{$0.railwayID==railway.id}) else{return failed}
        let runs=binding.runs.filter{$0.railwayID==railway.id}
        guard !runs.isEmpty else{return failed}
        let covered=Set(runs.flatMap{$0.stops.map(\.timetableIndex)})
        let localBases=Set(railway.stations.map{$0.name.components(separatedBy:"::")[0]})
        guard !train.stops.indices.contains(where:{!covered.contains($0) && localBases.contains(train.stops[$0].station.components(separatedBy:"::")[0])}) else{return failed}
        var messages:[String]=[]
        var blockers:[UUID:Set<String>]=[:]
        for run in runs {
            guard run.stops.count>=2,(0...1).contains(run.direction),
                  run.stops.allSatisfy({train.stops.indices.contains($0.timetableIndex) && railway.stations.indices.contains($0.stationIndex)}) else{return failed}
            let legs=Set(RailwayLeg.chain(railway.stations,down:run.direction==0))
            for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                guard a.timetableIndex<b.timetableIndex, (run.direction==0 ? a.stationIndex<b.stationIndex:a.stationIndex>b.stationIndex) else{return failed}
                if b.timetableIndex != a.timetableIndex+1 {
                    guard legs.contains(.init(from:a.stationIndex,to:b.stationIndex)),
                          SmartRulerDraft.measuredAdjacent(train,a,b,binding:binding,knownStationBases:knownStationBases,period:periodHours) else{return failed}
                }
                // A restricted traversable station omitted from the raw
                // timetable has no measured event. Keep that case conservative.
                let low=min(a.stationIndex,b.stationIndex),high=max(a.stationIndex,b.stationIndex),mask=run.direction==0 ? 1:2
                guard !(low+1..<high).contains(where:{let st=railway.stations[$0];return (st.direction ?? 3)&mask != 0 && (!st.allowsMeeting || !st.allowsOvertaking)}) else{return failed}
            }
            let table=run.stops.map{item -> TimetableStop in
                var row=train.stops[item.timetableIndex];row.station=railway.stations[item.stationIndex].name;return row
            }
            let result=evaluate(axis:axis,railway:railway,table:table,excluding:train.id)
            messages += result.messages
            for (id,stations) in result.blockers {blockers[id,default:[]].formUnion(stations)}
        }
        return (messages,blockers)
    }

    private static func evaluate(axis:GreedyEventAxis,railway:Railway,table:[TimetableStop],excluding:UUID?=nil)->(messages:[String],blockers:[UUID:Set<String>]) {
        guard hasRestrictions(railway),table.count>=3 else{return ([],[:])}
        let path=table.compactMap{ TrainRailwayBinding.stationIndex(named:$0.station,on:railway) }
        guard path.count==table.count,let first=path.first,let last=path.last,first != last else{return (["运行径路不完整，无法核查车站作业限制。"],[:])}
        let direction=first<last ? 0:1
        func single(_ a:Int,_ b:Int)->Bool {
            let low=min(a,b),high=max(a,b),opposite=direction==0 ? 2:1
            return (railway.stations[low].direction ?? 3)==3 && (railway.stations[high].direction ?? 3)==3 &&
                !railway.stations.indices.contains(where:{$0>low && $0<high && (railway.stations[$0].direction ?? 3) & opposite != 0}) &&
                railway.stations[high].prevSingle==true
        }
        var result:[String]=[]
        var blockers:[UUID:Set<String>]=[:]
        for i in 1..<table.count-1 {
            let station=railway.stations[path[i]]
            guard !station.allowsMeeting || !station.allowsOvertaking else{continue}
            guard let a=table[i].arrivalTime.seconds,let d=table[i].departureTime.seconds else{return (["\(station.name)：到发时刻缺失，无法核查。"],blockers)}
            let oppositeSingle=single(path[i-1],path[i]) || single(path[i],path[i+1])
            let events=Dictionary(grouping:axis.events[path[i]] ?? [],by:\.line)
            var meet=false,overtake=false
            for (line,group) in events {
                if let excluding,axis.lineTrains[line]?.id==excluding {continue}
                guard let otherDirection=group.first?.direction else{continue}
                let pre=otherDirection==0 ? 1:2,post=otherDirection==0 ? 2:1
                guard let oa=group.first(where:{$0.position & pre != 0})?.time,
                      let od=group.first(where:{$0.position & post != 0})?.time else{continue}
                if otherDirection==direction && !station.allowsOvertaking {
                    // Compare arrival and departure of the SAME periodic
                    // occurrence. Independently choosing the shortest circular
                    // ordering at both events falsely flags trains ~12h apart.
                    let end=a+axis.gap(a,d),otherEnd=oa+axis.gap(oa,od)
                    let reverses=[-axis.period,Int64(0),axis.period].contains { shift in
                        let start=oa+shift,finish=otherEnd+shift
                        return (a<start && end>finish) || (a>start && end<finish)
                    }
                    if reverses {
                        overtake=true
                        if let id=axis.lineTrains[line]?.id {blockers[id,default:[]].insert(station.name)}
                    }
                } else if otherDirection != direction && !station.allowsMeeting && oppositeSingle {
                    // A meet on single-track approaches occurs during a
                    // station occupation overlap, including a pass of a waiting train.
                    let end=a+axis.gap(a,d),otherEnd=oa+axis.gap(oa,od)
                    if [-axis.period,Int64(0),axis.period].contains(where:{max(a,oa+$0)<=min(end,otherEnd+$0)}) {
                        meet=true
                        if let id=axis.lineTrains[line]?.id {blockers[id,default:[]].insert(station.name)}
                    }
                }
            }
            if overtake {result.append("\(station.name)：禁止超越")}
            if meet {result.append("\(station.name)：禁止会让")}
        }
        return (result,blockers)
    }
}
