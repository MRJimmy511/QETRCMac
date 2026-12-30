import SwiftUI

/// The planning worker owns an immutable snapshot. The domain contains JSON
/// preservedPayload dictionaries, whose values are never mutated by this worker;
/// all timetable and rail modifications are to its own value copies. Do not pass
/// a workspace, session, window state, or live UI objects across this boundary.
enum RulerPaintPlanner {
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
        let advice: String
        let headwayMessage: String
    }
    enum Outcome: @unchecked Sendable {
        case preview(Preview),failure(String),cancelled
    }
    private static func time(_ seconds:Int64?) -> String { seconds.map(TrainTimeCalculations.display) ?? "—" }
    static func compute(_ request:Request)->Outcome {
        if Task.isCancelled {return .cancelled}
        let rail=request.rail,ruler=request.ruler,n=request.number,category=request.category,origin=request.origin,destination=request.destination
        let departure=request.departure,latestDeparture=request.latestDeparture,clock=request.clock
        let rangeMode=request.rangeMode,avoidConflicts=request.avoidConflicts,searchLimit=request.searchLimit,durations=request.durations
        let periodHours=request.document.options.periodHours
        do {
            var table=try RulerDirectScheduler.generate(railway:rail,ruler:ruler,origin:origin,destination:destination,departure:clock,dwell:durations,periodHours:periodHours)
            let planned=table
            var adjustment:ExistingTrainAdjustmentAdvice.Plan?
            var advice=""
            var selectedShift:Int64?=nil
            var ruleForPreview:RailwayHeadwayRules?=rail.headwayRules ?? .legacyDiagnostic
            if avoidConflicts {
                let rule=rail.headwayRules ?? .legacyDiagnostic
                ruleForPreview=rule
                var exactFits=false
                var trialDoc=request.document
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
                    // Existing-train modifications are advisory only. In a window,
                    // sample several departure points after exhausting exact slots;
                    // no arbitrary changes are made or claimed globally optimal.
                    let offsets=rangeMode ? Set((0...4).map{Int64(searchLimit)*Int64($0)/4}).sorted() : [Int64(0)]
                    var best:(offset:Int64,plan:ExistingTrainAdjustmentAdvice.Plan)?
                    for offset in offsets {
                        if Task.isCancelled {return .cancelled}
                        guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) else{continue}
                        var candidate=proposed;candidate.stops=shifted
                        if let change=ExistingTrainAdjustmentAdvice.suggest(document:trialDoc,railway:trialRail,proposed:candidate,bindings:bindings),
                           best == nil || ExistingTrainAdjustmentAdvice.Plan.preferred(.init(adjustments:[change]),best!.plan) {
                            best=(offset,.init(adjustments:[change]))
                        }
                    }
                    if best == nil {
                        let combinedOffsets=rangeMode ? Set([Int64(0),Int64(searchLimit)/2,Int64(searchLimit)]).sorted():[Int64(0)]
                        for offset in combinedOffsets {
                            if Task.isCancelled {return .cancelled}
                            guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) else{continue}
                            var candidate=proposed;candidate.stops=shifted
                            if let plan=ExistingTrainAdjustmentAdvice.suggestCombined(document:trialDoc,railway:trialRail,proposed:candidate,precomputedBindings:bindings),
                               best == nil || ExistingTrainAdjustmentAdvice.Plan.preferred(plan,best!.plan) {
                                best=(offset,plan)
                            }
                        }
                    }
                    if let best,let shifted=RulerDepartureAdvice.shift(table:planned,by:best.offset,periodHours:periodHours) {
                        let plan=best.plan
                        table=shifted;selectedShift=best.offset;adjustment=plan
                        advice += "\n既有列车联动方案：本车发车 \(time(shifted.first?.departureTime.seconds))；影响 \(plan.affectedCount) 趟既有车，总时刻调整 \(plan.totalWait) 秒。"
                        for item in plan.adjustments {
                            let direction=item.waitSeconds<0 ? "提前":"延后"
                            let prefix=item.prefixShiftSeconds<0 ? "；本站到达及前序事件提前 \(abs(item.prefixShiftSeconds)) 秒" : (item.prefixShiftSeconds>0 ? "；本站到达及前序事件延后 \(item.prefixShiftSeconds) 秒" : "")
                            advice += "\n\(item.train) 在 \(item.station) 出发\(direction) \(abs(item.waitSeconds)) 秒，\(time(item.oldDeparture)) → \(time(item.newDeparture))，后续事件等量\(direction)\(prefix)。"
                        }
                        advice += "\n新车及所有调整列车已完整复核。"
                    } else {
                        if Task.isCancelled {return .cancelled}
                        return .failure("保持本车停站方案，未找到可直接生成的运行线。\n"+advice+"\n有限试算未找到保留全部既有列车的联动调整方案。可调整发车时刻或先手动调整既有车后重试。（达到搜索预算时不代表全局无解。）")
                    }
                }
            }
            var train=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:table)
            train.applyCategory(category)
            var doc=request.document
            if let adjustment {
                guard let adopted=ExistingTrainAdjustmentAdvice.applying(adjustment,proposed:train,to:doc) else {
                    return .failure("既有列车调整方案复核未通过，未铺画。")
                }
                doc=adopted
            } else { doc.trains.append(train) }
            var headwayMessage=""
            if let rule=ruleForPreview {
                var configuredRail=rail
                configuredRail.headwayRules=rule
                if let warnings=DiagramAnalysis.configuredHeadwayConflicts(in:doc,railway:configuredRail,focusing:train.id) {
                    let own=warnings
                    headwayMessage="车站间隔警报 \(own.filter(\.stationGapAlarm).count) 条；分项间隔提示 \(own.count) 条（追踪 \(rule.trackingSeconds) 秒，车站 \(rule.stationClearanceSeconds) 秒）"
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
                            truncated:report.details.count>=RunningLineReport.detailLimit || report.pending.count>=RunningLineReport.detailLimit,duration:total,departureShift:shift,adjustment:adjustment,advice:advice,headwayMessage:headwayMessage))
        } catch {return .failure("排图未完成：\(error)")}
    }
}
