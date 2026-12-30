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
    @State private var priority:RulerPaintPlanner.Priority = .originalGraph
    @State private var gap = "180"
    @State private var clearance = "120"
    @State private var dwell: [String:String] = [:]
    @State private var search = ""
    @State private var preview: RulerPaintPlanner.Preview?
    @State private var message = ""
    @State private var searchToken:UUID?
    @State private var searchWorker:Task<RulerPaintPlanner.Outcome,Never>?
    @State private var searchTask:Task<Void,Never>?
    private var isSearching:Bool {searchToken != nil}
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
            if preview == nil {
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
            if avoidConflicts {
                HStack {
                    Text("排图优先级")
                    Picker("排图优先级",selection:$priority) {
                        ForEach(RulerPaintPlanner.Priority.allCases,id:\.self) {Text($0.title).tag($0)}
                    }.labelsHidden().pickerStyle(.segmented).frame(width:300)
                    Spacer()
                }
                Text(priority == .originalGraph ? "既有时刻不变；必要时调整新车发车及技术停车。":"保持新车的指定停站、停车时间及区间时分；必要时联动调整既有车。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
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
            Text(avoidConflicts && useDepartureWindow ? "在所选发车范围内搜索可行运行线；终到按标尺计算。" : "只指定发车时刻。按方向和标尺计算终到，起终点及停车站计入相应起停附加；未勾选的中间站均通过。").font(.caption).foregroundStyle(.secondary)
            if rail.rulers.isEmpty { Text("该线路没有可排图的文件标尺，请先录入或生成标尺。").foregroundStyle(.orange) }
            }
            if let preview {
                Text("确认排图方案").font(.title2.bold())
                Text("\(preview.train.number) · \(origin) → \(destination)"+(avoidConflicts ? " · \(preview.priority.title)":"")).font(.headline)
                HStack {
                    Text("发车 \(time(preview.train.stops.first?.departureTime.seconds))")
                    if avoidConflicts { Text(preview.departureShift < 0 ? "提前 \(-preview.departureShift) 秒" : "顺延 \(preview.departureShift) 秒").foregroundColor(preview.departureShift == 0 ? Color.secondary : Color.orange) }
                    Text("终到 \(time(preview.train.stops.last?.arrivalTime.seconds))")
                    Text("用时 \(preview.duration/60)分\(preview.duration%60)秒").bold()
                    Spacer()
                    Button("返回调整") { invalidate() }
                }
                .font(.headline)
                if let adjustment=preview.adjustment {
                    GroupBox {
                        VStack(alignment:.leading,spacing:10) {
                            HStack {
                                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                                Text("需要调整 \(adjustment.affectedCount) 趟既有列车").font(.headline)
                                Spacer()
                                Text("总调整量 \(adjustment.totalWait) 秒").monospacedDigit().fontWeight(.semibold)
                            }
                            ScrollView {
                                VStack(alignment:.leading,spacing:12) {
                                    ForEach(adjustment.adjustments,id:\.trainID) { item in
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(item.train).font(.headline).foregroundStyle(.primary)
                                            Text(item.summary).font(.body).fixedSize(horizontal:false,vertical:true)
                                        }.frame(maxWidth:.infinity,alignment:.leading)
                                        if item.trainID != adjustment.adjustments.last?.trainID {Divider()}
                                    }
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.frame(minHeight:65,maxHeight:adjustment.affectedCount>2 ? 205:145)
                            Text("确定后同时应用既有列车调整和新增运行线，可一次撤销；文件 → 保存才写入文件。")
                                .font(.callout).foregroundStyle(.primary).fixedSize(horizontal:false,vertical:true)
                        }.padding(5)
                    }
                } else if !preview.newTrainChanges.isEmpty {
                    GroupBox {
                        VStack(alignment:.leading,spacing:8) {
                            Text("原图优先：既有列车时刻不变").font(.headline)
                            Text("新车运行计划调整如下，请确认：").font(.body)
                            ScrollView {VStack(alignment:.leading,spacing:6) {
                                ForEach(Array(preview.newTrainChanges.enumerated()),id:\.offset) { row in Text(row.element).font(.body).fixedSize(horizontal:false,vertical:true) }
                            }.frame(maxWidth:.infinity,alignment:.leading)}.frame(minHeight:55,maxHeight:155)
                        }.padding(5)
                    }
                } else if !preview.advice.isEmpty {
                    Text(preview.advice).font(.body).fixedSize(horizontal:false,vertical:true)
                }
                HStack(spacing:8) {
                    Image(systemName:preview.same+preview.opposite+preview.pending == 0 ? "checkmark.circle.fill":"exclamationmark.triangle.fill")
                    Text("同向交叉 \(preview.same) · 对向交叉 \(preview.opposite) · 待核 \(preview.pending)")
                        .font(.body.weight(.semibold))
                }.foregroundStyle(preview.same+preview.opposite+preview.pending > 0 || preview.skipped > 0 ? Color.orange : Color.green)
                if !preview.headwayMessage.isEmpty {Text(preview.headwayMessage).font(.callout).fixedSize(horizontal:false,vertical:true)}
                DisclosureGroup("冲突分析与复核明细") {
                    ScrollView {VStack(alignment:.leading,spacing:6) {
                        Text(preview.advice).font(.callout).fixedSize(horizontal:false,vertical:true)
                        Text("结果仅为运行图规划校核，不代表具备实际开行条件。\(preview.truncated ? "明细截断。":"")").font(.callout).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)}.frame(maxHeight:125)
                }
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
                ScrollView { Text(message).foregroundStyle(.red).font(.body).frame(maxWidth:.infinity,alignment:.leading) }
                    .frame(maxHeight:120)
            }
            if isSearching {
                HStack(spacing:8) {
                    ProgressView().controlSize(.small)
                    Text("正在搜索发车时刻与既有列车调整方案…").font(.body.weight(.medium))
                }.foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("取消") { invalidate();dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let preview {
                    Button("确定") {
                        if workspace.commitRulerPaint(preview.train,documentID:preview.docID,revision:preview.revision,adjustmentPlan:preview.adjustment) { dismiss() }
                        else { message="文档已变化、车次已存在或方案复核未通过，请重新预览。"; self.preview=nil }
                    }.buttonStyle(.borderedProminent)
                } else {
                    if isSearching {
                        Button("停止搜索") { invalidate();message="已停止搜索，运行图未改变。" }
                    } else {
                        Button("预览排图") { prepare() }.disabled(!canPreview).keyboardShortcut(.defaultAction)
                    }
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
        .onChange(of:priority) { invalidate() }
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
        .onDisappear { invalidate() }
    }
    private struct Row: Identifiable { let index:Int; let stop:TimetableStop; var id:Int { index } }
    private func invalidate() {
        searchWorker?.cancel();searchTask?.cancel();searchWorker=nil;searchTask=nil;searchToken=nil
        preview=nil;message=""
    }
    private func time(_ seconds:Int64?) -> String { seconds.map(TrainTimeCalculations.display) ?? "—" }
    private func prepare() {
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
        if avoidConflicts {
            guard let minGap=Int64(gap), minGap>0, minGap<=3600 else {message="最小事件间隔须为1–3600秒整数。";return}
            guard let c=Int64(clearance) else{message="车站间隔须为整数秒。";return}
            let rule=RailwayHeadwayRules(trackingSeconds:minGap,stationClearanceSeconds:c)
            guard rule.valid else{message="车站间隔必须不大于追踪间隔，两项范围1–3600秒。";return}
            guard workspace.synchronizePaintHeadwayRules(railwayID:railID,rules:rule) else {message="无法应用线路间隔规则，未开始排图。";return}
        }
        let request=RulerPaintPlanner.Request(document:workspace.document,rail:rail,ruler:ruler,documentID:workspace.session.documentID,revision:workspace.session.revision,number:n,category:category,origin:origin,destination:destination,departure:departure,latestDeparture:latestDeparture,clock:clock,rangeMode:rangeMode,avoidConflicts:avoidConflicts,searchLimit:searchLimit,durations:durations,priority:priority)
        let token=UUID();searchToken=token
        let worker=Task.detached(priority:.userInitiated) { RulerPaintPlanner.compute(request) }
        searchWorker=worker
        searchTask=Task { @MainActor in
            let outcome=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard !Task.isCancelled,searchToken==token else{return}
            searchWorker=nil;searchTask=nil;searchToken=nil
            guard workspace.session.documentID==request.documentID,workspace.session.revision==request.revision else{message="文档已变化，请重新预览。";return}
            switch outcome {
            case .preview(let result):preview=result
            case .failure(let error):message=error
            case .cancelled:message="已停止搜索，运行图未改变。"
            }
        }
    }
}
