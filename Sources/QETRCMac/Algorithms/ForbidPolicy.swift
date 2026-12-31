import Foundation

/// Fixed interval resources, independent of presentation and train adjustment
/// budgets. The original railway payload is never rewritten during planning.
enum ForbidPolicy {
    struct Selection: Hashable, Sendable {
        var maintenance = true
        var construction = true
        static let all = Self()
        func includes(_ name:String)->Bool {
            switch name {
            case "综合维修": return maintenance
            case "综合施工": return construction
            default: return true // keep legacy/imported categories conservative
            }
        }
    }
    static func filtering(_ railway:Railway,_ selection:Selection)->Railway {
        var result=railway
        result.forbids=result.forbids.filter{selection.includes($0.name)}
        return result
    }
    static func filtering(_ document:DiagramDocument,railwayID:UUID,selection:Selection)->DiagramDocument {
        var result=document
        if let i=result.railways.firstIndex(where:{$0.id==railwayID}) {
            result.railways[i]=filtering(result.railways[i],selection)
        }
        return result
    }

    struct Window: Hashable {
        let name:String
        let begin:Int64
        let end:Int64
        let toBegin:Int64
        let toEnd:Int64
        init(name:String,begin:Int64,end:Int64,toBegin:Int64?=nil,toEnd:Int64?=nil) {
            self.name=name;self.begin=begin;self.end=end;self.toBegin=toBegin ?? begin;self.toEnd=toEnd ?? end
        }
        init(name:String,envelope:FourClockEnvelope) {
            self.init(name:name,begin:envelope.fromStart,end:envelope.fromEnd,toBegin:envelope.toStart,toEnd:envelope.toEnd)
        }
        var rectangular:Bool {begin==toBegin && end==toEnd}
        func reversed(period:Int64)->Self {
            let shift=FourClockEnvelope.modulo(toBegin,period)-toBegin
            return .init(name:name,begin:toBegin+shift,end:toEnd+shift,toBegin:begin+shift,toEnd:end+shift)
        }
        /// For unknown intermediate train event times, a full measured span
        /// cannot identify the line on each constituent leg. Conservatively
        /// check the hull of the relevant individual envelopes instead.
        func conservativeHull(period:Int64)->Self {
            let l=min(begin,toBegin),u=max(end,toEnd),start=FourClockEnvelope.modulo(l,period)
            return .init(name:name,begin:start,end:start+(u-l))
        }
        /// Strict internal spatial / temporal envelope. Both selected train
        /// boundaries themselves remain legal; no rendering inset enters here.
        func shiftedBand(departure:Int64,arrival:Int64,period:Int64)->ClosedRange<Int64>? {
            FourClockEnvelope.shiftBand(fromStart:begin,fromEnd:end,toStart:toBegin,toEnd:toEnd,
                                        departure:departure,arrival:arrival,period:period)
        }
        func matchingShift(departure:Int64,arrival:Int64,period:Int64,forward:Bool)->Int64? {
            guard let band=shiftedBand(departure:departure,arrival:arrival,period:period) else{return nil}
            return FourClockEnvelope.exitShift(band:band,period:period,forward:forward)
        }
        func matchingEnd(departure:Int64,arrival:Int64,period:Int64)->Int64? {
            matchingShift(departure:departure,arrival:arrival,period:period,forward:true)
        }
        func overlaps(departure:Int64,arrival:Int64,period:Int64)->Bool {
            matchingEnd(departure:departure,arrival:arrival,period:period) != nil
        }
    }
    struct Index {
        let period:Int64
        let directedLegs:[RailwayLeg]
        let windowsByLeg:[RailwayLeg:Set<Window>]
        func windows(from:Int,to:Int)->[Window] {
            guard from != to,!windowsByLeg.isEmpty else{return []}
            let low=min(from,to),high=max(from,to)
            let pieces=directedLegs.filter{$0.isDown==(from<to) && min($0.from,$0.to)>=low && max($0.from,$0.to)<=high}
            let exact=pieces.count==1 && pieces[0].from==from && pieces[0].to==to
            return Array(Set(pieces.flatMap{ leg in (windowsByLeg[leg] ?? []).map{exact ? $0:$0.conservativeHull(period:period)} })).sorted{
                ($0.begin,$0.end,$0.toBegin,$0.toEnd,$0.name)<($1.begin,$1.end,$1.toBegin,$1.toEnd,$1.name)
            }
        }
        func overlaps(from:Int,to:Int,departure:Int64,arrival:Int64)->Bool {
            windows(from:from,to:to).contains{$0.overlaps(departure:departure,arrival:arrival,period:period)}
        }
    }

    /// Expand historical cross-interval rows onto actual directed consecutive
    /// legs. Shared physical single-track legs always close in both directions.
    /// Qt different=false copies down to its actual inverse; an up-only
    /// imported window is conservatively retained if no corresponding down
    /// value exists. No inverse is invented for direction-specific bypasses.
    static func index(on railway:Railway,period:Int64)->Index? {
        guard period>0 else{return nil}
        guard !railway.forbids.isEmpty else{return .init(period:period,directedLegs:[],windowsByLeg:[:])}
        let down=RailwayLeg.chain(railway.stations,down:true), up=RailwayLeg.chain(railway.stations,down:false)
        let all=down+up, actual=Set(all)
        struct Item {let leg:RailwayLeg;let window:Window;let shared:Bool}
        var items=[Item]()
        for row in railway.forbids {
            guard row.unknownFourClockPayload==nil else{return nil}
            if let envelope=row.fourClock, envelope.period != period {return nil}
            if row.fourClock?.empty==true || (row.fourClock==nil && row.start==row.end) {continue}
            guard row.start>=0,row.end>=0,row.start<period/60,row.end<period/60,
                  let from=TrainRailwayBinding.stationIndex(named:row.from,on:railway),
                  let to=TrainRailwayBinding.stationIndex(named:row.to,on:railway),from != to else{return nil}
            let low=min(from,to),high=max(from,to)
            let legs=(from<to ? down:up).filter{min($0.from,$0.to)>=low && max($0.from,$0.to)<=high}
            guard legs.first?.from==from,legs.last?.to==to else{return nil}
            let start=Int64(row.start)*60,rawEnd=Int64(row.end)*60
            let w:Window
            if let envelope=row.fourClock {
                guard envelope.period==period, legs.count==1 || envelope.rectangular else{return nil}
                w=Window(name:row.name,envelope:envelope)
            } else {w=Window(name:row.name,begin:start,end:rawEnd<start ? rawEnd+period:rawEnd)}
            for l in legs {items.append(.init(leg:l,window:w,shared:row.sharedLegacy || (row.fourClock==nil && railway.forbidSettings[row.name]?.different==false)))}
        }
        var windows=[RailwayLeg:Set<Window>]()
        for item in items {
            let l=item.leg,w=item.window, reverse=RailwayLeg(from:l.to,to:l.from)
            // Undivided sets use the down value on an inverse pair when
            // present, even if the imported file retained stale up rows.
            if item.shared && !l.isDown && items.contains(where:{$0.leg==reverse && $0.window.name==w.name}) {continue}
            windows[l,default:[]].insert(w)
            if actual.contains(reverse) && (item.shared || RulerDepartureAdvice.isSingle(railway,from:l.from,to:l.to)) {
                windows[reverse,default:[]].insert(w.reversed(period:period))
            }
        }
        return .init(period:period,directedLegs:all,windowsByLeg:windows)
    }

    /// Independent audit of affected trains (including hidden ones) on every
    /// actually bound railway. A span with an omitted intermediate station is
    /// checked conservatively over its whole measured running interval.
    static func permits(document:DiagramDocument,train:Train,bindings:DocumentBindingResult?=nil,warning:((String)->Void)?=nil)->Bool {
        guard document.railways.contains(where:{!$0.forbids.isEmpty}) else{return true}
        guard let period=TrainTimeCalculations.periodSeconds(document.options.periodHours),
              let binding=(bindings ?? TrainRailwayBinding.bind(document:document)).trains[train.id] else{return false}
        guard !binding.runs.isEmpty else{return false}
        var permitted = true
        for rail in document.railways where !rail.forbids.isEmpty && binding.runs.contains(where:{$0.railwayID==rail.id}) {
            guard let index=index(on:rail,period:period) else{warning?("天窗待核：\(rail.name) 的天窗记录不完整");return false}
            for run in binding.runs where run.railwayID==rail.id {
                for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                    guard train.stops.indices.contains(a.timetableIndex),train.stops.indices.contains(b.timetableIndex),
                          let departure=train.stops[a.timetableIndex].departureTime.seconds,
                          let arrival=train.stops[b.timetableIndex].arrivalTime.seconds else{return false}
                    for window in index.windows(from:a.stationIndex,to:b.stationIndex)
                        where window.overlaps(departure:departure,arrival:arrival,period:period) {
                        guard let warning else {return false}
                        permitted = false
                        warning("天窗：\(rail.name) · \(window.name) · \(train.stops[a.timetableIndex].station) → \(train.stops[b.timetableIndex].station)")
                    }
                }
            }
        }
        return permitted
    }
}
