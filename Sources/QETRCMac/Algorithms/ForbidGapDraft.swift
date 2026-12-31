import Foundation

/// Manual selection of two already bound train passages. No timetable or
/// maintenance window is inferred automatically, and no train is adjusted.
enum ForbidGapDraft {
    struct Passage:Identifiable,Hashable {
        var id:String
        let trainID:UUID
        let number:String
        let down:Bool
        let enter:Int64
        let exit:Int64
        let measured:Bool
    }
    struct Gap {
        let window:ForbidWindow
        let exactBegin:Int64
        let exactEnd:Int64
    }
    enum Problem:LocalizedError,Equatable {
        case noLeg,unknownPassage,unknownTiming,noGap,occupied,tooShort
        var errorDescription:String? {
            switch self {
            case .noLeg:return "请先选择有效的实际线路区间。"
            case .unknownPassage:return "所选两条运行线未可靠绑定至该区间。"
            case .unknownTiming:return "区间存在不明绑定或不完整时刻，无法确认空档。"
            case .noGap:return "两条运行线没有正的可用空档。"
            case .occupied:return "两条运行线之间仍有列车占用该区间，请重新选择。"
            case .tooShort:return "这段天窗无法以旧格式安全兼容保存。"
            }
        }
    }
    static func shared(railway:Railway,leg:RailwayLeg,category:String)->Bool {
        let reverse=RailwayLeg(from:leg.to,to:leg.from)
        let exists=RailwayLeg.chain(railway.stations,down:!leg.isDown).contains(reverse)
        return exists && (RulerDepartureAdvice.isSingle(railway,from:leg.from,to:leg.to))
    }
    static func passages(document:DiagramDocument,railway:Railway,leg:RailwayLeg,category:String)throws->[Passage] {
        let all=RailwayLeg.chain(railway.stations,down:true)+RailwayLeg.chain(railway.stations,down:false)
        guard all.contains(leg),let period=TrainTimeCalculations.periodSeconds(document.options.periodHours) else{throw Problem.noLeg}
        let both=shared(railway:railway,leg:leg,category:category)
        let bindings=TrainRailwayBinding.bind(document:document)
        let bases=StationOperationPolicy.stationBases(document)
        let low=min(leg.from,leg.to),high=max(leg.from,leg.to)
        func spans(_ a:Int,_ b:Int)->Bool {
            a != b && (both || (a<b)==leg.isDown) && min(a,b)<=low && max(a,b)>=high
        }
        var result=[Passage]()
        for train in document.trains {
            let binding=bindings.trains[train.id]
            let runs=binding?.runs.filter{$0.railwayID==railway.id} ?? []
            var relevant=false
            for run in runs {
                for (a,b) in zip(run.stops,run.stops.dropFirst()) where spans(a.stationIndex,b.stationIndex) {
                    relevant=true
                    guard train.stops.indices.contains(a.timetableIndex),train.stops.indices.contains(b.timetableIndex),
                          let from=train.stops[a.timetableIndex].departureTime.seconds,
                          let to=train.stops[b.timetableIndex].arrivalTime.seconds else{throw Problem.unknownTiming}
                    let duration=((to-from)%period+period)%period
                    guard duration>0 else{throw Problem.unknownTiming}
                    let exact=min(a.stationIndex,b.stationIndex)==low && max(a.stationIndex,b.stationIndex)==high &&
                        (b.timetableIndex==a.timetableIndex+1 || (binding.map{
                            SmartRulerDraft.measuredAdjacent(train,a,b,binding:$0,knownStationBases:bases,period:document.options.periodHours)
                        } ?? false))
                    result.append(.init(id:"\(train.id):\(a.timetableIndex):\(b.timetableIndex)",trainID:train.id,number:train.number,
                                        down:a.stationIndex<b.stationIndex,enter:from,exit:from+duration,measured:exact))
                }
            }
            // If the raw timetable appears to cross this displayed resource
            // but no run could be bound, never silently invent an empty gap.
            if !relevant {
                let local=train.stops.enumerated().compactMap{(i,stop) in TrainRailwayBinding.stationIndex(named:stop.station,on:railway).map{(i,$0)}}
                for (a,b) in zip(local,local.dropFirst()) where spans(a.1,b.1) {
                    // A positively bound, different railway may reuse the
                    // same station names. Do not misidentify it as this leg.
                    let elsewhere=binding?.runs.contains(where:{run in
                        run.railwayID != railway.id && run.stops.contains(where:{$0.timetableIndex==a.0}) && run.stops.contains(where:{$0.timetableIndex==b.0})
                    }) ?? false
                    if !elsewhere {throw Problem.unknownTiming}
                }
            }
        }
        return result.sorted{($0.enter,$0.exit,$0.number,$0.id)<($1.enter,$1.exit,$1.number,$1.id)}
    }
    static func make(document:DiagramDocument,railway:Railway,leg:RailwayLeg,category:String,
                     beforeID:String,afterID:String)throws->Gap {
        let all=try passages(document:document,railway:railway,leg:leg,category:category)
        guard let period=TrainTimeCalculations.periodSeconds(document.options.periodHours),
              let before=all.first(where:{$0.id==beforeID && $0.measured}),
              let after=all.first(where:{$0.id==afterID && $0.measured}),before.id != after.id else{throw Problem.unknownPassage}
        // The two selected train strokes define the actual boundaries with
        // exact departure/arrival seconds at the two physical endpoints.
        guard all.allSatisfy(\.measured) else{throw Problem.unknownTiming}
        func endpoints(_ p:Passage)->(Int64,Int64) {p.down==leg.isDown ? (p.enter,p.exit):(p.exit,p.enter)}
        let (a,b)=endpoints(before), (c,d)=endpoints(after)
        let start=FourClockEnvelope.modulo(a,period)
        let delta=FourClockEnvelope.modulo(c-a,period)
        guard delta>0, d+(a+delta-c)>b else{throw Problem.noGap}
        guard let envelope=FourClockEnvelope(fromStart:start,fromEnd:start+delta,toStart:start+b-a,toEnd:start+delta+d-c,period:period),
              let fallback=envelope.conservativeQt else{throw Problem.tooShort}
        guard !all.contains(where:{$0.id != beforeID && $0.id != afterID &&
            envelope.conflicts(trainStart:$0.enter,trainEnd:$0.exit,reversed:$0.down != leg.isDown)}) else{throw Problem.occupied}
        let window=ForbidWindow(name:category,from:railway.stations[leg.from].name,to:railway.stations[leg.to].name,
                                 start:Int(fallback.begin/60),end:Int(fallback.end/60),fourClock:envelope)
        return .init(window:window,exactBegin:start,exactEnd:FourClockEnvelope.modulo(start+delta,period))
    }
}
