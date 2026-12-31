import Foundation
import Testing
@testable import QETRCMac

/// Opt-in exercise through the same planner used by the UI; never changes the
/// supplied document. Private filenames and test parameters live in env vars.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_EXTERNAL_CPSAT_PAINT"] != nil))
func auditExternalCPSATPaint() async throws {
    let env=ProcessInfo.processInfo.environment
    let url=URL(fileURLWithPath:try #require(env["QETRC_EXTERNAL_CPSAT_PAINT"]))
    let data=try Data(contentsOf:url)
    var doc=try (url.pathExtension.lowercased()=="trc" ? TRCExchange.decode(data,fallbackName:"审计"):QETRCFileDecoder.decode(data,fallbackName:"审计"))
    var rail=doc.railway
    let origin=env["QETRC_PAINT_ORIGIN"] ?? rail.stations.first!.name
    let destination=env["QETRC_PAINT_DESTINATION"] ?? rail.stations.last!.name
    let path=RulerDirectScheduler.route(railway:rail,origin:origin,destination:destination)
    let first=try #require(path.first),last=try #require(path.last)
    let down=first<last
    var ruler=rail.rulers.first(where:{r in zip(path,path.dropFirst()).allSatisfy{AlgorithmRulerLookup.node(in:r,railway:rail,from:$0.0,to:$0.1) != nil}})
    if ruler==nil {
        let session=DocumentSession(document:doc)
        let study=SpeedRulerStudy.prepare(session:session,railwayID:rail.id,selected:Set(doc.trains.map(\.id)))
        let all=study.rulers.map{PaintRulerOption(fitted:$0,allowances:study.paintAllowances[$0.id] ?? [:])}
        let selected=try #require(all.first(where:{$0.name==env["QETRC_PAINT_RULER"] && $0.missing(on:rail,path:path).isEmpty}) ??
             all.first(where:{$0.missing(on:rail,path:path).isEmpty}))
        ruler=selected.jointRuler(on:rail,direction:down)
    }
    let r=try #require(ruler)
    if env["QETRC_PAINT_TRACE"] == "1" {
        print("RULER",r.name,zip(path,path.dropFirst()).compactMap { a,b in
            AlgorithmRulerLookup.node(in:r,railway:rail,from:a,to:b).map{"\($0.runtime)/\($0.startAllowance)/\($0.stopAllowance)"}
        }.joined(separator:","))
    }
    let tracking=Int64(env["QETRC_PAINT_TRACKING"] ?? "120") ?? 120
    let clearance=Int64(env["QETRC_PAINT_CLEARANCE"] ?? "120") ?? 120
    rail.headwayRules = .init(trackingSeconds:tracking,stationClearanceSeconds:clearance)
    if let i=doc.railways.firstIndex(where:{$0.id==rail.id}) {doc.railways[i]=rail}
    let period=doc.options.periodHours
    let startText=env["QETRC_PAINT_START"] ?? "07:00:00", endText=env["QETRC_PAINT_END"] ?? startText
    let clock=try #require(QETRCTimeCompatibility.parseEditor(startText,periodHours:period))
    let end=try #require(QETRCTimeCompatibility.parseEditor(endText,periodHours:period))
    let span=Int(clock.forwardWithinPeriod(to:end,periodHours:period)?.seconds ?? 0)
    var dwell=[String:Int64]()
    for pair in (env["QETRC_PAINT_STOPS"] ?? "").split(separator:",") {
        let parts=pair.split(separator:"=");if parts.count==2,let seconds=Int64(parts[1]){dwell[String(parts[0])]=seconds}
    }
    let budget=Int64(env["QETRC_PAINT_BUDGET"] ?? "0") ?? 0
    let cap=env["QETRC_PAINT_MAX_ADJUSTED_TRAINS"].flatMap(Int.init)
    let selected=ForbidPolicy.Selection(maintenance:env["QETRC_PAINT_AVOID_MAINTENANCE"] != "0",construction:env["QETRC_PAINT_AVOID_CONSTRUCTION"] != "0")
    let workspace=DiagramWorkspace(document:doc)
    let progress=PaintProgress()
    let request=RulerPaintPlanner.Request(document:doc,rail:rail,ruler:r,documentID:workspace.session.documentID,revision:workspace.session.revision,number:"审计快车",category:"快速",origin:origin,destination:destination,departure:startText,latestDeparture:endText,clock:clock,rangeMode:span>0,avoidConflicts:true,searchLimit:span,durations:dwell,priority:.joint,technicalWaitLimit:budget,maximumAdjustedTrains:cap,forbidSelection:selected,progress:progress)
    let started=Date()
    let worker=Task.detached {
        defer { progress.finish() }
        return CPSATPaintPlanner.compute(request)
    }
    if env["QETRC_PAINT_STOP_AT_FIRST"]=="1" {
        let deadline=ContinuousClock.now.advanced(by:.seconds(30))
        while progress.verifiedCount==0 && ContinuousClock.now<deadline {
            try await Task.sleep(for:.milliseconds(10))
        }
        progress.stop()
        #expect(progress.verifiedCount>0)
    }
    let result=await worker.value
    print(progress.summary)
    print("EXTERNAL_JOINT duration=\(Date().timeIntervalSince(started)) trains=\(doc.trains.count) stations=\(rail.stations.count) budget=\(budget) ruler=\(r.name)")
    switch result {
    case .preview(let p):
        print("PREVIEW start=\(p.train.stops.first?.departureTime.seconds ?? -1) end=\(p.train.stops.last?.arrivalTime.seconds ?? -1) tech=\(p.technicalWaitSeconds) cost=\(p.totalAdjustment) adjusted=\(p.adjustment?.affectedCount ?? 0) warnings=\(p.same+p.opposite+p.pending) \(p.headwayMessage)")
        if env["QETRC_CPSAT_TRACE"] == "1" {print(p.advice)}
        for row in p.train.stops where row.hasStop {print(" STOP \(row.station) business=\(row.business) arrival=\(row.arrivalTime.seconds ?? -1) dep=\(row.departureTime.seconds ?? -1)")}
        #expect(p.technicalWaitSeconds<=budget)
        #expect(cap.map{(p.adjustment?.affectedCount ?? 0)<=$0} ?? true)
        #expect(p.same+p.opposite+p.pending==0)
        let plannedNames=Set(dwell.keys), actualNames=Set(p.train.stops.dropFirst().dropLast().filter{$0.hasStop && $0.business}.map(\.station))
        #expect(actualNames==plannedNames)
        var consumed:Int64=0
        for row in p.train.stops where dwell[row.station] != nil {
            let a = try #require(row.arrivalTime.clock), d = try #require(row.departureTime.clock)
            let actual=try #require(a.forwardWithinPeriod(to:d,periodHours:period)?.seconds)
            let booked=try #require(dwell[row.station])
            #expect(actual >= booked)
            consumed += actual-booked
        }
        #expect(p.train.stops.map(\.station) == path.map {rail.stations[$0].name})
        let departure = try #require(p.train.stops.first?.departureTime.clock)
        let offset = try #require(clock.forwardWithinPeriod(to:departure,periodHours:period))
        #expect(offset.seconds <= span)
        for row in p.train.stops.dropFirst().dropLast() where !row.business {
            let a=try #require(row.arrivalTime.clock), d=try #require(row.departureTime.clock)
            let wait=try #require(a.forwardWithinPeriod(to:d,periodHours:period))
            consumed += wait.seconds
        }
        #expect(consumed == p.technicalWaitSeconds)
        #expect(consumed + (p.adjustment?.extraWait ?? 0) <= budget)
        for (i,j) in zip(path.indices,path.indices.dropFirst()) {
            let node=try #require(AlgorithmRulerLookup.node(in:r,railway:rail,from:path[i],to:path[j]))
            let a=p.train.stops[i], b=p.train.stops[j]
            let run=node.runtime + (i==0 || a.hasStop ? node.startAllowance:0) +
                (j==path.count-1 || b.hasStop ? node.stopAllowance:0)
            let left=try #require(a.departureTime.clock), right=try #require(b.arrivalTime.clock)
            #expect(left.forwardWithinPeriod(to:right,periodHours:period)?.seconds == Int64(run))
        }
        // Adopt into an in-memory document, then rebuild all bindings without the search cache.
        try #require(workspace.commitRulerPaint(p.train,documentID:p.docID,revision:p.revision,adjustmentPlan:p.adjustment,maximumAdjustedTrains:p.maximumAdjustedTrains,forbidRailwayID:p.forbidRailwayID,forbidSelection:p.forbidSelection))
        let trial=workspace.document
        #expect(trial.trains.count==doc.trains.count+1)
        #expect(Set(doc.trains.map(\.id)).isSubset(of:Set(trial.trains.map(\.id))))
        #expect(trial.railway.headwayRules == rail.headwayRules)
        let changed=Set((p.adjustment?.adjustments.map(\.trainID) ?? [])+[p.train.id])
        let bindings=TrainRailwayBinding.bind(document:trial)
        for train in trial.trains where changed.contains(train.id) {
            let validation=ForbidPolicy.filtering(trial,railwayID:rail.id,selection:selected)
            #expect(ForbidPolicy.permits(document:validation,train:train,bindings:bindings))
        }
        #expect(trial.railway.forbids==doc.railway.forbids && trial.railway.forbidSettings==doc.railway.forbidSettings)
        let check=RunningLineInput(trial,bindings:bindings).analyze(focusingIDs:changed)
        print(" AUDIT evaluated=\(check.evaluated) skipped=\(check.skipped) unbound=\(check.unbound) uncertain=\(check.uncertain) tracking=\(tracking) clearance=\(clearance)")
        #expect(check.validPeriod && check.count==0 && check.bufferViolations==0 && check.uncertain==0)
        if env["QETRC_PAINT_TRACE"] == "1" {
            let expanded=try #require(TrainTimeCalculations.expand(p.train.stops,periodHours:period))
            for (row,t) in zip(p.train.stops,expanded) {
                print("TIMETABLE\t\(row.station)\t\(t.arrivalSeconds)\t\(t.departureSeconds)\t\(row.business)")
            }
        }
        for train in trial.trains where changed.contains(train.id) {
            let gaps=try #require(DiagramAnalysis.configuredHeadwayConflicts(in:trial,railway:rail,focusing:train.id,bindings:bindings))
            #expect(gaps.isEmpty)
            #expect(StationOperationPolicy.violations(document:trial,railway:rail,table:train.stops,excluding:train.id).isEmpty)
        }
        for change in p.adjustment?.adjustments ?? [] {
            print(" ADJUST \(change.train) cost=\(change.adjustmentCost) \(change.summary)")
        }
        let reopened=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(trial),fallbackName:"回读")
        #expect(reopened.trains.map(\.number)==trial.trains.map(\.number))
        #expect(reopened.railway.headwayRules==rail.headwayRules)
        for (old,new) in zip(trial.trains,reopened.trains) where changed.contains(old.id) {
            #expect(old.stops.map(\.station)==new.stops.map(\.station))
            #expect(old.stops.map(\.arrivalTime.seconds)==new.stops.map(\.arrivalTime.seconds))
            #expect(old.stops.map(\.departureTime.seconds)==new.stops.map(\.departureTime.seconds))
        }
        workspace.undo()
        #expect(workspace.document.trains.map(\.id)==doc.trains.map(\.id))
        #expect(workspace.document.trains.map(\.stops)==doc.trains.map(\.stops))
        workspace.redo()
        #expect(workspace.document.trains.map(\.id)==trial.trains.map(\.id))
        #expect(workspace.document.trains.map(\.stops)==trial.trains.map(\.stops))
    case .failure(let reason):
        print("NO VERIFIED PLAN: \(reason)")
        if env["QETRC_PAINT_REQUIRE_PLAN"] == "1" { Issue.record("Expected a verified timetable") }
    case .cancelled: Issue.record("unexpected cancellation")
    }
    #expect(try Data(contentsOf:url)==data)
}
