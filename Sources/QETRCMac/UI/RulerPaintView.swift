import SwiftUI

struct RulerPaintView: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    @State private var railID: UUID
    @State private var rulerID: UUID?
    @State private var number = ""
    @State private var chosenCategory: String?
    @State private var editingType = false
    private var category: String { chosenCategory ?? TrainPrefix.newTrainType(for: number)?.rawValue ?? "未分类" }
    @State private var origin = ""
    @State private var destination = ""
    @State private var departure = "07:00:00"
    @State private var useDepartureWindow = false
    @State private var latestDeparture = "08:00:00"
    @State private var avoidConflicts = true
    @State private var gap = "180"
    @State private var clearance = "120"
    @State private var dwell: [String:String] = [:]
    @State private var search = ""
    @State private var preview: Preview?
    @State private var message = ""
    @State private var mayTryRemoval = false
    private struct Preview {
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
    init(workspace: DiagramWorkspace) {
        self.workspace=workspace
        _railID=State(initialValue:workspace.activeRailway.id)
        _rulerID=State(initialValue:workspace.activeRailway.rulers.first?.id)
        _gap=State(initialValue:String((workspace.activeRailway.headwayRules ?? .legacyDiagnostic).trackingSeconds))
        _clearance=State(initialValue:String((workspace.activeRailway.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds))
    }
    var rail: Railway { workspace.document.railways.first { $0.id == railID } ?? workspace.activeRailway }
    private var names: [String] { var seen=Set<String>(); return rail.stations.map(\.name).filter { seen.insert($0).inserted } }
    private var path: [Int] { RulerDirectScheduler.route(railway:rail,origin:origin,destination:destination) }
    private var stops: [String] { path.dropFirst().dropLast().map { rail.stations[$0].name } }
    private var selectedRuler: Ruler? { rail.rulers.first { $0.id == rulerID } }
    private var canPreview: Bool {
        !editingType && !number.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && path.count >= 2 && selectedRuler != nil
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("输入车次与发车计划，自动计算到达时间").font(.headline)
            HStack {
                TextField("新车次号",text:$number).textFieldStyle(.roundedBorder).frame(width:175)
                TrainTypeMenu(category: category, existing: workspace.namedTrainTypes, editing: $editingType) { chosenCategory = $0 }.frame(minWidth: 160)
                Picker("线路",selection:$railID) { ForEach(workspace.document.railways){ Text($0.name).tag($0.id) } }
            }
            HStack {
                Text("始发站")
                ExistingStationPicker(title:"始发站",current:origin,stations:names) { origin=$0; dwell=[:]; invalidate() }.frame(width:175)
                Text("终到站")
                ExistingStationPicker(title:"终到站",current:destination,stations:names.filter { $0 != origin }) { destination=$0; dwell=[:]; invalidate() }.frame(width:175)
                Spacer()
            }
            Picker("运行标尺",selection:$rulerID) {
                Text("请选择").tag(UUID?.none)
                ForEach(rail.rulers) { Text($0.name).tag(Optional($0.id)) }
            }
            HStack {
                Picker("排图方式",selection:$avoidConflicts) {
                    Text("固定时刻（仅按标尺）").tag(false)
                    Text("贪心排图（避开冲突）").tag(true)
                }.pickerStyle(.segmented).frame(width:390)
                if avoidConflicts {
                    Text("区间追踪间隔")
                    TextField("追踪秒数",text:$gap).textFieldStyle(.roundedBorder).frame(width:65)
                    Text("秒")
                }
                Spacer()
            }
            HStack {
                if avoidConflicts { Toggle("在发车时间范围内搜索",isOn:$useDepartureWindow) }
                Text(avoidConflicts && useDepartureWindow ? "最早发车" : "发车时刻")
                TextField("出发时刻",text:$departure).textFieldStyle(.roundedBorder).frame(width:115)
                if avoidConflicts && useDepartureWindow {
                    Text("最晚发车")
                    TextField("最晚发车时刻",text:$latestDeparture).textFieldStyle(.roundedBorder).frame(width:115)
                }
                Spacer()
            }
            if avoidConflicts {
                HStack {
                        Text("车站间隔")
                        TextField("间隔秒数",text:$clearance).textFieldStyle(.roundedBorder).frame(width:60)
                        Text("秒")
                    Spacer()
                }
            }
            Text(avoidConflicts && useDepartureWindow ? "在所选发车范围内寻找保持停站方案的最早可行运行线；终到按标尺计算。" : "只指定发车时刻。按方向和标尺计算终到，起终点及停车站计入相应起停附加；未勾选的中间站均通过。").font(.caption).foregroundStyle(.secondary)
            if rail.rulers.isEmpty { Text("该线路没有可排图的文件标尺，请先录入或生成标尺。").foregroundStyle(.orange) }
            if let preview {
                HStack {
                    Text("发车 \(time(preview.train.stops.first?.departureTime.seconds))")
                    if avoidConflicts { Text(preview.departureShift < 0 ? "提前 \(-preview.departureShift) 秒" : "顺延 \(preview.departureShift) 秒").foregroundColor(preview.departureShift == 0 ? Color.secondary : Color.orange) }
                    Text("终到 \(time(preview.train.stops.last?.arrivalTime.seconds))")
                    Text("用时 \(preview.duration/60)分\(preview.duration%60)秒").bold()
                    Spacer()
                    Button("返回调整") { invalidate() }
                }
                Text("\(avoidConflicts ? "贪心候选" : "理论时刻")预览：同向交叉 \(preview.same)、对向交叉 \(preview.opposite)、待核 \(preview.pending)\(preview.truncated ? "（明细截断，至少）" : "")。结果不代表具备实际开行条件。")
                    .font(.caption).foregroundStyle(preview.same+preview.opposite+preview.pending > 0 || preview.skipped > 0 ? .orange : .secondary)
                if let adjustment=preview.adjustment {
                    Text(adjustment.removal != nil ? "确定后将取消所列既有运行线并生成本车；请先核对影响。可一次撤销，不自动保存。" : "确定后同时调整 \(adjustment.trainNumbers) 和生成本车；新车停站及运行时分不变。可一次撤销。")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
                if !preview.advice.isEmpty { Text(preview.advice).font(.caption).foregroundStyle(.secondary) }
                if !preview.headwayMessage.isEmpty { Text(preview.headwayMessage).font(.caption).foregroundStyle(.secondary) }
                Table(Array(preview.train.stops.enumerated()).map { Row(index:$0.offset,stop:$0.element) }) {
                    TableColumn("车站") { Text($0.stop.station) }
                    TableColumn("到达") { Text(time($0.stop.arrivalTime.seconds)).monospacedDigit() }
                    TableColumn("出发") { Text(time($0.stop.departureTime.seconds)).monospacedDigit() }
                    TableColumn("性质") { row in Text(row.index == 0 ? "始发" : row.index == preview.train.stops.count-1 ? "终到" : row.stop.hasStop ? "停车" : "通过") }
                }
            } else {
                HStack {
                    Text("中间站停车计划").font(.headline)
                    TextField("搜索车站关键词",text:$search).textFieldStyle(.roundedBorder)
                    Text("停车 \(dwell.count) 站").foregroundStyle(.secondary)
                }
                if stops.isEmpty { Text("选择起讫站后列出中间站。").foregroundStyle(.secondary); Spacer() }
                else {
                    List(stops.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) },id:\.self) { name in
                        HStack {
                            Toggle(name,isOn:Binding(get:{dwell[name] != nil},set:{ if $0 {dwell[name]="30"} else {dwell[name]=nil} }))
                            Spacer()
                            if dwell[name] != nil {
                                TextField("停站秒数",text:Binding(get:{dwell[name] ?? ""},set:{dwell[name]=$0})).textFieldStyle(.roundedBorder).frame(width:90)
                                Text("秒")
                            } else { Text("通过").foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            if !message.isEmpty {
                ScrollView { Text(message).foregroundStyle(.red).font(.caption).frame(maxWidth:.infinity,alignment:.leading) }
                    .frame(maxHeight:120)
            }
            Divider()
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let preview {
                    Button("确定") {
                        if workspace.commitRulerPaint(preview.train,documentID:preview.docID,revision:preview.revision,adjustmentPlan:preview.adjustment) { dismiss() }
                        else { message="文档已变化、车次已存在或方案复核未通过，请重新预览。"; self.preview=nil }
                    }.buttonStyle(.borderedProminent)
                } else {
                    if mayTryRemoval && avoidConflicts {
                        Button("尝试取消既有列车") { prepare(allowRemoval:true) }.disabled(!canPreview)
                    }
                    Button("预览排图") { prepare() }.disabled(!canPreview).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(minWidth:780,minHeight:580)
        .onChange(of:railID) { origin=""; destination=""; dwell=[:]; rulerID=rail.rulers.first?.id; gap=String((rail.headwayRules ?? .legacyDiagnostic).trackingSeconds);clearance=String((rail.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds); invalidate() }
        .onChange(of:number) { invalidate() }
        .onChange(of:category) { invalidate() }
        .onChange(of:departure) { invalidate() }
        .onChange(of:useDepartureWindow) { invalidate() }
        .onChange(of:latestDeparture) { invalidate() }
        .onChange(of:avoidConflicts) { invalidate() }
        .onChange(of:rail.headwayRules) {
            let configured=rail.headwayRules ?? .legacyDiagnostic
            if Int64(gap) != configured.trackingSeconds || Int64(clearance) != configured.stationClearanceSeconds {
                gap=String(configured.trackingSeconds)
                clearance=String(configured.stationClearanceSeconds)
                invalidate()
            }
        }
        .onChange(of:gap) { invalidate() }
        .onChange(of:clearance) { invalidate() }
        .onChange(of:rulerID) { invalidate() }
        .onChange(of:dwell) { invalidate() }
    }
    private struct Row: Identifiable { let index:Int; let stop:TimetableStop; var id:Int { index } }
    private func invalidate() { preview=nil; message=""; mayTryRemoval=false }
    private func time(_ seconds:Int64?) -> String { seconds.map(TrainTimeCalculations.display) ?? "—" }
    private func prepare(allowRemoval:Bool=false) {
        invalidate()
        let n=number.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !workspace.document.trains.contains(where:{$0.number==n}) else {message="车次已存在。";return}
        let periodHours=workspace.document.options.periodHours
        guard let clock=QETRCTimeCompatibility.parseEditor(departure,periodHours:periodHours),let ruler=selectedRuler else {message="请输入合法发车时刻并选择标尺。";return}
        let rangeMode=avoidConflicts && useDepartureWindow
        var searchLimit=0
        if rangeMode {
            guard let end=QETRCTimeCompatibility.parseEditor(latestDeparture,periodHours:periodHours),
                  let span=clock.forwardWithinPeriod(to:end,periodHours:periodHours)?.seconds,span>0,
                  span<=Int64(Int.max) else {message="请输入有效且不同的最早、最晚发车时刻。";return}
            searchLimit=Int(span)
        }
        var durations:[String:Int64]=[:]
        for (station,value) in dwell {
            guard let duration=Int64(value),duration>0 else {message="\(station) 的停站时间须为正整数秒。";return}
            durations[station]=duration
        }
        do {
            var table=try RulerDirectScheduler.generate(railway:rail,ruler:ruler,origin:origin,destination:destination,departure:clock,dwell:durations,periodHours:periodHours)
            let planned=table
            var adjustment:ExistingTrainAdjustmentAdvice.Plan?
            var advice=""
            var selectedShift:Int64?=nil
            var ruleForPreview:RailwayHeadwayRules?=rail.headwayRules ?? .legacyDiagnostic
            if avoidConflicts {
                guard let minGap=Int64(gap), minGap>0, minGap<=3600 else {message="最小事件间隔须为1–3600秒整数。";return}
                guard let c=Int64(clearance) else{message="车站间隔须为整数秒。";return}
                let rule=RailwayHeadwayRules(trackingSeconds:minGap,stationClearanceSeconds:c)
                guard rule.valid else{message="车站间隔必须不大于追踪间隔，两项范围1–3600秒。";return}
                guard workspace.synchronizePaintHeadwayRules(railwayID:railID,rules:rule) else {
                    message="无法应用线路间隔规则，未开始排图。";return
                }
                ruleForPreview=rule
                var exactFits=false
                var trialDoc=workspace.document
                var trialRail=rail;trialRail.headwayRules=rule
                if let i=trialDoc.railways.firstIndex(where:{$0.id==rail.id}) {trialDoc.railways[i].headwayRules=rule}
                let proposed=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:planned)
                let slots=RulerDepartureAdvice.verifiedSuggestion(document:trialDoc,railway:trialRail,proposed:proposed,rule:rule,
                                                                  windowSeconds:searchLimit,forwardOnly:rangeMode)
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
                    var occupied=trialDoc;occupied.trains.append(proposed)
                    let conflicts=DiagramAnalysis.runningLineConflicts(in:occupied,focusing:proposed.id)
                    let gaps=DiagramAnalysis.configuredHeadwayConflicts(in:occupied,railway:trialRail,focusing:proposed.id) ?? []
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
                    for offset in allowRemoval ? [] : offsets {
                        guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) else{continue}
                        var candidate=proposed;candidate.stops=shifted
                        if let change=ExistingTrainAdjustmentAdvice.suggest(document:trialDoc,railway:trialRail,proposed:candidate),
                           best == nil || abs(change.waitSeconds)<best!.plan.totalWait {
                            best=(offset,.init(adjustments:[change]))
                        }
                    }
                    if best == nil {
                        let combinedOffsets=rangeMode ? Set([Int64(0),Int64(searchLimit)/2,Int64(searchLimit)]).sorted():[Int64(0)]
                        for offset in combinedOffsets {
                            guard let shifted=RulerDepartureAdvice.shift(table:planned,by:offset,periodHours:periodHours) else{continue}
                            var candidate=proposed;candidate.stops=shifted
                            if let plan=ExistingTrainAdjustmentAdvice.suggestCombined(document:trialDoc,railway:trialRail,proposed:candidate,allowRemoval:allowRemoval),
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
                        if let removal=plan.removal {
                            let routes=removal.routingNames.isEmpty ? "无关联交路" : "关联交路："+removal.routingNames.joined(separator:"、")+"（保留为虚拟节点）"
                            advice += "\n取消运行线 \(removal.train)：\(removal.origin) → \(removal.destination)，\(removal.originalStops.count) 个时刻记录；\(routes)。"
                        }
                        advice += "\n新车及所有调整列车已完整复核。"
                    } else {
                        mayTryRemoval = true
                        message="保持本车停站方案，未找到可直接生成的运行线。\n"+advice+(allowRemoval ? "\n有限试算未找到满足全部约束的联动或单车取消方案。" : "\n有限试算未找到保留全部既有列车的联动调整方案。若确有必要，可另点‘尝试取消既有列车’预览备选。")+"（达到搜索预算时不代表全局无解）。"
                        return
                    }
                }
            }
            var train=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:table)
            train.applyCategory(category)
            var doc=workspace.document
            if let adjustment {
                guard let adopted=ExistingTrainAdjustmentAdvice.applying(adjustment,proposed:train,to:doc) else {
                    message="既有列车调整方案复核未通过，未铺画。";return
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
                        if avoidConflicts {message=headwayMessage+"。"+advice;return}
                    }
                }else{
                    headwayMessage="线路事件记录不完整，分项间隔无法核查。"
                    if avoidConflicts { message=headwayMessage;return }
                }
            }
            if let rule=ruleForPreview,let index=doc.railways.firstIndex(where:{$0.id==rail.id}) {doc.railways[index].headwayRules=rule}
            let report=DiagramAnalysis.runningLineConflicts(in:doc,focusing:train.id)
            if avoidConflicts && (!report.validPeriod || report.count>0 || report.bufferViolations>0 || report.uncertain>0) {
                message="贪心候选进入运行线缓冲区或存在交叉，未生成。"+advice;return
            }
            headwayMessage += " · 连续运行线缓冲警报 \(report.bufferAlarms) 处，追踪约束不足 \(report.bufferViolations) 处"
            let details=report.details.filter{$0.firstID==train.id || $0.secondID==train.id}
            let pending=report.pending.filter{$0.firstID==train.id || $0.secondID==train.id}
            let total=table.first!.departureTime.clock!.forwardWithinPeriod(to:table.last!.arrivalTime.clock!,periodHours:periodHours)?.seconds ?? 0
            let shift = selectedShift ?? (clock.forwardWithinPeriod(to:table.first!.departureTime.clock!,periodHours:periodHours)?.seconds ?? 0)
            preview=Preview(train:train,docID:workspace.session.documentID,revision:workspace.session.revision,
                            same:details.filter{$0.kind == .same}.count,opposite:details.filter{$0.kind == .opposite}.count,
                            pending:pending.count,skipped:report.skipped+report.unbound,
                            truncated:report.details.count>=RunningLineReport.detailLimit || report.pending.count>=RunningLineReport.detailLimit,duration:total,departureShift:shift,adjustment:adjustment,advice:advice,headwayMessage:headwayMessage)
        } catch {message="排图未完成：\(error)"}
    }
}
