import Foundation
import SwiftUI

/// Automatic planning is a CP-SAT worker over an immutable request. Neither
/// the helper nor a proposed candidate edits the user's document.
enum CPSATPaintPlanner {
    private struct Moment {
        let v:CPSATExpression
        let base:Double
        init(_ v:CPSATExpression,_ base:Double=0){self.v=v;self.base=base}
        var low:Double {Double(v.low)+base};var high:Double {Double(v.high)+base}
        func shifted(_ s:Double)->Self {.init(v,base+s)}
    }
    private struct Halt {
        let flag:Int
        let extra:ExistingTrainAdjustmentAdvice.ExtraStop
        let arrival,departure:CPSATExpression
    }
    private struct OldPlan {let halts:[Int:Halt],offsets:[CPSATExpression],changed:Int,cost:CPSATExpression}
    private struct Movement {let id:Int,down:Bool,left:Moment,right:Moment}
    private struct StationEvent {let id:Int,down:Bool,pos:Int,time:Moment}
    private struct Occupation {let id:Int,down:Bool,a:Moment,d:Moment,single:Bool}
    private struct Edge:Hashable {let l:Int,r:Int}
    private struct Pair:Hashable {let a:Int,b:Int;init(_ x:Int,_ y:Int){a=min(x,y);b=max(x,y)}}
    private enum Fault:Error,LocalizedError {case invalid,tooLarge,cancelled
        var errorDescription:String? {switch self {case .invalid:return "线路或绑定事件数据不完整。";case .tooLarge:return "该候选模型超过当前规模上限。";case .cancelled:return "已取消。"}}
    }
    private struct ModelResult {let model:CPSATModel,start:CPSATExpression,waits:[Int:CPSATExpression],old:[Int:OldPlan],primary:CPSATExpression}
    private struct Candidate {let train:Train,plan:ExistingTrainAdjustmentAdvice.Plan?,shift:Int64,wait:Int64,newCost:Int64,objective:Int64,solver:String,scope:String,skipped:Int,truncated:Bool
        var order:(Int64,Int,Int,Int64) {
            (objective,plan?.affectedCount ?? 0,train.stops.filter{$0.hasStop && !$0.business}.count + (plan?.extraCount ?? 0),shift)
        }
    }

    /// Rank deterministic candidates by actual native baseline conflict peers;
    /// this constructs a pool, not a greedy timetable or relaxation of cap.
    private static func ranked(document:DiagramDocument,rail:Railway,proposed:Train,bindings:DocumentBindingResult,request:RulerPaintPlanner.Request,timer:PaintSearchBudget,probeOffsets:[Int64]?=nil)->[Int] {
        let index=Dictionary(uniqueKeysWithValues:document.trains.enumerated().map{($1.id,$0)})
        var score=[Int:Int]();let offsets=Set(probeOffsets ?? [Int64(0),Int64(request.searchLimit)/2,Int64(request.searchLimit)]).sorted()
        for shift in offsets {
            if Task.isCancelled || timer.remaining()==0 {return []}
            guard let table=RulerDepartureAdvice.shift(table:proposed.stops,by:shift,periodHours:document.options.periodHours) else{continue}
            var train=proposed;train.stops=table;var trial=document;trial.trains.append(train)
            let report=RunningLineInput(trial,bindings:bindings).analyze(focusing:train.id)
            for r in report.bufferDetails {if let i=index[r.firstID==train.id ? r.secondID:r.firstID]{score[i,default:0]+=2}}
            for r in report.details+report.pending {if let i=index[r.firstID==train.id ? r.secondID:r.firstID]{score[i,default:0]+=2}}
            for r in DiagramAnalysis.configuredHeadwayConflicts(in:trial,railway:rail,focusing:train.id,bindings:bindings) ?? [] {
                if let other=(r.firstTrainID==train.id ? r.secondTrainID:r.firstTrainID),let i=index[other]{score[i,default:0]+=1}
            }
            for (id,names) in StationOperationPolicy.blockers(document:trial,railway:rail,table:train.stops,excluding:train.id) {if let i=index[id]{score[i,default:0]+=names.count}}
        }
        // Include the immediate traffic neighborhood of directly conflicting
        // services, to make cascaded adjustment possible without pre-running
        // a greedy solver. Count actual native station-event proximity.
        var neighboring=[Int:Int](),seen=Set<String>()
        let rule=rail.headwayRules ?? .legacyDiagnostic
        if !score.isEmpty,let axis=GreedyEventAxis.build(document:document,railway:rail,excluding:nil,defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings) {
            let radius:Int64=rail.stations.count>30 ? 1800:600
            for (station,group) in axis.events {
                for e in group {
                    if Task.isCancelled || timer.remaining()==0 {return []}
                    guard let id=axis.lineTrains[e.line]?.id,let seed=index[id],score[seed] != nil else{continue}
                    for other in group where other.line != e.line {
                        guard let id=axis.lineTrains[other.line]?.id,let peer=index[id],peer != seed,score[peer]==nil else{continue}
                        let difference=min(axis.gap(e.time,other.time),axis.gap(other.time,e.time));guard difference<=radius else{continue}
                        let key="\(station):\(seed):\(peer)";if seen.insert(key).inserted {neighboring[peer,default:0]+=1+Int((radius-difference)/60)}
                    }
                }
            }
        }
        let current=Set(bindings.trains[proposed.id]?.runs.flatMap{$0.stops.map(\.stationID)} ?? [])
        let start=request.clock.secondsSinceStart ?? 0,period=TrainTimeCalculations.periodSeconds(document.options.periodHours) ?? 86400
        func proximity(_ train:Train)->Int64 {
            train.stops.filter{current.contains($0.station)}.compactMap{$0.departureTime.seconds}.map{let d=abs($0-start)%period;return min(d,period-d)}.min() ?? period
        }
        let distances=document.trains.map(proximity)
        return document.trains.indices.filter{ i in
            let t=document.trains[i],b=bindings.trains[t.id]
            return t.stops.count>=2 && b?.mode != .ambiguous && b?.runs.contains(where:{$0.railwayID==rail.id})==true && TrainTimeCalculations.expand(t.stops,periodHours:document.options.periodHours) != nil
        }.sorted{a,b in (-(score[a] ?? 0),-(neighboring[a] ?? 0),distances[a],a)<(-(score[b] ?? 0),-(neighboring[b] ?? 0),distances[b],b)}
    }

    private static func build(document:DiagramDocument,rail:Railway,request:RulerPaintPlanner.Request,proposed:Train,resolved:RulerDirectScheduler.ResolvedRoute,
                              bindings:DocumentBindingResult,pool:[Int],shiftLimit:Int64,upper:Int64?,timer:PaintSearchBudget,spanOverride:Int64?=nil,offerStops:Bool=false)throws->ModelResult {
        guard let period=TrainTimeCalculations.periodSeconds(document.options.periodHours),(3600...259200).contains(period),
              let earliest=request.clock.secondsSinceStart,(0..<period).contains(earliest),
              request.searchLimit>=0,Int64(request.searchLimit)<period,
              let baseLast=proposed.stops.last?.arrivalTime.clock,
              let baseline=request.clock.forwardWithinPeriod(to:baseLast,periodHours:document.options.periodHours)?.seconds else{throw Fault.invalid}
        let span=spanOverride ?? (request.rangeMode ? Int64(request.searchLimit):0),budget=min(request.technicalWaitLimit,period-1),limit=min(shiftLimit,period-1)
        let n=resolved.path.count,latest=earliest+span,maximum=latest+period-1
        var model=CPSATModel(),old=[Int:OldPlan](),waits=[Int:CPSATExpression](),newHalts=[CPSATExpression]()
        func check()throws {if Task.isCancelled {throw Fault.cancelled};if timer.remaining()==0 {throw CPSATProcess.Failure.timeout};if model.constraints.count>450000 {throw Fault.tooLarge}}
        func sum(_ values:[CPSATExpression])->CPSATExpression {values.reduce(.init(0),+)}
        var cache=[ExistingTrainAdjustmentAdvice.LegKey:RulerInterval?]()
        var oldWaits=[CPSATExpression]()
        for ti in pool {
            try check();let train=document.trains[ti],m=train.stops.count
            guard let binding=bindings.trains[train.id],m>=2,binding.mode != .ambiguous else{continue}
            let bound=Set(binding.runs.flatMap{$0.stops.map(\.timetableIndex)})
            let eligible=offerStops && budget>0 ? ExistingTrainAdjustmentAdvice.eligibleStops(train,binding,rail,request.ruler,cache:&cache):[:]
            var halts=[Int:Halt]()
            var offsets=[CPSATExpression](),costs=[CPSATExpression]()
            offsets.append(model.variable("o_\(ti)_0",-limit,limit))
            costs.append(model.abs(offsets[0],name:"old_origin_\(ti)"))
            for j in 1..<(m-1) {
                let row=train.stops[j]
                guard let a=row.arrivalTime.clock,let d=row.departureTime.clock,let dw=a.forwardWithinPeriod(to:d,periodHours:document.options.periodHours)?.seconds else{throw Fault.invalid}
                if let extra=eligible[j] {
                    let flag=model.boolean("old_halt_\(ti)_\(j)"),h=model.boolExpr(flag)
                    let wait=model.variable("old_wait_\(ti)_\(j)",0,budget)
                    model.bound(wait-h,low:0)
                    model.equal(wait,.init(0),enforce:[CPSATModel.neg(flag)])
                    let incoming=offsets[j-1]
                    let outgoing=model.variable("o_\(ti)_\(j)",-limit,limit)
                    let arrival=model.variable("oa_\(ti)_\(j)",-limit,limit)
                    let departure=model.variable("od_\(ti)_\(j)",-limit,limit)
                    model.equal(arrival,incoming+h.scaled(extra.stop))
                    model.equal(departure,arrival+wait)
                    model.equal(outgoing,departure+h.scaled(extra.start))
                    offsets.append(outgoing)
                    costs.append(wait+h.scaled(extra.start+extra.stop))
                    oldWaits.append(wait);newHalts.append(h)
                    halts[j]=Halt(flag:flag,extra:extra,arrival:arrival,departure:departure)
                    continue
                }
                if !row.hasStop || !bound.contains(j) || dw==0 {offsets.append(offsets[j-1]);continue}
                offsets.append(model.variable("o_\(ti)_\(j)",-limit,limit))
                let delta=offsets[j]-offsets[j-1]
                model.bound(delta,low:ExistingTrainAdjustmentAdvice.protects(row,train,document) ? 0:1-dw,high:period-1-dw)
                costs.append(model.abs(delta,name:"old_dwell_\(ti)_\(j)"))
            }
            let total=sum(costs),changed=model.boolean("changed_\(ti)")
            model.equal(total,.init(0),enforce:[CPSATModel.neg(changed)])
            model.bound(total,low:1,enforce:[changed])
            old[ti] = .init(halts:halts,offsets:offsets,changed:changed,cost:total)
        }
        let changedSum=sum(old.values.map{model.boolExpr($0.changed)})
        model.bound(changedSum,high:Int64(request.maximumAdjustedTrains ?? old.count))
        let start=model.variable("new_start",earliest,latest)
        let observed=Set(document.trains.flatMap{$0.stops.filter(\.hasStop).map(\.station)})
        let planned=try RulerDirectScheduler.generate(resolved,departure:request.clock,dwell:request.durations,periodHours:document.options.periodHours)
        guard let times=TrainTimeCalculations.expand(planned,periodHours:document.options.periodHours) else{throw Fault.invalid}
        var arrivals=[CPSATExpression](),departures=[CPSATExpression](),stops=[CPSATExpression](),slack:Int64=0
        for j in 0..<n {
            let station=rail.stations[resolved.path[j]],name=resolved.names[j]
            let allowed=j>0 && j<n-1 && (station.allowsMeeting || station.allowsOvertaking) && (station.passenger != false || station.freight != false || observed.contains(name))
            if j>0 && budget>0 {slack+=Int64(resolved.legs[j-1].startAllowance+resolved.legs[j-1].stopAllowance)}
            let arr=model.variable("A_\(j)",times[j].arrivalSeconds,min(maximum,times[j].arrivalSeconds+span+budget+slack))
            let dep=model.variable("D_\(j)",times[j].departureSeconds,min(maximum,times[j].departureSeconds+span+budget+slack))
            arrivals.append(arr);departures.append(dep)
            if j==0 || j==n-1 {model.equal(arr,dep);stops.append(.init(1))}
            else if let dwell=request.durations[name], dwell>0 {
                let extra = allowed && budget>0 ? model.variable("extend_\(j)",0,budget) : CPSATExpression(0)
                if extra.high>0 { waits[j]=extra }
                model.equal(dep-arr,extra+CPSATExpression(dwell))
                stops.append(.init(1))
            }
            else if allowed && budget>0 {
                let w=model.variable("wait_\(j)",0,budget),b=model.boolean("halt_\(j)")
                model.equal(dep-arr,w);model.equal(w,.init(0),enforce:[CPSATModel.neg(b)]);model.bound(w,low:1,enforce:[b])
                waits[j]=w;let halt=model.boolExpr(b);stops.append(halt);newHalts.append(halt)
            } else {model.equal(arr,dep);stops.append(.init(0))}
        }
        model.equal(arrivals[0],start);model.bound(sum(Array(waits.values)+oldWaits),high:budget);model.bound(arrivals[n-1]-start,high:period-1)
        for j in resolved.legs.indices {let l=resolved.legs[j];model.equal(arrivals[j+1],departures[j] + CPSATExpression(Int64(l.runtime)) + stops[j].scaled(Int64(l.startAllowance))+stops[j+1].scaled(Int64(l.stopAllowance)))}
        let primary=arrivals[n-1] - start - CPSATExpression(baseline) + sum(old.values.map(\.cost))
        model.bound(primary,low:0)
        if let upper {model.bound(primary,high:upper)}
        let secondary=changedSum,tertiary=sum(newHalts)
        let haltWeight=Int64(n+oldWaits.count)+1
        let weight=(Int64(old.count)+1)*haltWeight
        guard primary.high<Int64.max/4/weight, primary.low > Int64.min/4/weight else{throw Fault.tooLarge}
        let ranked=primary.scaled(weight)+secondary.scaled(haltWeight)+tertiary
        let extra=span+1
        let objective: CPSATExpression = max(ranked.high,-ranked.low) < Int64.max/4/max(1,extra) ? ranked.scaled(extra) + start - CPSATExpression(earliest):ranked
        model.minimize(objective)
        var active=[Pair:Int]()
        func activation(_ i:Int,_ j:Int)->[Int] {
            guard i>=0,j>=0 else{return []};let key=Pair(i,j)
            if let a=active[key]{return [a]}
            let one=old[i]?.changed,two=old[j]?.changed
            if let one,let two {
                let a=model.boolean("active_\(key.a)_\(key.b)"),v=model.boolExpr(a)
                model.bound(v-model.boolExpr(one),low:0);model.bound(v-model.boolExpr(two),low:0);model.bound(v-model.boolExpr(one)-model.boolExpr(two),high:0);active[key]=a;return [a]
            }
            return (one ?? two).map{[$0]} ?? []
        }
        func offset(_ i:Int,_ j:Int)->CPSATExpression {guard let o=old[i],!o.offsets.isEmpty else{return .init(0)};return o.offsets[min(max(j,0),o.offsets.count-1)]}
        func relevant(_ a:Int,_ b:Int)->Bool {a != b && (a<0 || b<0 || old[a] != nil || old[b] != nil)}
        struct Bound {let x:CPSATExpression,low:Int64?,high:Int64?}
        func ge(_ a:Moment,_ b:Moment,_ gap:Double)->Bound {.init(x:a.v-b.v,low:Int64(ceil(gap-a.base+b.base-1e-7)),high:nil)}
        func le(_ a:Moment,_ b:Moment,_ gap:Double)->Bound {.init(x:a.v-b.v,low:nil,high:Int64(floor(gap-a.base+b.base+1e-7)))}
        func viable(_ b:Bound)->Bool {(b.low.map{b.x.high >= $0} ?? true) && (b.high.map{b.x.low <= $0} ?? true)}
        func certain(_ b:Bound)->Bool {(b.low.map{b.x.low >= $0} ?? true) && (b.high.map{b.x.high <= $0} ?? true)}
        func alternatives(_ choices:[[Bound]],_ base:[Int]) {
            let valid=choices.filter{$0.allSatisfy(viable)}
            if valid.contains(where:{$0.allSatisfy(certain)}) {return}
            if valid.isEmpty {model.impossible(base);return}
            if valid.count==1 {for b in valid[0] {model.bound(b.x,low:b.low,high:b.high,enforce:base)};return}
            let flags=valid.indices.map{_ in model.boolean("order")}
            model.append(["bool_or":["literals":flags]],base)
            for (flag,group) in zip(flags,valid) {for b in group {model.bound(b.x,low:b.low,high:b.high,enforce:base+[flag])}}
        }
        func copies(_ a:Moment,_ b:Moment,_ c:Moment,_ d:Moment,_ margin:Double)->ClosedRange<Int> {
            let lo=Int(floor((min(a.low-c.high,b.low-d.high)-margin)/Double(period)))-1
            let hi=Int(ceil((max(a.high-c.low,b.high-d.low)+margin)/Double(period)))+1
            return lo...hi
        }
        // Each unchanged running leg has one offset. Intersect all allowed
        // domains for the same ordered pair without introducing order literals.
        struct OffsetPair: Hashable { let i,j,left,right:Int }
        var exclusions=[OffsetPair:[ClosedRange<Int64>]]()
        func separation(_ a:Moment,_ b:Moment,_ c:Moment,_ d:Moment,_ gap:Int64,_ i:Int,_ j:Int,unknown:Bool=false) {
            let g=Double(gap)
            for k in copies(a,b,c,d,g) {
                let l=c.shifted(Double(k)*Double(period)),r=d.shifted(Double(k)*Double(period))
                if i >= 0, j >= 0, !unknown, a.v.vars == b.v.vars, l.v.vars == r.v.vars,
                   a.v.constant == 0, b.v.constant == 0, l.v.constant == 0, r.v.constant == 0 {
                    let lo=max(a.v.low-l.v.high,min(Int64(floor(-g-a.base+l.base+1e-7))+1,
                               Int64(floor(-g-b.base+r.base+1e-7))+1))
                    let hi=min(a.v.high-l.v.low,max(Int64(ceil(g-a.base+l.base-1e-7))-1,
                               Int64(ceil(g-b.base+r.base-1e-7))-1))
                    if lo<=hi {
                        let key=OffsetPair(i:i,j:j,left:a.v.vars.keys.first ?? -1,right:l.v.vars.keys.first ?? -1)
                        exclusions[key,default:[]].append(lo...hi)
                    }
                    continue
                }
                let base=activation(i,j)
                if unknown {
                    alternatives([[ge(a,l,0),ge(b,r,0.000001)],[ge(a,l,0.000001),ge(b,r,0)],[le(a,l,0),le(b,r,-0.000001)],[le(a,l,-0.000001),le(b,r,0)]],base)
                } else {alternatives([[ge(a,l,g),ge(b,r,g)],[le(a,l,-g),le(b,r,-g)]],base)}
            }
        }
        func closure(_ a:Moment,_ b:Moment,_ w:ForbidPolicy.Window,_ base:[Int]) {
            let fs=Moment(.init(0),Double(w.begin)),ts=Moment(.init(0),Double(w.toBegin)),fe=Moment(.init(0),Double(w.end)),te=Moment(.init(0),Double(w.toEnd))
            let lo=Int(floor((min(a.low-fe.high,b.low-te.high))/Double(period)))-1,hi=Int(ceil((max(a.high-fs.low,b.high-ts.low))/Double(period)))+1
            for k in lo...hi {let q=Double(k)*Double(period);alternatives([[le(a,fs.shifted(q),0),le(b,ts.shifted(q),0)],[ge(a,fe.shifted(q),0),ge(b,te.shifted(q),0)]],base)}
        }
        func product(_ a:CPSATExpression,_ b:CPSATExpression)->CPSATExpression {
            if a.vars.isEmpty {return b.scaled(a.constant)};if b.vars.isEmpty {return a.scaled(b.constant)}
            let v=model.variable("both_halts",0,1);model.bound(v-a,high:0);model.bound(v-b,high:0);model.bound(v-a-b,low:-1);return v
        }
        // Every bound railway touched by an adjustable service is covered. The
        // active railway is always covered, including its frozen old graph.
        let activeRails=Set(pool.flatMap{bindings.trains[document.trains[$0].id]?.runs.map(\.railwayID) ?? []} + [rail.id])
        for railway in document.railways where activeRails.contains(railway.id) {
            try check();let y=DiagramOrdinateGeometry.layout(on:railway).coefficients,rule=railway.headwayRules ?? .legacyDiagnostic
            guard rule.valid,let windows=ForbidPolicy.index(on:railway,period:period),let axis=GreedyEventAxis.build(document:document,railway:railway,excluding:nil,defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings) else{throw Fault.invalid}
            var moves=[Edge:[Movement]](),events=[Int:[StationEvent]](),occupation=[Int:[Occupation]]()
            var runByLine=[Int:(Int,BoundTrainRun)]();var lineID=0
            for (i,train) in document.trains.enumerated() {
                try check()
                for run in bindings.trains[train.id]?.runs ?? [] where run.railwayID==railway.id {
                    lineID+=1;runByLine[lineID]=(i,run)
                    let down=run.direction==0
                    guard run.direction==0 || run.direction==1 else{if old[i] != nil {throw Fault.invalid};continue}
                    for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                        let u=a.stationIndex,v=b.stationIndex
                        guard railway.stations.indices.contains(u),railway.stations.indices.contains(v), down ? u<v:u>v,
                              train.stops.indices.contains(a.timetableIndex),train.stops.indices.contains(b.timetableIndex),
                              let dep=train.stops[a.timetableIndex].departureTime.clock,let arr=train.stops[b.timetableIndex].arrivalTime.clock,
                              let at=dep.secondsSinceStart,let dt=dep.forwardWithinPeriod(to:arr,periodHours:document.options.periodHours)?.seconds else{if old[i] != nil{throw Fault.invalid};continue}
                        let shift=old[i]?.halts[a.timetableIndex]?.departure ?? offset(i,a.timetableIndex)
                        let endShift=old[i]?.halts[b.timetableIndex]?.arrival ?? shift
                        model.bound(endShift-shift,high:period-1-dt)
                        if let change=old[i] {for w in windows.windows(from:u,to:v){closure(.init(shift,Double(at)),.init(endShift,Double(at+dt)),w,[change.changed])}}
                        let lo=min(u,v),hi=max(u,v),mask=down ? 1:2
                        var prev=lo,prevTime=Double(at)+(down ? 0:Double(dt))
                        for k in (lo+1)...hi where k==hi || (railway.stations[k].direction ?? 3)&mask != 0 {
                            let next:Double
                            if k==hi {next=Double(at)+(down ? Double(dt):0)}
                            else {guard let yu=y[u],let yv=y[v],let yy=y[k],yu != yv else{break};next=Double(at)+Double(dt)*(yy-yu)/(yv-yu)}
                            guard next.isFinite,down ? next>=prevTime:next<=prevTime else{break}
                            let wrap=min(prevTime,next)>=Double(period) ? Double(period):0
                            moves[.init(l:prev,r:k),default:[]].append(.init(id:i,down:down,left:.init(down ? shift:endShift,prevTime-wrap),right:.init(down ? endShift:shift,next-wrap)))
                            prev=k;prevTime=next
                        }
                    }
                }
            }
            struct OccKey:Hashable {let station:Int,line:Int}
            struct OccPartial {var a:Moment?;var d:Moment?;var down:Bool;var id:Int;var aRaw:Int64?;var dRaw:Int64?;var single:Bool}
            var raw=[OccKey:OccPartial]()
            for (station,group) in axis.events {
                for e in group {
                    try check()
                    guard let (i,run)=runByLine[e.line] else{throw Fault.invalid}
                    let down=e.direction==0,former=down ? 1:2,latter=down ? 2:1
                    var row:Int?=nil,actual:Int?=nil
                    if let z=run.stops.firstIndex(where:{$0.stationIndex==station}){actual=z;row=run.stops[z].timetableIndex-(e.position & latter != 0 ? 0:1)}
                    else {for (a,b) in zip(run.stops,run.stops.dropFirst()) where min(a.stationIndex,b.stationIndex)<station && max(a.stationIndex,b.stationIndex)>station {row=a.timetableIndex;break}}
                    if old[i] != nil && row==nil {throw Fault.invalid}
                    if let z=actual,let halt=old[i]?.halts[run.stops[z].timetableIndex] {
                        let arrival=Moment(halt.arrival,Double(e.time)),departure=Moment(halt.departure,Double(e.time))
                        events[station,default:[]].append(.init(id:i,down:down,pos:former,time:arrival))
                        events[station,default:[]].append(.init(id:i,down:down,pos:latter,time:departure))
                        let single=RulerDepartureAdvice.isSingle(railway,from:run.stops[z-1].stationIndex,to:station) || RulerDepartureAdvice.isSingle(railway,from:station,to:run.stops[z+1].stationIndex)
                        occupation[station,default:[]].append(.init(id:i,down:down,a:arrival,d:departure,single:single))
                        continue
                    }
                    let t=Moment(offset(i,row ?? 0),Double(e.time))
                    events[station,default:[]].append(.init(id:i,down:down,pos:e.position,time:t))
                    let key=OccKey(station:station,line:e.line)
                    var single=false
                    if let z=actual {if z>0 {single = single || RulerDepartureAdvice.isSingle(railway,from:run.stops[z-1].stationIndex,to:station)};if z+1<run.stops.count {single = single || RulerDepartureAdvice.isSingle(railway,from:station,to:run.stops[z+1].stationIndex)}}
                    var part=raw[key] ?? .init(down:down,id:i,single:single)
                    if e.position & former != 0 {part.a=t;part.aRaw=e.time};if e.position & latter != 0 {part.d=t;part.dRaw=e.time};raw[key]=part
                }
            }
            for (key,r) in raw {if let a=r.a,let d=r.d,let ar=r.aRaw,let dr=r.dRaw {occupation[key.station,default:[]].append(.init(id:r.id,down:r.down,a:a,d:dr<ar ? d.shifted(Double(period)):d,single:r.single))}}
            if railway.id==rail.id {
                let down=resolved.path[0]<resolved.path[n-1],former=down ? 1:2,latter=down ? 2:1
                for j in 0..<n {
                    let s=resolved.path[j],a=Moment(arrivals[j]),d=Moment(departures[j]);var single=false
                    if j>0 {single = single || RulerDepartureAdvice.isSingle(railway,from:resolved.path[j-1],to:s);events[s,default:[]].append(.init(id:-1,down:down,pos:former,time:a))}
                    if j+1<n {single = single || RulerDepartureAdvice.isSingle(railway,from:s,to:resolved.path[j+1]);events[s,default:[]].append(.init(id:-1,down:down,pos:latter,time:d))}
                    if j>0 && j+1<n {occupation[s,default:[]].append(.init(id:-1,down:down,a:a,d:d,single:single))}
                    if j+1<n {
                        let next=resolved.path[j+1],end=Moment(arrivals[j+1]);moves[.init(l:min(s,next),r:max(s,next)),default:[]].append(.init(id:-1,down:down,left:down ? d:end,right:down ? end:d));for w in windows.windows(from:s,to:next){closure(d,end,w,[])}
                        // Native event axis interpolates at skipped ordinates,
                        // including direction-only stations. Reproduce its
                        // per-combination rounding without fabricating a stop.
                        if let aY=y[s],let bY=y[next],aY != bY {
                            let leg=resolved.legs[j]
                            for k in (min(s,next)+1)..<max(s,next) where (railway.stations[k].direction ?? 3) != 0 {
                                guard let yy=y[k] else{continue};let fraction=(yy-aY)/(bY-aY)
                                guard fraction.isFinite,(0...1).contains(fraction) else{continue}
                                func rounded(_ a:Int,_ b:Int)->Int64 {Int64((Double(leg.runtime+a*leg.startAllowance+b*leg.stopAllowance)*fraction).rounded())}
                                let z=rounded(0,0),sa=rounded(1,0)-z,sb=rounded(0,1)-z,interaction=rounded(1,1)-z-sa-sb
                                let time=Moment(departures[j]+CPSATExpression(z)+stops[j].scaled(sa)+stops[j+1].scaled(sb)+product(stops[j],stops[j+1]).scaled(interaction))
                                events[k,default:[]].append(.init(id:-1,down:down,pos:3,time:time))
                            }
                        }
                    }
                }
            }
            for (edge,group) in moves {
                try check();let tracks=railway.stations[edge.r].previousTrackCount
                if (tracks ?? 0)>=3 {continue}
                for x in group.indices {if x%16==0 {try check()};for z in group.indices.dropFirst(x+1) {let a=group[x],b=group[z];guard relevant(a.id,b.id) else{continue};let opposite=a.down != b.down
                    if opposite && tracks==2 {continue}
                    separation(a.left,a.right,b.left,b.right,opposite ? rule.stationClearanceSeconds:rule.trackingSeconds,a.id,b.id,unknown:opposite && tracks==nil)
                }}
            }
            for (_,group) in events {
                try check();for x in group.indices {if x%16==0 {try check()};for z in group.indices.dropFirst(x+1) {let a=group[x],b=group[z];guard relevant(a.id,b.id),a.down==b.down else{continue};let gap=(a.pos&b.pos != 0) ? rule.trackingSeconds:rule.stationClearanceSeconds;separation(a.time,a.time,b.time,b.time,gap,a.id,b.id)}}
            }
            for (station,group) in occupation {
                try check();let s=railway.stations[station];if s.allowsMeeting && s.allowsOvertaking {continue}
                for x in group.indices {if x%16==0 {try check()};for z in group.indices.dropFirst(x+1) {let a=group[x],b=group[z];guard relevant(a.id,b.id) else{continue}
                    if a.down==b.down && !s.allowsOvertaking {separation(a.a,a.d,b.a,b.d,0,a.id,b.id)}
                    else if a.down != b.down && !s.allowsMeeting && (a.single || b.single) {
                        let base=activation(a.id,b.id)
                        for k in copies(a.d,a.a,b.a,b.d,1) {let q=Double(k)*Double(period);alternatives([[le(a.d,b.a.shifted(q),-1)],[ge(a.a,b.d.shifted(q),1)]],base)}
                    }
                }}
            }
        }
        for (key,ranges) in exclusions {
            try check()
            let domain=allowedOffsets(excluding:ranges,limit:2*limit)
            let base=ranges.contains{$0.contains(0)} ? activation(key.i,key.j):[]
            if domain.isEmpty {model.impossible(base);continue}
            let terms=[(key.left,"1"),(key.right,"-1")].filter{$0.0>=0}
            model.append(["linear":["vars":terms.map{$0.0},"coeffs":terms.map{$0.1},"domain":domain.map(String.init)] as [String:Any]],base)
        }
        try check();return .init(model:model,start:start,waits:waits,old:old,primary:primary)
    }

    static func searchSlice(remaining:Double,constraints:Int,expanded:Bool,hasPlan:Bool)->Double {
        let base=expanded ? 60.0:8.0
        let scaled=min(expanded ? 110.0:22.0,base+Double(constraints)/3000)
        return min(max(0,remaining-0.25),hasPlan ? scaled*0.65:scaled)
    }

    static func allowedOffsets(excluding ranges:[ClosedRange<Int64>],limit:Int64)->[Int64] {
        var start = -limit, domain=[Int64]()
        for r in ranges.sorted(by:{$0.lowerBound<$1.lowerBound}) {
            if r.lowerBound>limit {break}
            if r.lowerBound>start {domain += [start,r.lowerBound-1]}
            if r.upperBound>=limit {return domain}
            start=max(start,r.upperBound+1)
        }
        return domain+[start,limit]
    }

    private static func value(_ x:CPSATExpression,_ values:[Int64])->Int64? {
        var result=x.constant
        for (i,c) in x.vars {guard values.indices.contains(i) else{return nil};let (term,o)=values[i].multipliedReportingOverflow(by:c);let (s,o2)=result.addingReportingOverflow(term);guard !o && !o2 else{return nil};result=s}
        return result
    }
    private static func verified(_ result:ModelResult,response:CPSATProcess.Response,request:RulerPaintPlanner.Request,document:DiagramDocument,rail:Railway,proposed:Train,resolved:RulerDirectScheduler.ResolvedRoute,bindings:DocumentBindingResult,scope:String)->Candidate? {
        guard response.status=="OPTIMAL" || response.status=="FEASIBLE",response.values.count==result.model.variables.count else{return nil}
        let values=response.values.compactMap(Int64.init)
        guard values.count==response.values.count,let raw=value(result.start,values),let first=request.clock.secondsSinceStart,
              raw>=first,raw-first<=Int64(request.rangeMode ? request.searchLimit:0),
              let period=TrainTimeCalculations.periodSeconds(document.options.periodHours),let clock=TrainTimeValue(secondsSinceStart:raw%period),
              let cost=value(result.primary,values) else{return nil}
        var dwell=request.durations,wait:Int64=0,technical=Set<String>()
        for (j,w) in result.waits {
            guard resolved.names.indices.contains(j),j>0,j<resolved.names.count-1,let q=value(w,values),q>=0 else{return nil}
            if q>0 {
                let name=resolved.names[j], station=rail.stations[resolved.path[j]]
                let booked=dwell[name] ?? 0
                guard station.allowsMeeting || station.allowsOvertaking,
                      q<=request.technicalWaitLimit-wait, booked>=0, booked<period-q else{return nil}
                if booked==0 {technical.insert(name)}
                dwell[name]=booked+q
                wait+=q
            }
        }
        guard wait<=request.technicalWaitLimit,
              let baseline=try? RulerDirectScheduler.generate(resolved,departure:clock,dwell:request.durations,periodHours:document.options.periodHours),
              var table=try? RulerDirectScheduler.generate(resolved,departure:clock,dwell:dwell,periodHours:document.options.periodHours),
              table.map(\.station)==resolved.names else{return nil}
        for i in table.indices where technical.contains(table[i].station){table[i].business=false}
        // Recount from actual clocks, independently of solver wait variables.
        var measured:Int64=0
        for stop in table.dropFirst().dropLast() {
            let booked=request.durations[stop.station] ?? 0
            guard let a=stop.arrivalTime.clock, let d=stop.departureTime.clock,
                  let actual=a.forwardWithinPeriod(to:d,periodHours:document.options.periodHours)?.seconds,
                  stop.business == (booked>0), actual>=booked else{return nil}
            measured += actual-booked
        }
        guard measured==wait else{return nil}
        var train=proposed;train.stops=table;train.applyCategory(request.category)
        var suggestions=[ExistingTrainAdjustmentAdvice.Suggestion]()
        for (i,o) in result.old.sorted(by:{$0.key<$1.key}) {
            guard document.trains.indices.contains(i),let actual=value(.init(variable:o.changed,low:0,high:1),values) else{return nil}
            let offsets=o.offsets.compactMap{value($0,values)},old=document.trains[i]
            guard offsets.count==old.stops.count-1,!offsets.isEmpty,actual==(offsets.contains(where:{$0 != 0}) ? 1:0) else{return nil}
            if actual==0 {continue}
            let boundRows=Set(bindings.trains[old.id]?.runs.flatMap{$0.stops.map(\.timetableIndex)} ?? [])
            let added=o.halts.filter{values[$0.value.flag]==1}.mapValues(\.extra)
            var rows=old.stops
            for j in rows.indices {
                let incoming=offsets[max(0,j-1)]+(added[j]?.stop ?? 0),outgoing=offsets[min(j,offsets.count-1)]-(added[j]?.start ?? 0)
                guard let a=rows[j].arrivalTime.clock,let d=rows[j].departureTime.clock,
                      let dw=a.forwardWithinPeriod(to:d,periodHours:document.options.periodHours)?.seconds,
                      let newA=a.shifted(bySeconds:incoming,periodHours:document.options.periodHours),let newD=d.shifted(bySeconds:outgoing,periodHours:document.options.periodHours) else{return nil}
                if j>0 && j+1<rows.count {
                    guard (0..<period).contains(dw+outgoing-incoming) else{return nil}
                    if ExistingTrainAdjustmentAdvice.protects(rows[j],old,document) && outgoing<incoming {return nil}
                    if rows[j].hasStop && dw+outgoing-incoming<=0 {return nil}
                    if added[j] != nil && outgoing<=incoming {return nil}
                    if added[j]==nil && (!rows[j].hasStop || !boundRows.contains(j)) && incoming != outgoing {return nil}
                }
                rows[j].arrivalTime=rows[j].arrivalTime.replacingClock(newA);rows[j].departureTime=rows[j].departureTime.replacingClock(newD)
            }
            guard TrainTimeCalculations.expand(rows,periodHours:document.options.periodHours) != nil else{return nil}
            let j=offsets.firstIndex(where:{$0 != 0}) ?? 0
            guard let od=old.stops[j].departureTime.seconds,let nd=rows[j].departureTime.seconds else{return nil}
            suggestions.append(.init(train:old.number,trainID:old.id,originalStops:old.stops,adjustedStops:rows,station:rows[j].station,waitSeconds:offsets[j],prefixShiftSeconds:offsets[max(0,j-1)],oldDeparture:od,newDeparture:nd,jointOffsets:offsets,extraStops:added))
        }
        var plan=suggestions.isEmpty ? nil:ExistingTrainAdjustmentAdvice.Plan(adjustments:suggestions)
        if suggestions.contains(where:{!$0.extraStops.isEmpty}) {
            plan?.stopContext = .init(railwayID:rail.id,intervals:request.ruler.intervals,different:request.ruler.different,remaining:request.technicalWaitLimit-wait)
        }
        guard request.maximumAdjustedTrains.map({(plan?.affectedCount ?? 0)<=$0}) ?? true else{return nil}
        guard let trial=ExistingTrainAdjustmentAdvice.applying(plan ?? .init(adjustments:[]),proposed:train,to:document) else{return nil}
        let graph=TrainRailwayBinding.bind(document:trial)
        let skipped=trial.trains.filter{$0.stops.count>1 && graph.trains[$0.id]?.runs.isEmpty==true}.count
        guard graph.trains[train.id]?.runs.contains(where:{$0.railwayID==rail.id && $0.stops.count==table.count})==true,
              let end=table.last?.arrivalTime.clock,let baseEnd=baseline.last?.arrivalTime.clock,
              let elapsed=clock.forwardWithinPeriod(to:end,periodHours:document.options.periodHours)?.seconds,
              let baseElapsed=clock.forwardWithinPeriod(to:baseEnd,periodHours:document.options.periodHours)?.seconds,
              elapsed>=baseElapsed,elapsed-baseElapsed+(plan?.totalWait ?? 0)==cost else{return nil}
        return .init(train:train,plan:plan,shift:raw-first,wait:wait,newCost:elapsed-baseElapsed,objective:cost,solver:response.status,scope:scope,skipped:skipped,truncated:false)
    }

    static func compute(_ request:RulerPaintPlanner.Request)->RulerPaintPlanner.Outcome {
        if Task.isCancelled{return .cancelled}
        let began = request.progress?.start ?? ContinuousClock.now
        guard request.solveSeconds.map({ $0.isFinite && $0 > 0 }) ?? true else {return .failure("求解时限须为正数。")}
        var timer = PaintSearchBudget(seconds:request.solveSeconds,start:began)
        timer.progress=request.progress
        guard CPSATProcess.helper() != nil else{return .failure("CP-SAT 求解组件未安装，未启用其他排图算法。")}
        guard request.technicalWaitLimit>=0,request.maximumAdjustedTrains.map({$0>=0}) ?? true,
              Set(request.document.trains.map(\.id)).count==request.document.trains.count,
              !request.document.trains.contains(where:{$0.number==request.number}) else{return .failure("排图参数或列车身份无效。")}
        var rail=ForbidPolicy.filtering(request.rail,request.forbidSelection)
        let rule=rail.headwayRules ?? .legacyDiagnostic;rail.headwayRules=rule
        var document=ForbidPolicy.filtering(request.document,railwayID:rail.id,selection:request.forbidSelection)
        guard let ri=document.railways.firstIndex(where:{$0.id==rail.id}),let period=TrainTimeCalculations.periodSeconds(document.options.periodHours),period<=259200,rule.valid,ForbidPolicy.index(on:rail,period:period) != nil else{return .failure("线路、运行周期或所选天窗无效，未排图。")}
        document.railways[ri]=rail
        do {
            let resolved=try RulerDirectScheduler.resolve(railway:rail,ruler:request.ruler,origin:request.origin,destination:request.destination)
            let planned=try RulerDirectScheduler.generate(resolved,departure:request.clock,dwell:request.durations,periodHours:document.options.periodHours)
            let proposed=Train(number:request.number,category:request.category,origin:request.origin,destination:request.destination,color:.accentColor,stops:planned)
            var occupied=document;occupied.trains.append(proposed);let bindings=TrainRailwayBinding.bind(document:occupied)
            guard ExistingTrainAdjustmentAdvice.covered(occupied,[proposed.id],bindings) else {
                return .failure("有列车可能占用本线区间，但径路或车站绑定不完整。请核查后重新排图。")
            }
            let cap=request.maximumAdjustedTrains ?? document.trains.count
            let trace=ProcessInfo.processInfo.environment["QETRC_CPSAT_TRACE"]=="1"
            let rank=cap==0 ? []:ranked(document:document,rail:rail,proposed:proposed,bindings:bindings,request:request,timer:timer)
            // Time-limited, gradually expanded neighborhoods; user edit cap
            // remains a hard cardinality constraint, not a pool-size promise.
            let long=resolved.path.count>30 && rail.stations.contains{$0.prevSingle==true}
            let maxPool=min(rank.count,max(32,min(cap,64)))
            let sizes=cap==0 || rank.isEmpty ? [0]:Array(Set([min(maxPool,max(8,min(cap,16))),min(maxPool,16),maxPool])).sorted()

            // Stable decision identity across domains, independent of auxiliary variables.
            var audited = Set<[Int64]>()
            var best:Candidate?,messages=[String](),scopes=[(pool:[Int],limit:Int64,span:Int64?)]()
            if sizes==[0] {scopes=[([],0,nil)]}
            else {
                // Preserve the fixed-earliest candidate domain inside a
                // wider user window. Distinct windows can rank different
                // conflict peers; a bounded pool must not erase this useful
                // feasible subset. This remains CP-SAT, not a greedy seed.
                if request.rangeMode,cap>0 {
                    let earliestRank=ranked(document:document,rail:rail,proposed:proposed,bindings:bindings,request:request,timer:timer,probeOffsets:[0])
                    let earliestPool=Array(earliestRank.prefix(maxPool))
                    if !earliestPool.isEmpty {scopes.append((earliestPool,long ? 7200:600,0))}
                }
                let searchSizes=long && request.rangeMode ? [sizes.last!]:sizes
                for count in searchSizes {scopes.append((Array(rank.prefix(count)),long ? 7200:600,nil))}
                if let count=sizes.last {scopes.append((Array(rank.prefix(count)),long ? 14400:3600,nil))}
            }
            let expanded=long && rank.count>maxPool && cap>0
            let withStops=cap>0 && request.technicalWaitLimit>0 && !rank.isEmpty
            var searches=scopes.map{($0.pool,$0.limit,$0.span,false)}
            if withStops {
                for size in Set([min(8,rank.count),maxPool]).sorted() {
                    searches.append((Array(rank.prefix(size)),long ? 7200:3600,nil,true))
                }
            }
            if expanded {
                // Prefer an all-train search including possible meets over
                // repeatedly exhausting the deadline on shift-only plans.
                searches.append((rank,14400,nil,false))
                if withStops { searches.append((rank,5400,nil,true)) }
            }
            // The last domain gets the remaining budget. Capture a first
            // incumbent separately before optimizing it in the same domain.
            if let last=searches.last { searches.append(last) }
            for (index,search) in searches.enumerated() {
                let (pool,limit,spanOverride,offerStops) = search
                let final = index == searches.count-1
                let firstOnly = index == searches.count-2
                if firstOnly && best != nil {continue}
                let count=pool.count
                if Task.isCancelled{return .cancelled};if timer.remaining()==0 {messages.append(request.progress?.shouldStop == true ? "已停止搜索":"搜索预算结束");break}
                if trace {print("CPSAT_SCOPE",count,limit,spanOverride as Any,pool.map{document.trains[$0].number})}
                let scope="候选既有车 \(count) 趟，单段偏移 ±\(limit) 秒"+(spanOverride==0 ? "，范围最早时刻探测":"")+(offerStops ? "，允许按所选标尺新增既有车技术停车":"")
                do {
                    let built=try build(document:document,rail:rail,request:request,proposed:proposed,resolved:resolved,bindings:bindings,pool:pool,shiftLimit:limit,upper:best?.objective,timer:timer,spanOverride:spanOverride,offerStops:offerStops)
                    if trace {print("HALTS",built.old.values.reduce(0){$0+$1.halts.count})}
                    var solverModel=built.model
                    // Native independent audit is the final authority. If a
                    // candidate disagrees, exclude that precise decision vector
                    // and permit one bounded CP-SAT retry, never a greedy fallback.
                    for attempt in 0..<2 {
                        let remain=timer.remaining()
                        guard remain>0 else{break}
                        let branch = searchSlice(remaining:remain,constraints:solverModel.constraints.count,
                                                expanded:expanded && count>maxPool,hasPlan:best != nil)
                        // Leave the broadest technical-stop search a chance.
                        let preliminary = expanded && withStops && count>maxPool ? min(branch,15) : branch
                        let slice = final || firstOnly ? remain : preliminary
                        guard slice>0 else {break}
                        func audit(_ response:CPSATProcess.Response) -> Bool {
                            guard !Task.isCancelled, timer.remaining()>0, solverModel.accepts(response.values) else{return false}
                            let raw = Array(response.values.prefix(built.model.variables.count))
                            let values=raw.compactMap(Int64.init)
                            guard values.count==raw.count, let departure=value(built.start,values) else{return false}
                            var key=[departure]
                            for j in built.waits.keys.sorted() {
                                guard let seconds=value(built.waits[j]!,values) else{return false}
                                if seconds != 0 {key += [Int64(j),seconds]}
                            }
                            key.append(-1)
                            for i in built.old.keys.sorted() {
                                let old=built.old[i]!
                                let shifts=old.offsets.compactMap{value($0,values)}
                                guard shifts.count==old.offsets.count else{return false}
                                if shifts.contains(where:{$0 != 0}) {
                                    key += [Int64(i)] + shifts + old.halts.keys.sorted().map{values[old.halts[$0]!.flag]}
                                }
                            }
                            if audited.contains(key) {return true}
                            let original=CPSATProcess.Response(status:response.status,objective:response.objective,best_bound:response.best_bound,wall_seconds:response.wall_seconds,values:raw,detail:response.detail)
                            guard let candidate=verified(built,response:original,request:request,document:document,rail:rail,proposed:proposed,resolved:resolved,bindings:bindings,scope:scope),
                                  !Task.isCancelled, timer.remaining()>0 else{return false}
                            audited.insert(key)
                            if best.map({candidate.order < $0.order}) ?? true {
                                best=candidate
                                timer.verified(candidate.objective,constraints:solverModel.constraints.count)
                            }
                            request.progress?.recordVerified()
                            if trace {print("CP_VERIFIED",began.duration(to:.now),"adjustment",candidate.objective)}
                            return true
                        }
                        let response=try CPSATProcess.solve(solverModel,seconds:slice,budget:timer,firstOnly:firstOnly,expired:{timer.remaining()==0}) { partial in
                            _ = audit(partial)
                        }
                        if Task.isCancelled {return .cancelled}
                        guard timer.remaining()>0 else {break}
                        if trace {print("CP_BUDGET",slice,"first",response.first_seconds ?? -1,
                                        "initialWeighted",response.first_objective ?? -1,"stop",response.stop_reason ?? "-")}
                        messages.append("\(scope)：\(response.status)")
                        if trace {print("CPSAT_SOLVER", response.status, response.objective ?? -1, response.best_bound ?? -1, response.wall_seconds ?? -1, "constraints",solverModel.constraints.count)}
                        guard response.status=="OPTIMAL" || response.status=="FEASIBLE" else{if let detail=response.detail,!detail.isEmpty {messages.append(String(detail.prefix(300)))};break}
                        // Retry model contains extra no-good selector variables,
                        // but all original decision variable indices are stable.
                        guard solverModel.accepts(response.values) else{throw Fault.invalid}
                        let prefix=Array(response.values.prefix(built.model.variables.count))
                        if audit(response) {break}
                        messages.append("候选未通过独立原生复核")
                        guard attempt==0,prefix.count==built.model.variables.count else{break}
                        var seen=Set<Int>()
                        let decisions=([built.start]+Array(built.waits.values)+built.old.values.flatMap(\.offsets))
                            .filter { $0.vars.keys.first.map { seen.insert($0).inserted } ?? false }
                        let vals=prefix.compactMap(Int64.init);guard vals.count==prefix.count else{break}
                        var flags=[Int]()
                        for variable in decisions {guard let current=value(variable,vals) else{continue}
                            if current>variable.low {let b=solverModel.boolean("nogood_lower");solverModel.bound(variable,high:current-1,enforce:[b]);flags.append(b)}
                            if current<variable.high {let b=solverModel.boolean("nogood_upper");solverModel.bound(variable,low:current+1,enforce:[b]);flags.append(b)}
                        }
                        solverModel.append(["bool_or":["literals":flags]],[])
                    }
                    // Only zero is certified across every pool and offset domain.
                    if let best, PaintSearchBudget.reachedGap(cost:best.objective,globalLowerBound:0) {break}
                    if firstOnly && (best == nil || best?.solver=="OPTIMAL") {break}
                } catch {if Task.isCancelled{return .cancelled};if request.progress?.shouldStop == true {break};messages.append("\(scope)：\(error.localizedDescription)")}
            }
            if Task.isCancelled{return .cancelled}
            guard let best else {
                let reason = request.progress?.shouldStop == true ? "已停止搜索" : timer.remaining()==0 || messages.contains(where:{$0.hasSuffix("UNKNOWN")}) ? "达到时限或搜索中断" : "限定搜索未取得方案"
                return .failure("暂无结果（\(reason)）。CP-SAT 未找到通过原生复核的可行运行线。技术停车预算 \(TechnicalWaitBudget.display(request.technicalWaitLimit))，最多调整既有车 \(request.maximumAdjustedTrains.map(String.init) ?? "不限") 趟。未修改运行图；该模型仅搜索部分停车组合、候选列车及单段偏移有限。限域不可行或超时均不等于全局无解。\n"+messages.joined(separator:"\n"))
            }
            let train=best.train
            let elapsed=train.stops.first?.departureTime.clock.flatMap{a in train.stops.last?.arrivalTime.clock.flatMap{b in a.forwardWithinPeriod(to:b,periodHours:document.options.periodHours)?.seconds}} ?? 0
            let quality=best.objective==0 ? "总调整量0秒（全局下界已达到）":best.solver=="OPTIMAL" ? "当前限定候选域的最优解":"时限内可行解，未证明最优"
            let advice="CP-SAT：\(quality)。\n\(best.scope)；新车技术停车 \(TechnicalWaitBudget.display(best.wait))，既有车新增技术停车 \(TechnicalWaitBudget.display(best.plan?.extraWait ?? 0))，既有车 \(best.plan?.affectedCount ?? 0) 趟，总代价 \(best.objective) 秒。既有车新增技术停车按所选标尺计入起停附加。所有受影响运行线已独立原生全检，未修改运行图。\n"+messages.joined(separator:"\n")
            let changes=RulerDepartureAdvice.dwellChanges(planned:planned,actual:train.stops,periodHours:document.options.periodHours)
            return .preview(.init(train:train,docID:request.documentID,revision:request.revision,same:0,opposite:0,pending:0,skipped:best.skipped,truncated:best.truncated,duration:elapsed,departureShift:best.shift,adjustment:best.plan,priority:.joint,newTrainChanges:changes,advice:advice,headwayMessage:"原生独立复核：最小车站间隔、最小追踪间隔、站点权限与所选天窗均无新增冲突",technicalWaitSeconds:best.wait,newTrainAdjustmentCost:best.newCost,maximumAdjustedTrains:request.maximumAdjustedTrains,forbidRailwayID:rail.id,forbidSelection:request.forbidSelection))
        }catch {return .failure("CP-SAT 排图未完成：\(error)")}
    }
}

extension CPSATPaintPlanner {
    /// The solver API only returns verified candidates. The sheet can additionally
    /// display a read-only timetable when both adjustment permissions are zero.
    static func preview(_ request:RulerPaintPlanner.Request) -> RulerPaintPlanner.Outcome {
        guard request.maximumAdjustedTrains == 0, request.technicalWaitLimit == 0 else {
            return compute(request)
        }
        if Task.isCancelled {return .cancelled}
        if request.rangeMode {
            let result = compute(request)
            guard case .failure = result else {return result}
        }
        if Task.isCancelled {return .cancelled}
        var doc = ForbidPolicy.filtering(request.document,railwayID:request.rail.id,selection:request.forbidSelection)
        let rail = ForbidPolicy.filtering(request.rail,request.forbidSelection)
        guard let index = doc.railways.firstIndex(where:{$0.id == rail.id}),
              Set(doc.trains.map(\.id)).count == doc.trains.count,
              !doc.trains.contains(where:{$0.number == request.number}),
              (rail.headwayRules ?? .legacyDiagnostic).valid else {return .failure("排图参数或列车身份无效。")}
        doc.railways[index] = rail
        do {
            let rows = try RulerDirectScheduler.generate(railway:rail,ruler:request.ruler,
                origin:request.origin,destination:request.destination,departure:request.clock,
                dwell:request.durations,periodHours:doc.options.periodHours)
            guard let end = rows.last?.arrivalTime.clock,
                  let elapsed = request.clock.forwardWithinPeriod(to:end,periodHours:doc.options.periodHours)?.seconds
            else {return .failure("标尺时刻无法展开。")}
            let train = Train(number:request.number,category:request.category,origin:request.origin,
                              destination:request.destination,color:.accentColor,stops:rows)
            doc.trains.append(train)
            let bindings = TrainRailwayBinding.bind(document:doc)
            var warnings = [String]()
            if request.rangeMode {
                warnings.append("范围内未取得已复核方案，仅展示最早指定时刻，不代表全局无解。")
            }
            let runs = bindings.trains[train.id]?.runs ?? []
            if !runs.contains(where:{$0.railwayID == rail.id && $0.stops.count == rows.count}) {
                warnings.append("绑定待核：新车未完整绑定至所选线路。")
            }
            let report = RunningLineInput(doc,bindings:bindings).analyze(focusingIDs:[train.id])
            let clear = ExistingTrainAdjustmentAdvice.clear(doc,[train.id],bindings:bindings,report:report) {
                warnings.append($0)
            }
            if Task.isCancelled {return .cancelled}
            if !clear && warnings.isEmpty {warnings.append("未通过独立复核。")}
            if warnings.isEmpty {request.progress?.recordVerified()}
            return .preview(.init(train:train,docID:request.documentID,revision:request.revision,
                same:report.sameDirection,opposite:report.opposing,pending:report.uncertain,
                skipped:report.skipped+report.unbound,truncated:false,duration:elapsed,departureShift:0,
                adjustment:nil,priority:.joint,newTrainChanges:[],advice:"按指定时刻直接使用标尺，未调整既有车。",
                headwayMessage:warnings.isEmpty ? "独立约束复核通过。" : "未通过约束复核。",
                maximumAdjustedTrains:0,forbidRailwayID:rail.id,forbidSelection:request.forbidSelection,
                reviewWarnings:warnings))
        } catch {return .failure("标尺生成失败：\(error)")}
    }
}
