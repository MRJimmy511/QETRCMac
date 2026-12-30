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
        return violations(axis:axis,railway:railway,table:table)
    }

    static func violations(axis:GreedyEventAxis,railway:Railway,table:[TimetableStop])->[String] {
        guard hasRestrictions(railway),table.count>=3 else{return []}
        let path=table.compactMap{ TrainRailwayBinding.stationIndex(named:$0.station,on:railway) }
        guard path.count==table.count,let first=path.first,let last=path.last,first != last else{return ["运行径路不完整，无法核查车站作业限制。"]}
        let direction=first<last ? 0:1
        func single(_ a:Int,_ b:Int)->Bool {
            let low=min(a,b),high=max(a,b),opposite=direction==0 ? 2:1
            return (railway.stations[low].direction ?? 3)==3 && (railway.stations[high].direction ?? 3)==3 &&
                !railway.stations.indices.contains(where:{$0>low && $0<high && (railway.stations[$0].direction ?? 3) & opposite != 0}) &&
                railway.stations[high].prevSingle==true
        }
        var result:[String]=[]
        for i in 1..<table.count-1 {
            let station=railway.stations[path[i]]
            guard !station.allowsMeeting || !station.allowsOvertaking else{continue}
            guard let a=table[i].arrivalTime.seconds,let d=table[i].departureTime.seconds else{return ["\(station.name)：到发时刻缺失，无法核查。"]}
            let oppositeSingle=single(path[i-1],path[i]) || single(path[i],path[i+1])
            let events=Dictionary(grouping:axis.events[path[i]] ?? [],by:\.line)
            var meet=false,overtake=false
            for group in events.values {
                guard let otherDirection=group.first?.direction else{continue}
                let pre=otherDirection==0 ? 1:2,post=otherDirection==0 ? 2:1
                guard let oa=group.first(where:{$0.position & pre != 0})?.time,
                      let od=group.first(where:{$0.position & post != 0})?.time else{continue}
                if otherDirection==direction && !station.allowsOvertaking {
                    // Same-direction order reverses across the station.
                    if a != oa && d != od && axis.before(a,oa) != axis.before(d,od) {overtake=true}
                } else if otherDirection != direction && !station.allowsMeeting && oppositeSingle {
                    // A meet on single-track approaches occurs during a
                    // station occupation overlap, including a pass of a waiting train.
                    let end=a+axis.gap(a,d),otherEnd=oa+axis.gap(oa,od)
                    if [-axis.period,Int64(0),axis.period].contains(where:{max(a,oa+$0)<=min(end,otherEnd+$0)}) {meet=true}
                }
            }
            if overtake {result.append("\(station.name)：禁止超越")}
            if meet {result.append("\(station.name)：禁止会让")}
        }
        return result
    }
}
