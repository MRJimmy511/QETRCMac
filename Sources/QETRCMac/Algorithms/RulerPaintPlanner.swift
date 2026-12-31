import SwiftUI

/// The planning worker owns an immutable snapshot. The domain contains JSON
/// preservedPayload dictionaries, whose values are never mutated by this worker;
/// all timetable and rail modifications are to its own value copies. Do not pass
/// a workspace, session, window state, or live UI objects across this boundary.
enum RulerPaintPlanner {
    enum Priority:String,Sendable,CaseIterable {
        case originalGraph, newTrain, joint
        var title:String {switch self {case .originalGraph:return "原图优先";case .newTrain:return "新列车优先";case .joint:return "联合排图"}}
    }
    struct Request: @unchecked Sendable {
        let document:DiagramDocument
        let rail:Railway
        let ruler:Ruler
        let documentID:UUID
        let revision:DocumentRevision
        let number,category,origin,destination,departure,latestDeparture:String
        let clock:TrainTimeValue
        let rangeMode,avoidConflicts:Bool
        let searchLimit:Int
        let durations:[String:Int64]
        var priority:Priority = .originalGraph
        var technicalWaitLimit:Int64 = 0
        var maximumAdjustedTrains:Int? = nil
        var forbidSelection:ForbidPolicy.Selection = .all
        var solveSeconds:Double? = 120
        var progress: PaintProgress? = nil
    }
    struct Preview {
        let train: Train
        let docID: UUID
        let revision: DocumentRevision
        let same: Int
        let opposite: Int
        let pending: Int
        let skipped: Int
        let truncated: Bool
        let duration: Int64
        let departureShift: Int64
        let adjustment:ExistingTrainAdjustmentAdvice.Plan?
        let priority:Priority
        let newTrainChanges:[String]
        let advice: String
        let headwayMessage: String
        var technicalWaitSeconds:Int64 = 0
        var newTrainAdjustmentCost:Int64 = 0
        var maximumAdjustedTrains:Int? = nil
        var forbidRailwayID:UUID? = nil
        var forbidSelection:ForbidPolicy.Selection = .all
        var reviewWarnings:[String] = []
        var canAdopt:Bool {reviewWarnings.isEmpty}
        var totalAdjustment:Int64 {newTrainAdjustmentCost+(adjustment?.totalWait ?? 0)}
    }
    enum Outcome: @unchecked Sendable {
        case preview(Preview),failure(String),cancelled
    }
    private static func time(_ seconds:Int64?) -> String { seconds.map(TrainTimeCalculations.display) ?? "—" }
    static func compute(_ request:Request)->Outcome {
        if Task.isCancelled {return .cancelled}
        guard request.maximumAdjustedTrains.map({$0>=0}) ?? true else {return .failure("最多调整既有列车数必须为非负整数。")}
        guard request.technicalWaitLimit>=0 else {return .failure("技术停车预算必须为非负时长。")}
        guard Set(request.document.trains.map(\.id)).count==request.document.trains.count else{return .failure("运行图列车身份重复，无法安全排图。")}
        let capText=request.maximumAdjustedTrains.map(String.init) ?? "不限"
        let rail=ForbidPolicy.filtering(request.rail,request.forbidSelection),ruler=request.ruler,n=request.number,category=request.category,origin=request.origin,destination=request.destination
        let selectedDocument=ForbidPolicy.filtering(request.document,railwayID:rail.id,selection:request.forbidSelection)
        let departure=request.departure,latestDeparture=request.latestDeparture,clock=request.clock
        let rangeMode=request.rangeMode,avoidConflicts=request.avoidConflicts,searchLimit=request.searchLimit,durations=request.durations
        let periodHours=request.document.options.periodHours
        if avoidConflicts {
            guard let period=TrainTimeCalculations.periodSeconds(periodHours),
                  ForbidPolicy.index(on:rail,period:period) != nil else{return .failure("所选天窗区间或时刻无效，无法安全排图。")}
        }
        do {
            var table=try RulerDirectScheduler.generate(railway:rail,ruler:ruler,origin:origin,destination:destination,departure:clock,dwell:durations,periodHours:periodHours)
            let planned=table
            var adjustment:ExistingTrainAdjustmentAdvice.Plan?
            var newTrainChanges:[String]=[]
            var technicalWaitSeconds:Int64=0
            var newTrainAdjustmentCost:Int64=0
            var advice=""
            var selectedShift:Int64?=nil
            var ruleForPreview:RailwayHeadwayRules?=rail.headwayRules ?? .legacyDiagnostic
            if avoidConflicts {
                let rule=rail.headwayRules ?? .legacyDiagnostic
                ruleForPreview=rule
                var exactFits=false
                var trialDoc=selectedDocument
                var trialRail=rail;trialRail.headwayRules=rule
                if let i=trialDoc.railways.firstIndex(where:{$0.id==rail.id}) {trialDoc.railways[i].headwayRules=rule}
                let proposed=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:planned)
                var occupied=trialDoc;occupied.trains.append(proposed)
                let bindings=TrainRailwayBinding.bind(document:occupied)
                let slots=RulerDepartureAdvice.verifiedSuggestion(document:trialDoc,railway:trialRail,proposed:proposed,rule:rule,
                                                                  windowSeconds:searchLimit,forwardOnly:rangeMode,bindings:bindings)
                if let slots {
                    if slots.originalFeasible {
                        advice=rangeMode ? "范围起点即可按标尺最快运行，停站方案不变。" : "原指定始发时间即可按标尺最快运行，停站方案不变。"
                        exactFits=true
                        selectedShift=0
                    } else {
                        advice=rangeMode ? "发车范围 \(departure)–\(latestDeparture)：" : "指定发车 \(departure)：该时刻存在冲突，本车时刻保持不变。"
                        if rangeMode,let offset=slots.after,
                           let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) {
                            table=shifted;selectedShift=offset;exactFits=true
                            advice += " 最早可行方案 \(time(shifted.first?.departureTime.seconds))（已完整复核），停站及区间运行时分不变。"
                        }
                    }
                } else {advice="线路事件数据不足，无法可靠搜索完整运行线。"}
                if !exactFits {
                    if rangeMode && slots != nil { advice += " 范围内未找到符合全部约束的完整运行线。" }
                    let conflicts=DiagramAnalysis.runningLineConflicts(in:occupied,bindings:bindings,focusing:proposed.id)
                    let gaps=DiagramAnalysis.configuredHeadwayConflicts(in:occupied,railway:trialRail,focusing:proposed.id,bindings:bindings) ?? []
                    let names=Dictionary(uniqueKeysWithValues:occupied.trains.map{($0.id,$0.number)})
                    let lines=conflicts.bufferDetails.prefix(4).map { row in
                        let other=row.firstID==proposed.id ? row.secondID:row.firstID
                        return "\(row.from)→\(row.to)：\(names[other] ?? "其他列车")"
                    }
                    let details=Array(lines)+gaps.prefix(3).map(\.message)
                    if !details.isEmpty {advice += "\n原时刻冲突："+Array(Set(details)).sorted().joined(separator:"；")}
                    if request.priority == .joint {
                        guard let joint=JointTechnicalWaitSearch.solve(request:request,document:trialDoc,railway:trialRail,proposed:proposed,bindings:bindings) else {
                            if Task.isCancelled{return .cancelled}
                            return .failure("技术停车预算内未找到无冲突联合方案。预算 \(TechnicalWaitBudget.display(request.technicalWaitLimit))；最多调整既有列车数 \(capText)；所有既有车保留，未修改运行图。有限搜索不代表全局无解。\n"+advice)
                        }
                        table=joint.train.stops;selectedShift=joint.offset;adjustment=joint.plan
                        technicalWaitSeconds=joint.technicalSeconds;newTrainAdjustmentCost=joint.newCost
                        newTrainChanges=RulerDepartureAdvice.dwellChanges(planned:planned,actual:table,periodHours:periodHours)
                        advice += "\n联合方案：技术停车 \(TechnicalWaitBudget.display(technicalWaitSeconds)) / \(TechnicalWaitBudget.display(request.technicalWaitLimit))，新车增加运行及停站 \(newTrainAdjustmentCost) 秒；既有车调整 \(joint.plan?.totalWait ?? 0) 秒，总调整量 \(joint.totalCost) 秒。"
                    } else if request.priority == .originalGraph {
                        // Original graph priority: every existing line is frozen.
                        // Use the reference greedy painter to modify ONLY the new
                        // train's planned timetable, including technical waits.
                        let trials=rangeMode ? Set((0...4).map{Int64(searchLimit)*Int64($0)/4}).sorted():[Int64(0)]
                        var result:(table:[TimetableStop],shift:Int64,duration:Int64,changes:[String],cost:Int64,technical:Int64)?
                        let observedStops=Set(trialDoc.trains.flatMap{$0.stops.filter(\.hasStop).map(\.station)})
                        func durationBetween(_ a:TrainTimeValue?,_ b:TrainTimeValue?)->Int64 {
                            guard let a,let b else{return 0};return a.forwardWithinPeriod(to:b,periodHours:periodHours)?.seconds ?? 0
                        }
                        for offset in trials {
                            if Task.isCancelled{return .cancelled}
                            guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours),
                                  let start=shifted.first?.departureTime.seconds else{continue}
                            var draft=trialDoc
                            var candidate=proposed;candidate.stops=shifted;draft.trains.append(candidate)
                            guard GreedyPlanner.plan(trainID:candidate.id,ruler:ruler,in:&draft,earliestDeparture:Int(start/60),railwayID:trialRail.id,headwayRules:rule,fixedDeparture:!rangeMode,normalizedForbids:true) != nil,
                                  let actual=draft.trains.last?.stops,
                                  let dep=actual.first?.departureTime.clock,let arr=actual.last?.arrivalTime.clock,
                                  let shift=clock.forwardWithinPeriod(to:dep,periodHours:periodHours)?.seconds,
                                  let duration=dep.forwardWithinPeriod(to:arr,periodHours:periodHours)?.seconds,
                                  shift <= Int64(searchLimit),actual.map(\.station)==planned.map(\.station) else{continue}
                            // Do not invent a technical stop at a pass-only
                            // timing point with no service or observed stopping evidence.
                            guard actual.indices.dropFirst().dropLast().allSatisfy({ i in
                                guard actual[i].hasStop && !planned[i].hasStop,
                                      let index=TrainRailwayBinding.stationIndex(named:actual[i].station,on:trialRail) else{return true}
                                let station=trialRail.stations[index]
                                return station.passenger != false || station.freight != false || station.allowsOvertaking || observedStops.contains(station.name)
                            }) else{continue}
                            // A legacy original-graph preview must still obey the same
                            // requested budget and booked passenger dwell as joint mode.
                            var technical:Int64=0
                            var acceptable=true
                            for i in actual.indices.dropFirst().dropLast() {
                                let booked=durationBetween(planned[i].arrivalTime.clock,planned[i].departureTime.clock)
                                let actualDwell=durationBetween(actual[i].arrivalTime.clock,actual[i].departureTime.clock)
                                if planned[i].hasStop {
                                    if actualDwell != booked {acceptable=false;break}
                                } else {
                                    technical+=actualDwell
                                    if technical>request.technicalWaitLimit {acceptable=false;break}
                                }
                            }
                            guard acceptable else{continue}
                            let changes=RulerDepartureAdvice.dwellChanges(planned:planned,actual:actual,periodHours:periodHours)+RulerDepartureAdvice.runningChanges(planned:planned,actual:actual,periodHours:periodHours)
                            var cost:Int64=0
                            for i in planned.indices {
                                cost+=abs(durationBetween(planned[i].arrivalTime.clock,planned[i].departureTime.clock)-durationBetween(actual[i].arrivalTime.clock,actual[i].departureTime.clock))
                                if i<planned.count-1 {cost+=abs(durationBetween(planned[i].departureTime.clock,planned[i+1].arrivalTime.clock)-durationBetween(actual[i].departureTime.clock,actual[i+1].arrivalTime.clock))}
                            }
                            if let best=result, (best.cost,best.shift,best.duration) <= (cost,shift,duration) {continue}
                            result=(actual,shift,duration,changes,cost,technical)
                        }
                        guard let result else {
                            if Task.isCancelled{return .cancelled}
                            return .failure("原图优先：在保留所有既有车时刻、技术停车预算 \(TechnicalWaitBudget.display(request.technicalWaitLimit)) 内，未找到合规方案。可扩大新车发车范围，或切换新列车优先后重试。\n"+advice)
                        }
                        table=result.table;selectedShift=result.shift;newTrainChanges=result.changes
                        technicalWaitSeconds=result.technical;newTrainAdjustmentCost=result.cost
                        for i in table.indices.dropFirst().dropLast() where !planned[i].hasStop && table[i].hasStop {table[i].business=false}
                        advice += "\n原图优先：既有列车时刻完全不变，新车发车 \(time(table.first?.departureTime.seconds))，总调整量 \(result.cost) 秒。以下为新车与原停站计划的差异，确定前请核对。\n"+newTrainChanges.joined(separator:"\n")
                    } else {
                    // Existing-train modifications are advisory only. In a window,
                    // sample several departure points after exhausting exact slots;
                    // no arbitrary changes are made or claimed globally optimal.
                    let offsets=rangeMode ? Set((0...4).map{Int64(searchLimit)*Int64($0)/4}).sorted() : [Int64(0)]
                    var best:(offset:Int64,plan:ExistingTrainAdjustmentAdvice.Plan)?
                    for offset in offsets {
                        if Task.isCancelled {return .cancelled}
                        guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) else{continue}
                        var candidate=proposed;candidate.stops=shifted
                        if request.maximumAdjustedTrains != 0, let change=ExistingTrainAdjustmentAdvice.suggest(document:trialDoc,railway:trialRail,proposed:candidate,bindings:bindings),
                           best == nil || ExistingTrainAdjustmentAdvice.Plan.preferred(.init(adjustments:[change]),best!.plan) {
                            best=(offset,.init(adjustments:[change]))
                        }
                    }
                    if best == nil || best!.plan.totalWait>1 {
                        var combinedOffsets=rangeMode ? Set([Int64(0),Int64(searchLimit)/2,Int64(searchLimit)]):Set([Int64(0)])
                        if let best {combinedOffsets.insert(best.offset)}
                        for offset in combinedOffsets.sorted() {
                            if Task.isCancelled {return .cancelled}
                            guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) else{continue}
                            var candidate=proposed;candidate.stops=shifted
                            if let plan=ExistingTrainAdjustmentAdvice.suggestCombined(document:trialDoc,railway:trialRail,proposed:candidate,maxAffected:request.maximumAdjustedTrains,precomputedBindings:bindings,upperCost:best?.plan.totalWait),
                               best == nil || ExistingTrainAdjustmentAdvice.Plan.preferred(plan,best!.plan) {
                                best=(offset,plan)
                            }
                        }
                    }
                    if let best,let shifted=RulerDepartureAdvice.shift(table:planned,by:best.offset,periodHours:periodHours) {
                        let plan=best.plan
                        table=shifted;selectedShift=best.offset;adjustment=plan
                        advice += "\n既有列车联动方案：本车发车 \(time(shifted.first?.departureTime.seconds))；影响 \(plan.affectedCount) 趟既有车，总调整量 \(plan.totalWait) 秒。"
                        for item in plan.adjustments {
                            advice += "\n\(item.train)：\(item.summary)。"
                        }
                        advice += "\n新车及所有调整列车已完整复核。"
                    } else {
                        if Task.isCancelled {return .cancelled}
                        return .failure("保持本车停站方案，未找到可直接生成的运行线。\n"+advice+"\n有限试算未找到保留全部既有列车的联动调整方案（最多调整 \(capText) 趟）。可调整发车时刻或先手动调整既有车后重试。（达到搜索预算时不代表全局无解。）")
                    }
                    }
                }
            }
            var train=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:table)
            train.applyCategory(category)
            var doc=selectedDocument
            if let adjustment {
                guard request.maximumAdjustedTrains.map({adjustment.affectedCount<=$0}) ?? true else {return .failure("既有列车调整数超限，未铺画。")}
                guard let adopted=ExistingTrainAdjustmentAdvice.applying(adjustment,proposed:train,to:doc) else {
                    return .failure("既有列车调整方案复核未通过，未铺画。")
                }
                doc=adopted
            } else { doc.trains.append(train) }
            if avoidConflicts && !ForbidPolicy.permits(document:doc,train:train) {return .failure("候选运行线进入所选天窗，未铺画。"+advice)}
            var headwayMessage=""
            if let rule=ruleForPreview {
                var configuredRail=rail
                configuredRail.headwayRules=rule
                if let warnings=DiagramAnalysis.configuredHeadwayConflicts(in:doc,railway:configuredRail,focusing:train.id) {
                    let own=warnings
                    headwayMessage="最小车站间隔警报 \(own.filter(\.stationGapAlarm).count) 条；分项间隔提示 \(own.count) 条（追踪 \(rule.trackingSeconds) 秒，车站 \(rule.stationClearanceSeconds) 秒）"
                    if !own.isEmpty {
                        headwayMessage += "："+own.prefix(3).map(\.message).joined(separator:"；")
                        if avoidConflicts {return .failure(headwayMessage+"。"+advice)}
                    }
                }else{
                    headwayMessage="线路事件记录不完整，分项间隔无法核查。"
                    if avoidConflicts {return .failure(headwayMessage)}
                }
            }
            if let rule=ruleForPreview,let index=doc.railways.firstIndex(where:{$0.id==rail.id}) {doc.railways[index].headwayRules=rule}
            let report=DiagramAnalysis.runningLineConflicts(in:doc,focusing:train.id)
            if avoidConflicts && (!report.validPeriod || report.count>0 || report.bufferViolations>0 || report.uncertain>0) {
                return .failure("贪心候选进入运行线缓冲区或存在交叉，未生成。"+advice)
            }
            headwayMessage += " · 连续运行线缓冲警报 \(report.bufferAlarms) 处，追踪约束不足 \(report.bufferViolations) 处"
            let details=report.details.filter{$0.firstID==train.id || $0.secondID==train.id}
            let pending=report.pending.filter{$0.firstID==train.id || $0.secondID==train.id}
            let total=table.first!.departureTime.clock!.forwardWithinPeriod(to:table.last!.arrivalTime.clock!,periodHours:periodHours)?.seconds ?? 0
            let shift = selectedShift ?? (clock.forwardWithinPeriod(to:table.first!.departureTime.clock!,periodHours:periodHours)?.seconds ?? 0)
            if Task.isCancelled {return .cancelled}
            return .preview(Preview(train:train,docID:request.documentID,revision:request.revision,
                            same:details.filter{$0.kind == .same}.count,opposite:details.filter{$0.kind == .opposite}.count,
                            pending:pending.count,skipped:report.skipped+report.unbound,
                            truncated:report.details.count>=RunningLineReport.detailLimit || report.pending.count>=RunningLineReport.detailLimit,duration:total,departureShift:shift,adjustment:adjustment,priority:request.priority,newTrainChanges:newTrainChanges,advice:advice,headwayMessage:headwayMessage,technicalWaitSeconds:technicalWaitSeconds,newTrainAdjustmentCost:newTrainAdjustmentCost,maximumAdjustedTrains:request.maximumAdjustedTrains,forbidRailwayID:avoidConflicts ? rail.id:nil,forbidSelection:request.forbidSelection))
        } catch {return .failure("排图未完成：\(error)")}
    }
}
