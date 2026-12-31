import Foundation

/// A bounded joint search over departure, extra (non-business) dwell and
/// changes to existing trains. All new legs are rebuilt from the same ruler,
/// including the actual start/stop additions. No timetable is edited here.
enum TechnicalWaitBudget {
    /// Duration, not a time of day: hours are not limited to the diagram clock.
    static func parse(_ value: String) -> Int64? {
        let parts = value.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let hours = Int64(parts[0]), let minutes = Int64(parts[1]), let seconds = Int64(parts[2]),
              minutes < 60, seconds < 60 else { return nil }
        let (base, overflow) = hours.multipliedReportingOverflow(by: 3600)
        let (total, addOverflow) = base.addingReportingOverflow(minutes * 60 + seconds)
        return overflow || addOverflow ? nil : total
    }
    static func display(_ seconds: Int64) -> String {
        let value = max(0, seconds)
        return String(format: "%02lld:%02lld:%02lld", value / 3600, value / 60 % 60, value % 60)
    }
}

enum JointTechnicalWaitSearch {
    /// Retain inexpensive feasible seeds under smaller admissible budgets.
    /// A larger budget must not discard them just because the larger
    /// predecessor grid exceeds the memory cap. The actual request limit
    /// remains authoritative for construction and the final validation.
    static func seedBudgets(_ limit:Int64)->[Int64] {
        guard limit>0 else{return []}
        return Array(Set([min(limit,1_800),min(limit,3_600),limit])).sorted()
    }
    struct Result {
        let train: Train
        let offset: Int64
        let waits: [String:Int64]
        let newCost: Int64
        let plan: ExistingTrainAdjustmentAdvice.Plan?
        var technicalSeconds: Int64 {waits.values.reduce(0,+)}
        var totalCost: Int64 {newCost + (plan?.totalWait ?? 0)}
        // Equal total adjustment and affected-train count: fewer
        // technical stops is a less disruptive service. Do not invent
        // a new minimum dwell or deprioritize a genuinely cheaper plan.
        var rank: (Int64,Int,Int,Int64,Int64) {(totalCost,plan?.affectedCount ?? 0,waits.count,technicalSeconds,offset)}
    }
    private struct Trial {
        let result: Result
        var score: Int
        let minimumChange: Int64
        let blockerCount: Int
        let hints: [(Int,Int64)]
    }
    static func solve(request: RulerPaintPlanner.Request, document: DiagramDocument, railway: Railway,
                      proposed: Train, bindings: DocumentBindingResult) -> Result? {
        let hours=document.options.periodHours
        guard let period=TrainTimeCalculations.periodSeconds(hours),
              let baseline=proposed.stops.first?.departureTime.clock.flatMap({start in
                  proposed.stops.last?.arrivalTime.clock.flatMap{start.forwardWithinPeriod(to:$0,periodHours:hours)?.seconds}
              }),
              request.technicalWaitLimit>=0,
              Set(document.trains.map(\.id)).count==document.trains.count else{return nil}
        // Only actual train journeys must fit the diagram period, not the user budget.
        let limit=min(request.technicalWaitLimit,max(0,period-baseline-1)), rule=railway.headwayRules ?? .legacyDiagnostic
        guard let windows=ForbidPolicy.index(on:railway,period:period) else{return nil}
        let observed=Set(document.trains.flatMap{$0.stops.filter(\.hasStop).map(\.station)})
        let route=proposed.stops.map(\.station)
        guard Set(route).count==route.count,
              let resolved=try? RulerDirectScheduler.resolve(railway:railway,ruler:request.ruler,origin:request.origin,destination:request.destination),
              resolved.names==route else{return nil}
        let index=Dictionary(uniqueKeysWithValues:route.enumerated().map{($0.element,$0.offset)})
        let allowed=Set(route.indices.dropFirst().dropLast().filter{i in
            let name=route[i]
            guard request.durations[name]==nil,let u=TrainRailwayBinding.stationIndex(named:name,on:railway) else{return false}
            let st=railway.stations[u]
            return (st.allowsMeeting || st.allowsOvertaking) &&
                (st.passenger != false || st.freight != false || observed.contains(name))
        })
        let old=Dictionary(uniqueKeysWithValues:document.trains.map{($0.id,$0)})
        var visited=Set<String>(), all=[Trial](), best:Result?
        func tag(_ offset:Int64,_ waits:[String:Int64])->String {
            String(offset)+":"+waits.keys.sorted().map{$0+"="+String(waits[$0]!)}.joined(separator:";")
        }
        func adopt(_ value:Result) {
            if best == nil || value.rank < best!.rank {best=value}
        }
        func build(_ offset:Int64,_ waits:[String:Int64])->Result? {
            guard offset>=0,offset<=Int64(request.searchLimit),waits.values.reduce(0,+)<=limit,
                  waits.allSatisfy({$0.value>0 && index[$0.key].map(allowed.contains)==true}),
                  let clock=request.clock.shifted(bySeconds:offset,periodHours:hours) else{return nil}
            var dwell=request.durations
            for (name,seconds) in waits {dwell[name]=seconds}
            guard var table=try? RulerDirectScheduler.generate(resolved,departure:clock,dwell:dwell,periodHours:hours),
                  let end=table.last?.arrivalTime.clock,
                  let elapsed=clock.forwardWithinPeriod(to:end,periodHours:hours)?.seconds,elapsed>=baseline else{return nil}
            for i in table.indices where waits[table[i].station] != nil {table[i].business=false}
            var train=proposed;train.stops=table
            return Result(train:train,offset:offset,waits:waits,newCost:elapsed-baseline,plan:nil)
        }
        func measure(_ value:Result)->Trial {
            var doc=document;doc.trains.append(value.train)
            let report=RunningLineInput(doc,bindings:bindings).analyze(focusing:value.train.id)
            let gaps=DiagramAnalysis.configuredHeadwayConflicts(in:doc,railway:railway,focusing:value.train.id,bindings:bindings)
            let policy=StationOperationPolicy.violations(document:doc,railway:railway,table:value.train.stops,excluding:value.train.id)
            var score=report.count+report.bufferViolations+report.uncertain+(gaps?.count ?? 1000)+policy.count+(report.validPeriod ? 0:1000)
            var hints=[(Int,Int64)]()
            func hint(_ a:String,_ b:String,_ peer:Train?,_ deficiency:Int64) {
                guard let i=index[a] ?? index[b] else{return}
                let j=index[b] ?? i
                let at=min(i,j)
                let now=value.train.stops[at].departureTime.seconds ?? 0
                let current=route[at]
                var delta=max(1,deficiency)
                if let peer,let event=peer.stops.first(where:{$0.station==current}),
                   let leave=event.departureTime.seconds {
                    var diff=(leave-now+period)%period
                    if diff>period/2 {diff-=period}
                    if diff>=0 {delta=max(delta,diff+rule.stationClearanceSeconds)}
                }
                // For an interval wait at its origin can let an oncoming
                // movement clear. A station arrival constraint also needs a
                // preceding permitted stop, not just a delayed departure.
                for k in [at,at-1,at-2] where allowed.contains(k) {
                    hints.append((k,delta))
                }
            }
            for r in report.details {
                let peer=old[r.firstID==value.train.id ? r.secondID:r.firstID]
                hint(r.from,r.to,peer,rule.stationClearanceSeconds)
            }
            // Moving a whole running leg by less than the nearest boundary
            // cannot remove this overlap. Changes on one train may resolve
            // many conflicts, so count only its largest bound.
            var bounds=[UUID:Int64]()
            for r in report.bufferDetails {
                let other=r.firstID==value.train.id ? r.secondID:r.firstID
                let l=r.firstLeft-r.secondLeft, h=r.firstRight-r.secondRight
                let required=Double(r.trackingSeconds)
                let distance=min(max(l,h)+required,required-min(l,h))
                bounds[other]=max(bounds[other] ?? 0,Int64(ceil(distance-1e-7)))
                let peer=old[r.firstID==value.train.id ? r.secondID:r.firstID]
                hint(r.from,r.to,peer,max(1,Int64(ceil(Double(r.trackingSeconds)-r.gapSeconds))))
            }
            for g in gaps ?? [] {
                let peer=(g.firstTrainID==value.train.id ? g.secondTrainID:g.firstTrainID).flatMap{old[$0]}
                let parts=g.location.components(separatedBy:"→").map{$0.trimmingCharacters(in:.whitespaces)}
                if let a=parts.first {hint(a,parts.last ?? a,peer,max(1,g.requiredGapSeconds-g.gapSeconds))}
            }
            // A closure is a fixed resource, not a train that can be moved.
            // Provide explicit wait hints even on short lines with no train
            // conflicts. Keep half-open boundary candidate times exact.
            for i in route.indices.dropLast() {
                let from=resolved.path[i],to=resolved.path[i+1]
                guard let a=value.train.stops[i].departureTime.seconds,
                      let b=value.train.stops[i+1].arrivalTime.seconds else{continue}
                for w in windows.windows(from:from,to:to) {
                    guard let delay=w.matchingEnd(departure:a,arrival:b,period:period) else{continue}
                    score+=1
                    for k in [i,i-1,i-2] where allowed.contains(k) {
                        let newHalt=value.waits[route[k]]==nil
                        let allowance=newHalt ? Int64(resolved.legs[k-1].stopAllowance+(k<i ? resolved.legs[k].startAllowance:0)):0
                        hints.append((k,max(1,delay-allowance)))
                    }
                }
            }
            // Earlier conflicts first, but keep the more distant options in
            // the pool so long-line waits are distributed across the route.
            let unique=Dictionary(grouping:hints,by:{$0.0}).map{($0.key,$0.value.map(\.1).max() ?? 1)}.sorted{$0.0<$1.0}
            return Trial(result:value,score:score,minimumChange:bounds.values.reduce(0,+),blockerCount:bounds.count,hints:unique)
        }
        func add(_ offset:Int64,_ waits:[String:Int64])->Trial? {
            guard !Task.isCancelled,visited.insert(tag(offset,waits)).inserted,let value=build(offset,waits),
                  best == nil || value.newCost<=best!.totalCost else{return nil}
            var candidate=measure(value)
            if candidate.score==0 {
                if RulerDepartureAdvice.verifiedSuggestion(document:document,railway:railway,proposed:value.train,
                   rule:rule,windowSeconds:0,bindings:bindings)?.originalFeasible==true {adopt(value)}
                else {candidate.score=1}
            }
            all.append(candidate)
            return candidate
        }
        func order(_ a:Trial,_ b:Trial)->Bool {
            (a.score,a.result.newCost,a.result.offset)<(b.score,b.result.newCost,b.result.offset)
        }
        let longSingle=route.count>30 && railway.stations.contains{$0.prevSingle==true}
        // Build whole-route candidates before branching on individual conflicts.
        // A label can only enter the incumbent through add/verifiedSuggestion
        // or through the independent audit of the entire adjustment plan.
        if longSingle, limit>0, !allowed.isEmpty,
           let axis=GreedyEventAxis.build(document:document,railway:railway,excluding:nil,
                                         defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings) {
            for budget in seedBudgets(limit) {
                for pass in [SingleTrackSlots.Goal.feasible,.conserveWait,.reduceCost] {
                    if Task.isCancelled {return nil}
                    if pass == .conserveWait && best != nil {continue}
                    if pass == .reduceCost && best == nil {continue}
                    for seed in SingleTrackSlots.seeds(request,resolved:resolved,train:proposed,axis:axis,allowed:allowed,
                                                        budget:budget,baseline:baseline,goal:pass) {
                        _ = add(seed.offset,seed.waits)
                    }
                }
                if best?.totalCost==0 {return best}
            }
        }
        let offsets=request.rangeMode ? Set((0...4).map{Int64(request.searchLimit)*Int64($0)/4}).sorted():[0]
        var beam=offsets.compactMap{add($0,[:])}
        if best?.totalCost==0 {return best}
        // Dropping even a short halt saves both ruler allowances. Try the
        // complete through path at that station, then let the same propagation
        // search compete for the saving. Never shorten a booked passenger stop.
        if longSingle,let incumbent=best {
            let stops=incumbent.waits.sorted { ($0.value,$0.key)<($1.value,$1.key) }
            for stop in stops.prefix(8) {
                var waits=incumbent.waits
                waits.removeValue(forKey:stop.key)
                _ = add(incumbent.offset,waits)
            }
        }
        if best == nil && limit>0 && !allowed.isEmpty {
            // Reference painter provides a strong all-original-graph seed;
            // rebuild the selected technical dwells using exact ruler times,
            // discard any non-allowed stop or budget violation rather than
            // silently shortening its result.
            // The reference painter now uses explicit continuation frames,
            // so long single-track lines can also supply a full-route seed.
            for offset in offsets.prefix(route.count>30 ? 3:2) where !Task.isCancelled {
                guard let seed=build(offset,[:]),let start=seed.train.stops.first?.departureTime.seconds else{continue}
                var draft=document;draft.trains.append(seed.train)
                guard GreedyPlanner.plan(trainID:seed.train.id,ruler:request.ruler,in:&draft,
                      earliestDeparture:Int(start/60),railwayID:railway.id,maxBackoffs:route.count>30 ? 12:3,headwayRules:rule,fixedDeparture:!request.rangeMode,maxIterations:20_000,normalizedForbids:true) != nil,
                      let actual=draft.trains.last,let actualStart=actual.stops.first?.departureTime.clock,
                      let actualOffset=request.clock.forwardWithinPeriod(to:actualStart,periodHours:hours)?.seconds,
                      actualOffset<=Int64(request.searchLimit),actual.stops.map(\.station)==route else{continue}
                var waits=[String:Int64]()
                var valid=true
                for (i,row) in actual.stops.enumerated() where i>0 && i<actual.stops.count-1 {
                    guard let a=row.arrivalTime.clock,let d=row.departureTime.clock,let seconds=a.forwardWithinPeriod(to:d,periodHours:hours)?.seconds else{valid=false;break}
                    if request.durations[row.station] != nil {continue}
                    if seconds>0 {if !allowed.contains(i){valid=false;break};waits[row.station]=seconds}
                }
                if valid,let trial=add(actualOffset,waits) {beam.append(trial)}
            }
            let candidateLimit=route.count>30 ? 84:100
            for _ in 0..<min(12,max(1,Int(limit/30)+1)) {
                if Task.isCancelled{return nil}
                var next=[Trial]()
                for current in beam.sorted(by:order).prefix(4) {
                    let remaining=limit-current.result.technicalSeconds
                    guard remaining>0,current.score>0 else{continue}
                    let hints=current.hints
                    let selected=Array(hints.prefix(2))+Array(hints.suffix(1))
                    for (i,delta) in selected where allowed.contains(i) {
                        let amounts=Set([min(remaining,max(1,delta)),min(remaining,max(30,rule.stationClearanceSeconds)),min(remaining,max(120,delta+rule.stationClearanceSeconds))]).sorted()
                        for amount in amounts where all.count<candidateLimit {
                            var waits=current.result.waits;waits[route[i],default:0]+=amount
                            if let trial=add(current.result.offset,waits){next.append(trial)}
                        }
                    }
                }
                if next.isEmpty || all.count>=candidateLimit {break}
                beam=Array(next.sorted(by:order).prefix(4))
            }
        }
        // Both zero-wait and mixed candidates compete. Fully audited original-
        // graph candidates already participate in the same objective.
        if request.maximumAdjustedTrains == 0 {return best}
        let ranked=all.filter { trial in
            guard trial.score>0 else {return false}
            guard let best else {return true}
            return trial.result.newCost+trial.minimumChange <= best.totalCost
        }.sorted(by:order)
        // Bound the aggregate number of graph expansions, rather than
        // multiplying a full propagation budget by every near-identical seed.
        let eligible=ranked.filter{!longSingle || best == nil || $0.blockerCount<=3}
        var shortlist=Array(eligible.prefix(longSingle ? 3:5))
        let zero=eligible.filter{$0.result.waits.isEmpty}
        for t in zero.prefix(longSingle ? 1:3) where !shortlist.contains(where:{tag($0.result.offset,$0.result.waits)==tag(t.result.offset,t.result.waits)}) {shortlist.append(t)}
        // Preserve a cheap local probe at the earliest allowed departure even
        // for a time window. A wider window or a higher coordination cap must
        // not crowd this known useful seed out of the bounded joint beam.
        // First use at most two coordinated services, then preserve the prior
        // fixed-departure full-cap local fallback. Never exceed the user cap.
        if !longSingle, let zero = all.first(where: {$0.result.offset == 0 && $0.result.waits.isEmpty && $0.score>0}) {
            let smallCap = min(request.maximumAdjustedTrains ?? 2,2)
            var caps:[Int?] = [smallCap]
            if !request.rangeMode, request.maximumAdjustedTrains != smallCap {caps.append(request.maximumAdjustedTrains)}
            for affectedCap in caps {
                if Task.isCancelled {return nil}
                let value=zero.result
                let upper=best.map{$0.totalCost-value.newCost}
                if let upper,upper<1 {break}
                if let plan=ExistingTrainAdjustmentAdvice.suggestCombined(document:document,railway:railway,proposed:value.train,
                   maxAffected:affectedCap,maxWait:min(period-1,300,upper ?? period-1),maxTrials:96,beamWidth:5,
                   precomputedBindings:bindings,upperCost:upper),
                   ExistingTrainAdjustmentAdvice.applying(plan,proposed:value.train,to:document) != nil {
                    adopt(Result(train:value.train,offset:value.offset,waits:value.waits,newCost:value.newCost,plan:plan))
                    break
                }
            }
        }
        for trial in shortlist {
            if Task.isCancelled{return nil}
            let value=trial.result
            let upper=best.map{$0.totalCost-value.newCost}
            if let upper,upper<1 {continue}
            let trials=longSingle ? (best == nil ? 96:20) : (route.count>30 ? 160:96)
            if let plan=ExistingTrainAdjustmentAdvice.suggestCombined(document:document,railway:railway,proposed:value.train,
                   maxAffected:request.maximumAdjustedTrains,maxWait:min(period-1,upper ?? period-1),maxTrials:trials,beamWidth:route.count>30 ? 7:5,
                   precomputedBindings:bindings,upperCost:upper),
               ExistingTrainAdjustmentAdvice.applying(plan,proposed:value.train,to:document) != nil {
                adopt(Result(train:value.train,offset:value.offset,waits:value.waits,newCost:value.newCost,plan:plan))
            }
        }
        return best
    }
}
