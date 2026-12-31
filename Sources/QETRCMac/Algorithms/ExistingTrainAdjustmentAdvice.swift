import Foundation

/// Suggestions only: try shifting existing scheduled events in either direction,
/// with all affected prior or subsequent events moved coherently. Neither the
/// caller's document nor an existing train is mutated. A suggestion needs a
/// full independent recheck of both affected trains.
enum ExistingTrainAdjustmentAdvice {
    struct ExtraStop: Equatable {
        let start,stop:Int64
    }

    // A through row can become a technical stop only if both adjacent
    // directed legs have known allowances on a single unambiguous run.
    struct LegKey:Hashable {let from,to:Int}
    static func eligibleStops(_ train:Train,_ binding:TrainBindingResult?,_ rail:Railway,_ ruler:Ruler,cache:inout [LegKey:RulerInterval?])->[Int:ExtraStop] {
        guard let runs=binding?.runs, runs.count==1,let run=runs.first,
              run.railwayID==rail.id,run.stops.count>=3 else{return [:]}
        func leg(_ from:Int,_ to:Int)->RulerInterval? {
            let key=LegKey(from:from,to:to)
            if let stored=cache[key] {return stored}
            let node=AlgorithmRulerLookup.node(in:ruler,railway:rail,from:from,to:to)
            cache[key] = .some(node)
            return node
        }
        var result=[Int:ExtraStop]()
        for k in 1..<(run.stops.count-1) {
            let a=run.stops[k-1],b=run.stops[k],c=run.stops[k+1],j=b.timetableIndex
            guard j>0,j+1<train.stops.count,a.timetableIndex==j-1,c.timetableIndex==j+1,
                  rail.stations.indices.contains(b.stationIndex),
                  !train.stops[j].business,let time=train.stops[j].arrivalTime.clock,
                  time==train.stops[j].departureTime.clock else{continue}
            let station=rail.stations[b.stationIndex]
            guard station.allowsMeeting || station.allowsOvertaking,
                  let first=leg(a.stationIndex,b.stationIndex),
                  let next=leg(b.stationIndex,c.stationIndex),
                  first.runtime>0,next.runtime>0,(0..<259200).contains(first.stopAllowance),
                  (0..<259200).contains(next.startAllowance) else{continue}
            result[j]=ExtraStop(start:Int64(next.startAllowance),stop:Int64(first.stopAllowance))
        }
        return result
    }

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
        var extraStops:[Int:ExtraStop]=[:]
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
                    if let extra=extraStops[i] {
                        parts.append("\(originalStops[i].station) 新增技术停车 \(dwell-extra.start-extra.stop) 秒，起停附加 \(extra.start)+\(extra.stop) 秒")
                        continue
                    }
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
        struct StopContext:Equatable {
            let railwayID:UUID
            let intervals:[RulerInterval]
            let different:Bool
            let remaining:Int64
        }
        var stopContext:StopContext?=nil
        var extraCount:Int {adjustments.reduce(0){$0+$1.extraStops.count}}
        var extraWait:Int64 {
            var seconds:Int64=0
            for item in adjustments {
                guard let offsets=item.jointOffsets else{continue}
                for (j,extra) in item.extraStops where j>0 && j<offsets.count {
                    seconds+=offsets[j]-offsets[j-1]-extra.start-extra.stop
                }
            }
            return seconds
        }
        var totalWait:Int64 { adjustments.reduce(0){sum,item in
            sum+item.adjustmentCost
        } }
        var affectedCount:Int { Set(adjustments.map(\.trainID)).count }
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
        var peers=Set<UUID>()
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
              Set(document.trains.map(\.id)).count==document.trains.count,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var occupied=document;occupied.trains.append(proposed)
        // All candidates preserve train identity, station order and assigned paths.
        // Bind topology once; only event times need recalculation.
        let bindings=precomputedBindings ?? TrainRailwayBinding.bind(document:occupied)
        guard ForbidPolicy.permits(document:occupied,train:proposed,bindings:bindings) else{return nil}
        let trainIndex=Dictionary(uniqueKeysWithValues:occupied.trains.indices.map{(occupied.trains[$0].id,$0)})
        let depthLimit=min(maxAffected ?? document.trains.count,document.trains.count,maxTrials)
        guard depthLimit>0 else{return nil}
        let initialState=SearchState(document:occupied,adjustments:[])
        var tried=0
        var bestPlan:Plan?
        var seen=Set<String>()
        let policyBases=StationOperationPolicy.stationBases(document)
        func measure(_ state:SearchState)->(Int,[UUID:Blocker],GreedyEventAxis?) {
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
                    b.stations.formUnion([row.from,row.to]);b.peers.insert(focus.id)
                    b.minimumDelay=max(b.minimumDelay,delay);b.minimumAdvance=max(b.minimumAdvance,advance);blockers[other]=b
                }
                for row in report.details where row.firstID==focus.id || row.secondID==focus.id {
                    let other=row.firstID==focus.id ? row.secondID:row.firstID
                    guard !affected.contains(other) else{continue}
                    var b=blockers[other] ?? Blocker()
                    b.stations.formUnion([row.from,row.to]);b.peers.insert(focus.id);blockers[other]=b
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
                    let gaps=(headways[rail.id] ?? []).filter{$0.firstTrainID==focus.id || $0.secondTrainID==focus.id}
                    score += gaps.count
                    for item in gaps {
                        let otherFirst=item.secondTrainID==focus.id
                        guard let other=otherFirst ? item.firstTrainID:item.secondTrainID,
                              !affected.contains(other) else{continue}
                        var b=blockers[other] ?? Blocker()
                        let gap=item.gapSeconds,required=item.requiredGapSeconds
                        b.stations.insert(item.location);b.peers.insert(focus.id)
                        b.minimumDelay=max(b.minimumDelay,max(1,otherFirst ? required+gap:required-gap))
                        b.minimumAdvance=max(b.minimumAdvance,max(1,otherFirst ? required-gap:required+gap))
                        blockers[other]=b
                    }
                    if StationOperationPolicy.hasRestrictions(rail) {
                        let checked=StationOperationPolicy.boundEvaluation(axis:axis,railway:rail,train:focus,binding:bindings.trains[focus.id],knownStationBases:policyBases,periodHours:state.document.options.periodHours)
                        let policy=checked.blockers
                        score += checked.messages.count
                        let period=TrainTimeCalculations.periodSeconds(state.document.options.periodHours) ?? 86400
                        let required=(rail.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds
                        func signed(_ value:Int64)->Int64 {
                            var x=value%period
                            if x>period/2 {x-=period}
                            if x < -period/2 {x+=period}
                            return x
                        }
                        for (id,stations) in policy where !affected.contains(id) {
                            var b=blockers[id] ?? Blocker();b.stations.formUnion(stations);b.peers.insert(focus.id)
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
            return (score,blockers,axes[railway.id])
        }
        func adjusted(_ train:Train,position:Int,delta:Int64,forcedPrefix:Int64?=nil)->Suggestion? {
            let hours=document.options.periodHours
            guard train.stops.indices.contains(position),position<train.stops.count-1,(delta != 0 || (forcedPrefix ?? 0) != 0),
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
            else {prefix=min(0,delta+dwell-1)}
            guard let period=TrainTimeCalculations.periodSeconds(hours),
                  (0..<period).contains(dwell+delta-prefix),position==0 || dwell+delta-prefix>0 else{return nil}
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
        let stationBases=Set(document.railways.flatMap{$0.stations.map{$0.name.components(separatedBy:"::")[0]}})
        let directedLegs=[Set(RailwayLeg.chain(railway.stations,down:true)),Set(RailwayLeg.chain(railway.stations,down:false))]
        func projectedPassages(_ source:Train)->[TimetableStop]? {
            guard let binding=bindings.trains[source.id],binding.mode != .ambiguous else{return nil}
            // Only a single known directed run can be safely projected for
            // the exact departure-search mask. Keep raw points in the output.
            let runs=binding.runs.filter{$0.railwayID==railway.id}
            guard runs.count==1,let run=runs.first,(0...1).contains(run.direction),
                  run.stops.first?.timetableIndex==0,run.stops.last?.timetableIndex==source.stops.count-1 else{return nil}
            for (a,b) in zip(run.stops,run.stops.dropFirst()) where b.timetableIndex != a.timetableIndex+1 {
                guard directedLegs[run.direction].contains(.init(from:a.stationIndex,to:b.stationIndex)),
                      SmartRulerDraft.measuredAdjacent(source,a,b,binding:binding,knownStationBases:stationBases,period:document.options.periodHours) else{return nil}
            }
            return run.stops.map{source.stops[$0.timetableIndex]}
        }
        let initialMeasurement=measure(initialState)
        let longSingle=railway.stations.count>30 && railway.stations.contains{$0.prevSingle==true}
        // A fixed eight-layer budget starves long single-track insertions:
        // at least one distinct original train may need adjustment per
        // conflict peer. Spread the same bounded trial budget over the
        // observed blocker frontier plus room for propagated peers.
        let preferredLayers=longSingle ? max(8,initialMeasurement.1.count+8):8
        let layers=max(1,min(preferredLayers,depthLimit,maxTrials))
        let activeBeamWidth=longSingle ? min(beamWidth,max(2,maxTrials/layers/2)):beamWidth
        var beam=[(state:initialState,score:initialMeasurement.0,blockers:initialMeasurement.1,axis:initialMeasurement.2)]
        for depth in 0..<depthLimit {
            if Task.isCancelled {return nil}
            // Spend a bounded amount per layer rather than imposing a limit
            // on the number of affected trains. Sparse searches can continue
            // to later depths until the shared trial budget is exhausted.
            let layerLimit=depth==depthLimit-1 ? maxTrials:min(maxTrials,tried+max(1,maxTrials/layers))
            var next:[(state:SearchState,score:Int,blockers:[UUID:Blocker],axis:GreedyEventAxis?)]=[]
            for (stateIndex,measured) in beam.enumerated() {
                let state=measured.state
                let stateLimit=min(layerLimit,tried+max(1,(layerLimit-tried)/max(1,beam.count-stateIndex)))
                if Task.isCancelled {return nil}
                let blockers=measured.blockers
                let ranked=blockers.keys.sorted{(min(blockers[$0]!.minimumDelay,blockers[$0]!.minimumAdvance),trainIndex[$0]!)<(min(blockers[$1]!.minimumDelay,blockers[$1]!.minimumAdvance),trainIndex[$1]!)}
                var candidates:[Suggestion]=[]
                var exactWhole:[Suggestion]=[]
                var overtakingWaits:[Suggestion]=[]
                var joint:[Suggestion]=[]
                // Keep a wider blocker frontier on long single-track runs.
                // Audited trial budget remains the hard global bound.
                let hasSingle=railway.stations.contains{$0.prevSingle==true}
                let frontier=hasSingle ? max(5,beamWidth*2):5
                let focusIDs=Set(state.adjustments.map(\.trainID)+[proposed.id])
                let focus=state.document.trains.filter{focusIDs.contains($0.id)}
                let available=stateLimit-tried
                for id in ranked.prefix(longSingle ? min(frontier,max(1,available)):frontier) {
                    guard let b=blockers[id],let source=trainIndex[id].map({state.document.trains[$0]}),
                          source.stops.contains(where:{b.stations.contains($0.station)}) else{continue}
                    // A whole-train move can be farther from the original time
                    // than the local dwell/shift heuristic. Search all allowed
                    // seconds using the exact event-axis mask before ranking
                    // the sampled timing actions. Audit the complete plan below.
                    if (depth==0 || hasSingle), let rule=railway.headwayRules, !Task.isCancelled,
                       let projected=projectedPassages(source) {
                        var without=state.document
                        without.trains.removeAll(where:{$0.id==source.id})
                        let slots:RulerDepartureAdvice.Result?
                        if !longSingle && depth==0 && projected.count==source.stops.count {
                            slots=RulerDepartureAdvice.verifiedSuggestion(document:without,railway:railway,proposed:source,
                                rule:rule,windowSeconds:Int(min(maxWait,Int64(Int.max))),bindings:bindings,cachedAxis:measured.axis?.excludingTrain(source.id))
                        } else {
                            slots=RulerDepartureAdvice.suggest(document:without,railway:railway,table:projected,
                                gapSeconds:rule.trackingSeconds,headwayRules:rule,windowSeconds:Int(min(maxWait,Int64(Int.max))),bindings:bindings,cachedAxis:measured.axis?.excludingTrain(source.id))
                        }
                        if let slots {
                            for delta in [slots.before,slots.after].compactMap({$0}) {
                                if let candidate=adjusted(source,position:0,delta:delta) {exactWhole.append(candidate)}
                            }
                        }
                    }
                    // Resolve both overtake and opposing single-track meet
                    // against the actual conflict peer, including already
                    // shifted trains. Only existing observed halts may extend.
                    if let rule=railway.headwayRules,
                       let period=TrainTimeCalculations.periodSeconds(document.options.periodHours) {
                        func signed(_ t:Int64)->Int64 {var x=t%period;if x>period/2{x-=period};if x < -period/2{x+=period};return x}
                        func direction(_ train:Train)->Int? {
                            let runs=bindings.trains[train.id]?.runs.filter{$0.railwayID==railway.id} ?? []
                            guard let first=runs.first?.direction,(0...1).contains(first),runs.allSatisfy({$0.direction==first}) else{return nil}
                            return first
                        }
                        if let sourceDirection=direction(source) {
                            for peer in state.document.trains where b.peers.contains(peer.id) {
                                guard let peerDirection=direction(peer) else{continue}
                                let opposing=sourceDirection != peerDirection
                                let gap=opposing ? rule.stationClearanceSeconds:max(rule.trackingSeconds,rule.stationClearanceSeconds)
                                let peerStops=Dictionary(peer.stops.map{($0.station,$0)},uniquingKeysWith:{a,_ in a})
                                for i in source.stops.indices.dropFirst().dropLast() where source.stops[i].hasStop {
                                    let stop=source.stops[i]
                                    guard let idx=TrainRailwayBinding.stationIndex(named:stop.station,on:railway),
                                          opposing ? railway.stations[idx].allowsMeeting:railway.stations[idx].allowsOvertaking,
                                          !opposing || ((railway.stations[idx].prevSingle==true) || (idx+1<railway.stations.count && railway.stations[idx+1].prevSingle==true)),
                                          stop.note != "推定",
                                          let fast=peerStops[stop.station],fast.note != "推定",
                                          let a=stop.arrivalTime.seconds,let d=stop.departureTime.seconds,
                                          let fa=fast.arrivalTime.seconds,let fd=fast.departureTime.seconds else{continue}
                                    // Opposing trains must vacate each shared
                                    // approach before the other enters it.
                                    let delay=max(0,signed((opposing ? fa:fd)-d)+gap)
                                    let advance=min(0,signed((opposing ? fd:fa)-a)-gap)
                                    guard delay>0 || advance<0,delay<=maxWait,advance >= -maxWait else{continue}
                                    if let item=adjusted(source,position:i,delta:delay,forcedPrefix:advance) {
                                        overtakingWaits.append(item)
                                    }
                                }
                            }
                        }
                    }
                    // Solve the origin shift and all booked dwell changes on the
                    // same path, against the new train and already adjusted trains.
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
                    // A whole advance is identical at every booked halt.
                    // Construct it once, at the origin.
                    for station in positions+[0] {
                        for delta in positive {
                            if let item=adjusted(source,position:station,delta:delta) {candidates.append(item)}
                        }
                        for magnitude in negative {
                            if let item=adjusted(source,position:station,delta:-magnitude) {candidates.append(item)}
                        }
                    }
                }
                candidates.sort{(abs($0.waitSeconds),abs($0.prefixShiftSeconds),$0.train,$0.station)<(abs($1.waitSeconds),abs($1.prefixShiftSeconds),$1.train,$1.station)}
                exactWhole.sort{(abs($0.waitSeconds),$0.train)<(abs($1.waitSeconds),$1.train)}
                // Reserve actual verified full-shift candidates a place in the
                // bounded action list; small sampled deltas must not crowd out
                // a feasible origin move (e.g. shifting a following local train).
                overtakingWaits.sort{($0.adjustmentCost,$0.train,$0.station)<($1.adjustmentCost,$1.train,$1.station)}
                let exact=Array(exactWhole.prefix(max(1,beamWidth)))
                let waitPool=overtakingWaits.filter{!exact.contains($0)}
                var usedWaitTrains=Set<UUID>()
                let diverseWaits=hasSingle ? waitPool.filter{usedWaitTrains.insert($0.trainID).inserted}:waitPool
                let waits=Array((diverseWaits+waitPool.filter{!diverseWaits.contains($0)}).prefix(max(1,beamWidth)))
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
                    guard let i=trainIndex[item.trainID] else{continue}
                    trial.trains[i].stops=item.adjustedStops
                    tried+=1
                    guard ForbidPolicy.permits(document:trial,train:trial.trains[i],bindings:bindings) else{continue}
                    let candidate=SearchState(document:trial,adjustments:all)
                    let affected=Set(all.map(\.trainID)+[proposed.id])
                    let (score,remaining,axis)=measure(candidate)
                    if score==0 && clear(trial,affected,bindings:bindings) {
                        if bestPlan.map({Plan.preferred(plan,$0)}) ?? true {bestPlan=plan}
                    } else if !remaining.isEmpty && plan.affectedCount<depthLimit {
                        next.append((state:candidate,score:score,blockers:remaining,axis:axis))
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
            beam=Array(rankedNext.prefix(activeBeamWidth))
        }
        return bestPlan
    }

    /// Adopt the whole proposal atomically, after rechecking both trains on
    /// the actual current document. Never apply a stale or partial adjustment.
    static func applying(_ suggestion:Suggestion,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        applying(Plan(adjustments:[suggestion]),proposed:proposed,to:document)
    }

    static func applying(_ plan:Plan,proposed:Train,to document:DiagramDocument)->DiagramDocument? {
        guard Set(plan.adjustments.map(\.trainID)).count==plan.adjustments.count,
              Set(document.trains.map(\.id)).count==document.trains.count,
              !document.trains.contains(where:{$0.id==proposed.id || $0.number==proposed.number}) else{return nil}
        var trial=document
        var cache=[LegKey:RulerInterval?]()
        var remaining=plan.stopContext?.remaining ?? 0
        let originalGraph=plan.stopContext.map{_ in TrainRailwayBinding.bind(document:document)}
        for suggestion in plan.adjustments {
            guard let index=trial.trains.firstIndex(where:{$0.id==suggestion.trainID && $0.number==suggestion.train}),
                  trial.trains[index].stops==suggestion.originalStops,
                  suggestion.originalStops.count==suggestion.adjustedStops.count else{return nil}
            let before=suggestion.originalStops, after=suggestion.adjustedStops
            let hours=document.options.periodHours
            if !suggestion.extraStops.isEmpty {
                guard let context=plan.stopContext, let rail=document.railways.first(where:{$0.id==context.railwayID}) else{return nil}
                let ruler=Ruler(name:"",intervals:context.intervals,different:context.different)
                let eligible=eligibleStops(trial.trains[index],originalGraph?.trains[suggestion.trainID],rail,ruler,cache:&cache)
                guard suggestion.extraStops.allSatisfy({eligible[$0.key]==$0.value}) else{return nil}
            }
            guard TrainTimeCalculations.expand(after,periodHours:hours) != nil else{return nil}
            for j in before.indices {
                var expected=before[j]
                expected.arrivalTime=after[j].arrivalTime
                expected.departureTime=after[j].departureTime
                guard expected==after[j],let a=before[j].arrivalTime.clock,let d=before[j].departureTime.clock,
                      let b=after[j].arrivalTime.clock,let e=after[j].departureTime.clock,
                      let prior=a.forwardWithinPeriod(to:d,periodHours:hours)?.seconds,
                      let next=b.forwardWithinPeriod(to:e,periodHours:hours)?.seconds,
                      prior==0 && suggestion.extraStops[j]==nil ? next==0 : next>0,
                      !protects(before[j],trial.trains[index],document) || next>=prior else{return nil}
                if suggestion.extraStops[j] != nil {
                    guard next<=remaining else{return nil}
                    remaining-=next
                }
                if j>0 {
                    let extra=(suggestion.extraStops[j-1]?.start ?? 0)+(suggestion.extraStops[j]?.stop ?? 0)
                    guard let x=before[j-1].departureTime.clock,let y=after[j-1].departureTime.clock,
                        let original=x.forwardWithinPeriod(to:a,periodHours:hours)?.seconds,original+extra==y.forwardWithinPeriod(to:b,periodHours:hours)?.seconds else{return nil}
                }
            }
            trial.trains[index].stops=after
        }
        trial.trains.append(proposed)
        let affected=Set(plan.adjustments.map(\.trainID)+[proposed.id])
        let bindings=TrainRailwayBinding.bind(document:trial)
        guard clear(trial,affected,bindings:bindings) else{return nil}
        return trial
    }

    static func protects(_ stop:TimetableStop,_ train:Train,_ doc:DiagramDocument)->Bool {
        let passenger=train.letterPassengerOverride ?? (train.passenger==2 || (train.passenger==1 &&
            (doc.typeRules.first{$0.category==train.category}?.passenger ?? true)))
        guard !stop.business, passenger, let source=train.preservedPayload["timetable"] as? [[String:Any]] else{return stop.business}
        // Qt omits false. Only an unambiguous explicit flag can rule out
        // commercial dwell on an imported passenger service.
        let matches=source.filter{$0["zhanming"] as? String == stop.station}
        return matches.count != 1 || matches.first?["business"] as? Bool != false
    }

    static func covered(_ doc:DiagramDocument,_ affected:Set<UUID>,_ graph:DocumentBindingResult,warning:((String)->Void)?=nil)->Bool {
        var complete = true
        let touched=Set(affected.flatMap{graph.trains[$0]?.runs.map(\.railwayID) ?? []})
        for rail in doc.railways where touched.contains(rail.id) {
            let names=Set(rail.stations.map{$0.name.components(separatedBy:"::")[0]})
            for train in doc.trains where train.stops.count>1 {
                let runs=graph.trains[train.id]?.runs ?? []
                let indices=train.stops.indices.filter{names.contains(train.stops[$0].station.components(separatedBy:"::")[0])}
                for (i,j) in zip(indices,indices.dropFirst()) {
                    guard runs.contains(where:{run in
                        run.stops.contains{$0.timetableIndex==i} && run.stops.contains{$0.timetableIndex==j}
                    }) else {
                        guard let warning else {return false}
                        complete = false
                        warning("绑定待核：\(train.number) · \(rail.name) · \(train.stops[i].station) → \(train.stops[j].station)")
                        continue
                    }
                }
            }
        }
        return complete
    }

    private static func clear(_ doc:DiagramDocument,_ affected:Set<UUID>,bindings:DocumentBindingResult)->Bool {
        let r=RunningLineInput(doc,bindings:bindings).analyze(focusingIDs:affected)
        return clear(doc,affected,bindings:bindings,report:r)
    }

    // Adoption uses the same checks, with no callback and immediate failure.
    static func clear(_ doc:DiagramDocument,_ affected:Set<UUID>,bindings:DocumentBindingResult,
                      report r:RunningLineReport,warning:((String)->Void)?=nil)->Bool {
        guard !Task.isCancelled else {return false}
        var ok = covered(doc,affected,bindings,warning:warning)
        if !ok && warning == nil {return false}
        if r.skipped>0 || !r.validPeriod || r.count>0 || r.bufferViolations>0 || r.uncertain>0 {
            guard let warning else {return false}
            ok = false
            if r.skipped>0 {warning("绑定或时刻待核：有 \(r.skipped) 条记录未能检查。")}
            if !r.validPeriod {warning("运行周期无效。")}
            for d in r.details + r.pending {
                warning("区间：\(d.railway) · \(d.from) → \(d.to) · \(d.first) × \(d.second) · \(d.isOverlap ? "重合" : d.kind.rawValue) \(TrainTimeCalculations.display(d.seconds))")
            }
            for b in r.bufferDetails {
                warning("\(b.opposing ? "最小车站间隔":"最小追踪间隔")：\(b.railway) · \(b.from) → \(b.to) · \(b.first) × \(b.second) · 最小间隔 \(b.gapSeconds) 秒，要求 \(b.trackingSeconds) 秒")
            }
            if r.details.count < r.count || r.pending.count < r.uncertain || r.bufferDetails.count < r.bufferViolations {
                warning("区间明细已截断，交叉 \(r.count)、待核 \(r.uncertain)、追踪不足 \(r.bufferViolations)。")
            }
        }
        var axes=[UUID:GreedyEventAxis]()
        let policyBases=StationOperationPolicy.stationBases(doc)
        for train in doc.trains where affected.contains(train.id) {
            let runs=bindings.trains[train.id]?.runs ?? []
            guard !runs.isEmpty else {warning?("绑定待核：\(train.number) 无有效运行段。");return false}
            if !ForbidPolicy.permits(document:doc,train:train,bindings:bindings,warning:warning) {
                guard warning != nil else {return false}
                ok=false
            }
            for rail in doc.railways where runs.contains(where:{$0.railwayID==rail.id}) {
                let rule=rail.headwayRules ?? .legacyDiagnostic
                if axes[rail.id]==nil {
                    axes[rail.id]=GreedyEventAxis.build(document:doc,railway:rail,excluding:nil,defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings)
                }
                guard let axis=axes[rail.id] else {
                    guard let warning else {return false}
                    warning("车站事件待核：\(rail.name) 事件轴不完整。")
                    ok=false
                    continue
                }
                let gaps=DiagramAnalysis.configuredHeadwayConflicts(axis:axis,railway:rail,focusing:train.id)
                if !gaps.isEmpty {
                    guard let warning else {return false}
                    ok=false
                    for gap in gaps {warning("最小车站间隔：\(rail.name) · \(gap.message)")}
                }
                let messages=StationOperationPolicy.boundEvaluation(axis:axis,railway:rail,train:train,binding:bindings.trains[train.id],knownStationBases:policyBases,periodHours:doc.options.periodHours).messages
                if !messages.isEmpty {
                    guard let warning else {return false}
                    ok=false
                    for message in messages {warning("会让/超越：\(rail.name) · \(message)")}
                }
            }
        }
        return ok && !Task.isCancelled
    }
}
