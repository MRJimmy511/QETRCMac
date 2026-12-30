import SwiftUI

struct RulerPaintView: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    @State private var railID: UUID
    @State private var rulerID: UUID?
    @State private var number = ""
    @State private var category = "S"
    @State private var origin = ""
    @State private var destination = ""
    @State private var departure = "07:00:00"
    @State private var avoidConflicts = true
    @State private var gap = "180"
    @State private var clearance = "120"
    @State private var dwell: [String:String] = [:]
    @State private var search = ""
    @State private var preview: Preview?
    @State private var message = ""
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
        let changes: [String]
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
        !number.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && path.count >= 2 && selectedRuler != nil
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("输入车次与发车计划，自动计算到达时间").font(.headline)
            HStack {
                TextField("新车次号",text:$number).textFieldStyle(.roundedBorder).frame(width:175)
                TextField("列车类型",text:$category).textFieldStyle(.roundedBorder).frame(width:160)
                Picker("线路",selection:$railID) { ForEach(workspace.document.railways){ Text($0.name).tag($0.id) } }
            }
            HStack {
                Text("始发站")
                ExistingStationPicker(title:"始发站",current:origin,stations:names) { origin=$0; dwell=[:]; invalidate() }.frame(width:175)
                Text("终到站")
                ExistingStationPicker(title:"终到站",current:destination,stations:names.filter { $0 != origin }) { destination=$0; dwell=[:]; invalidate() }.frame(width:175)
                Text("出发")
                TextField("出发时刻",text:$departure).textFieldStyle(.roundedBorder).frame(width:115)
            }
            Picker("运行标尺",selection:$rulerID) {
                Text("请选择").tag(UUID?.none)
                ForEach(rail.rulers) { Text($0.name).tag(Optional($0.id)) }
            }
            HStack {
                Picker("排图方式",selection:$avoidConflicts) {
                    Text("固定时刻（仅按标尺）").tag(false)
                    Text("贪心排图（允许顺延）").tag(true)
                }.pickerStyle(.segmented).frame(width:390)
                if avoidConflicts {
                    Text("追踪间隔")
                    TextField("追踪秒数",text:$gap).textFieldStyle(.roundedBorder).frame(width:65)
                    Text("秒")
                }
                Spacer()
            }
            if avoidConflicts {
                HStack {
                        Text("车站间隔")
                        TextField("间隔秒数",text:$clearance).textFieldStyle(.roundedBorder).frame(width:60)
                        Text("秒")
                        Button("保存为线路规则") {
                            if let g=Int64(gap),let c=Int64(clearance) {
                                let rule=RailwayHeadwayRules(trackingSeconds:g,stationClearanceSeconds:c)
                                if rule.valid {workspace.setRailwayHeadwayRules(railwayID:railID,rules:rule);invalidate()}
                                else {message="车站间隔必须不大于追踪间隔，两项范围1–3600秒。"}
                            }
                        }
                    Button("高密度地铁（90/30）") {gap="90";clearance="30"}
                    Spacer()
                }
            }
            Text("只指定发车时刻。按方向和标尺计算终到，起终点及停车站计入相应起停附加；未勾选的中间站均通过。").font(.caption).foregroundStyle(.secondary)
            if rail.rulers.isEmpty { Text("该线路没有可排图的文件标尺，请先录入或生成标尺。").foregroundStyle(.orange) }
            if let preview {
                HStack {
                    Text("发车 \(time(preview.train.stops.first?.departureTime.seconds))")
                    if avoidConflicts { Text("顺延 \(preview.departureShift) 秒").foregroundColor(preview.departureShift == 0 ? Color.secondary : Color.orange) }
                    Text("终到 \(time(preview.train.stops.last?.arrivalTime.seconds))")
                    Text("用时 \(preview.duration/60)分\(preview.duration%60)秒").bold()
                    Spacer()
                    Button("返回调整") { invalidate() }
                }
                Text("\(avoidConflicts ? "贪心候选" : "理论时刻")预览：同向交叉 \(preview.same)、对向交叉 \(preview.opposite)、待核 \(preview.pending)\(preview.truncated ? "（明细截断，至少）" : "")。结果不代表具备实际开行条件。")
                    .font(.caption).foregroundStyle(preview.same+preview.opposite+preview.pending > 0 || preview.skipped > 0 ? .orange : .secondary)
                if !preview.changes.isEmpty {
                    VStack(alignment:.leading, spacing:3) {
                        Text("贪心排图调整了原定时分，请确认：").font(.caption.bold()).foregroundStyle(.orange)
                        ScrollView { VStack(alignment:.leading) { ForEach(preview.changes,id:\.self) { Text($0).font(.caption) } }.frame(maxWidth:.infinity, alignment:.leading) }.frame(maxHeight:85)
                    }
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
                    Button("确认生成列车") {
                        if workspace.commitRulerPaint(preview.train,documentID:preview.docID,revision:preview.revision) { dismiss() }
                        else { message="文档已变化或车次已存在，请重新预览。"; self.preview=nil }
                    }.buttonStyle(.borderedProminent)
                } else {
                    Button("预览排图") { prepare() }.disabled(!canPreview).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(minWidth:780,minHeight:580)
        .onChange(of:railID) { origin=""; destination=""; dwell=[:]; rulerID=rail.rulers.first?.id; gap=String((rail.headwayRules ?? .legacyDiagnostic).trackingSeconds);clearance=String((rail.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds); invalidate() }
        .onChange(of:number) { invalidate() }
        .onChange(of:category) { invalidate() }
        .onChange(of:departure) { invalidate() }
        .onChange(of:avoidConflicts) { invalidate() }
        .onChange(of:gap) { invalidate() }
        .onChange(of:clearance) { invalidate() }
        .onChange(of:rulerID) { invalidate() }
        .onChange(of:dwell) { invalidate() }
    }
    private struct Row: Identifiable { let index:Int; let stop:TimetableStop; var id:Int { index } }
    private func invalidate() { preview=nil; message="" }
    private func time(_ seconds:Int64?) -> String { seconds.map(TrainTimeCalculations.display) ?? "—" }
    private func prepare() {
        invalidate()
        let n=number.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !workspace.document.trains.contains(where:{$0.number==n}) else {message="车次已存在。";return}
        let periodHours=workspace.document.options.periodHours
        guard let clock=QETRCTimeCompatibility.parseEditor(departure,periodHours:periodHours),let ruler=selectedRuler else {message="请输入合法发车时刻并选择标尺。";return}
        var durations:[String:Int64]=[:]
        for (station,value) in dwell {
            guard let duration=Int64(value),duration>0 else {message="\(station) 的停站时间须为正整数秒。";return}
            durations[station]=duration
        }
        do {
            var table=try RulerDirectScheduler.generate(railway:rail,ruler:ruler,origin:origin,destination:destination,departure:clock,dwell:durations,periodHours:periodHours)
            let planned=table
            var changes:[String]=[]
            var advice=""
            var ruleForPreview:RailwayHeadwayRules?=rail.headwayRules ?? .legacyDiagnostic
            if avoidConflicts {
                guard let minGap=Int64(gap), minGap>0, minGap<=3600 else {message="最小事件间隔须为1–3600秒整数。";return}
                guard let c=Int64(clearance) else{message="车站间隔须为整数秒。";return}
                let rule=RailwayHeadwayRules(trackingSeconds:minGap,stationClearanceSeconds:c)
                guard rule.valid else{message="车站间隔必须不大于追踪间隔，两项范围1–3600秒。";return}
                ruleForPreview=rule
                var originalFits=false
                var trialDoc=workspace.document
                var trialRail=rail;trialRail.headwayRules=rule
                if let i=trialDoc.railways.firstIndex(where:{$0.id==rail.id}) {trialDoc.railways[i].headwayRules=rule}
                let proposed=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:planned)
                if let suggestion=RulerDepartureAdvice.suggest(document:workspace.document,railway:rail,table:planned,gapSeconds:minGap,headwayRules:rule) {
                    if suggestion.originalFeasible {
                        var checked=trialDoc;checked.trains.append(proposed)
                        let continuous=DiagramAnalysis.runningLineConflicts(in:checked,focusing:proposed.id)
                        let station=DiagramAnalysis.configuredHeadwayConflicts(in:checked,railway:trialRail,focusing:proposed.id)
                        originalFits=continuous.validPeriod && continuous.count==0 && continuous.bufferViolations==0 && continuous.uncertain==0 && station?.isEmpty==true &&
                            StationOperationPolicy.violations(document:trialDoc,railway:trialRail,table:planned).isEmpty
                        if originalFits {advice="贪心首个候选：原指定始发时间即可按标尺最快运行，未额外调整。"}
                        else {advice="原时刻通过事件初筛，但独立连续运行线校核未通过。"}
                    }
                    else {
                        func proposal(_ delta:Int64?)->String {
                            guard let delta,let shifted=clock.shifted(bySeconds:delta,periodHours:periodHours) else{return "30分钟内未找到"}
                            return "\(time(shifted.secondsSinceStart))（\(delta<0 ? "提前":"延后") \(abs(delta)) 秒）"
                        }
                        advice="发车微调建议（事件间隔初筛）：提前 \(proposal(suggestion.before))；延后 \(proposal(suggestion.after))。可返回调整后复验。"
                    }
                }
                if !originalFits {
                    if let suggestion=ExistingTrainAdjustmentAdvice.suggest(document:trialDoc,railway:trialRail,proposed:proposed) {
                        advice += "\n既有列车调整建议（不自动执行）：\(suggestion.train) 在 \(suggestion.station) 延长停车 \(suggestion.waitSeconds) 秒，出发 \(time(suggestion.oldDeparture)) → \(time(suggestion.newDeparture))，后续时刻等量顺延。两趟列车已通过本图间隔复核。"
                    } else {
                        advice += "\n有限试算未找到可单独延长既有一趟列车停车、同时满足本图约束的方案。"
                    }
                }
                if !originalFits {
                    let route=path
                    let configuration=Dictionary(uniqueKeysWithValues:route.compactMap{ index -> (Int,GreedyPaintEngine.StationConfig)? in
                        let name=rail.stations[index].name
                        guard let seconds=durations[name] else {return nil}
                        return (index,.init(stopSeconds:seconds))
                    })
                    let request=GreedyPaintEngine.Request(railway:rail,ruler:ruler,direction:route.first!<route.last! ? 0:1,
                        start:route.first!,end:route.last!,anchor:route.first!,anchorTime:clock,
                        localStarting:true,localTerminal:true,stations:configuration,gapSeconds:minGap,headwayRules:rule)
                    guard let result=GreedyPaintEngine(document:workspace.document,request:request)?.paint(),
                          result.status == .complete,
                          result.stops.map(\.station) == table.map(\.station) else {message="贪心排图未找到完整候选。"+(advice.isEmpty ? "可调整发车或间隔。":"\n"+advice);return}
                    // Legacy greedy may prolong a planned halt or introduce a
                    // technical halt. Display the difference; the user decides whether
                    // to accept it. Never silently turn it into a planned stop.
                    changes=RulerDepartureAdvice.dwellChanges(planned:planned,actual:result.stops,periodHours:periodHours) + RulerDepartureAdvice.runningChanges(planned:planned,actual:result.stops,periodHours:periodHours)
                    let restrictions=StationOperationPolicy.violations(document:workspace.document,railway:rail,table:result.stops)
                    guard restrictions.isEmpty else{message=restrictions.joined(separator:"；")+"。"+advice;return}
                    table=result.stops
                }
            }
            var train=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:table)
            train.applyCategory(category)
            var doc=workspace.document; doc.trains.append(train)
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
            let shift = clock.forwardWithinPeriod(to:table.first!.departureTime.clock!,periodHours:periodHours)?.seconds ?? 0
            preview=Preview(train:train,docID:workspace.session.documentID,revision:workspace.session.revision,
                            same:details.filter{$0.kind == .same}.count,opposite:details.filter{$0.kind == .opposite}.count,
                            pending:pending.count,skipped:report.skipped+report.unbound,
                            truncated:report.details.count>=RunningLineReport.detailLimit || report.pending.count>=RunningLineReport.detailLimit,duration:total,departureShift:shift,changes:changes,advice:advice,headwayMessage:headwayMessage)
        } catch {message="排图未完成：\(error)"}
    }
}
