import SwiftUI

struct RulerPaintView: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    @State private var railID: UUID
    @State private var rulerID: UUID?
    @State private var fittedStart = ""
    @State private var fittedStop = ""
    @State private var number = ""
    @State private var chosenCategory: String?
    @State private var editingType = false
    private var category: String { chosenCategory ?? TrainPrefix.newTrainType(for: number)?.rawValue ?? "未分类" }
    @State private var origin = ""
    @State private var destination = ""
    @State private var departure = "07:00:00"
    @State private var useDepartureWindow = false
    @State private var latestDeparture = "08:00:00"
    @State private var avoidMaintenance = true
    @State private var avoidConstruction = true
    @State private var solveMinutes = "2"
    @State private var unlimited = false
    @State private var warnDuration = false
    @State private var technicalWait = "00:00:00"
    @State private var maximumAdjustedTrains = "不限"
    @State private var draftRules:RailwayHeadwayRules?
    @State private var gap = "180"
    @State private var clearance = "120"
    @State private var dwell: [String:String] = [:]
    @State private var search = ""
    @State private var preview: RulerPaintPlanner.Preview?
    @State private var message = ""
    @State private var searchToken:UUID?
    @State private var progress: PaintProgress?
    @State private var searchWorker:Task<RulerPaintPlanner.Outcome,Never>?
    @State private var searchTask:Task<Void,Never>?
    private var isSearching:Bool {searchToken != nil}
    init(workspace: DiagramWorkspace) {
        self.workspace=workspace
        _railID=State(initialValue:workspace.activeRailway.id)
        _rulerID=State(initialValue:workspace.paintRulerOptions(on:workspace.activeRailway).first?.id)
        _gap=State(initialValue:String((workspace.activeRailway.headwayRules ?? .legacyDiagnostic).trackingSeconds))
        _clearance=State(initialValue:String((workspace.activeRailway.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds))
    }
    var rail: Railway { workspace.document.railways.first { $0.id == railID } ?? workspace.activeRailway }
    private var names: [String] { var seen=Set<String>(); return rail.stations.map(\.name).filter { seen.insert($0).inserted } }
    private var path: [Int] { RulerDirectScheduler.route(railway:rail,origin:origin,destination:destination) }
    private var stops: [String] { path.dropFirst().dropLast().map { rail.stations[$0].name } }
    private var options: [PaintRulerOption] {workspace.paintRulerOptions(on:rail)}
    private var selectedOption: PaintRulerOption? {options.first{$0.id==rulerID}}
    private var down:Bool? {path.count>=2 ? path[0] < path[path.count-1] : nil}
    private var missingFitted:[String] {selectedOption?.missing(on:rail,path:path) ?? []}
    private var selectedRuler: Ruler? {
        guard let option=selectedOption else{return nil}
        if let stored=option.stored{return stored}
        guard let down,let start=Int(fittedStart),let stop=Int(fittedStop),start>=0,stop>=0 else{return nil}
        return option.jointRuler(on:rail,direction:down,start:start,stop:stop)
    }
    private func refreshFittedAllowance() {
        guard let option=selectedOption,option.fitted != nil,let down else {fittedStart="";fittedStop="";return}
        fittedStart=option.allowances[down]?.start.map(String.init) ?? ""
        fittedStop=option.allowances[down]?.stop.map(String.init) ?? ""
    }
    private var canPreview: Bool {
        !editingType && !number.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && path.count >= 2 && selectedRuler != nil && missingFitted.isEmpty
    }
    var body: some View {
        let available = max(320, (NSScreen.main?.visibleFrame.height ?? 900) - 190)
        VStack(alignment:.leading,spacing:12) {
            ScrollView {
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
                ForEach(options) { Text($0.label).tag(Optional($0.id)) }
            }
            if let option=selectedOption,option.fitted != nil {
                if let down {
                    HStack {
                        Text(down ? "下行拟合附加" : "上行拟合附加")
                        Text("起附加")
                        TextField("起车秒数",text:$fittedStart).textFieldStyle(.roundedBorder).frame(width:95)
                        Text("秒　停附加")
                        TextField("停车秒数",text:$fittedStop).textFieldStyle(.roundedBorder).frame(width:95)
                        Text("秒")
                    }
                    Text("默认使用该方向已知列车的代表值或固定约束；空白表示不可辨识，须明确输入。").font(.caption).foregroundStyle(.secondary)
                    if !missingFitted.isEmpty {
                        Text("标尺缺少 \(missingFitted.count) 个所选区间："+missingFitted.prefix(5).joined(separator:"、")).foregroundStyle(.orange)
                    }
                } else {Text("选择起讫站后读取对应方向的拟合标尺和起停附加。").font(.caption).foregroundStyle(.secondary)}
            }
            HStack {
                Text("最小追踪间隔")
                TextField("追踪秒数",text:$gap).textFieldStyle(.roundedBorder).frame(width:65)
                Text("秒")
                Text("最小车站间隔")
                TextField("间隔秒数",text:$clearance).textFieldStyle(.roundedBorder).frame(width:60)
                Text("秒")
                Spacer()
            }
            HStack {
                Text("最多调整既有列车数")
                TextField("不限或非负整数",text:$maximumAdjustedTrains).textFieldStyle(.roundedBorder).frame(width:100)
                Text("趟（0 不调整）").foregroundStyle(.secondary)
                Spacer()
                Text("允许技术停车总时长")
                TextField("时:分:秒",text:$technicalWait).textFieldStyle(.roundedBorder).frame(width:115)
            }
            HStack {
                Text("求解时限（分钟）")
                TextField("正数",text:$solveMinutes).frame(width:85).disabled(unlimited)
                Toggle("不限时",isOn:$unlimited)
                Text("含建模和复核，可随时停止").foregroundStyle(.secondary)
            }
            Text("调整车数和技术停车均为 0 时只按标尺计算，不调整既有列车、不增加技术停车，仍检查冲突及间隔。新车与既有车新增技术停车共用预算，不必用完。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text("避让天窗")
                Toggle("综合维修",isOn:$avoidMaintenance)
                Toggle("综合施工",isOn:$avoidConstruction)
                Spacer()
            }
            Text("天窗选择与图上显示无关；客运停站及停车时长保持不变。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Toggle("在发车时间范围内搜索",isOn:$useDepartureWindow)
                Text(useDepartureWindow ? "最早发车" : "发车时刻")
                TextField("出发时刻",text:$departure).textFieldStyle(.roundedBorder).frame(width:115)
                if useDepartureWindow {
                    Text("最晚发车")
                    TextField("最晚发车时刻",text:$latestDeparture).textFieldStyle(.roundedBorder).frame(width:115)
                }
                Spacer()
            }
            Text(useDepartureWindow ? "在所选发车范围内搜索可行运行线；终到按标尺计算。" : "只指定发车时刻；终到按方向和标尺计算，未勾选的中间站默认通过。").font(.caption).foregroundStyle(.secondary)
            if options.isEmpty { Text("该线路没有有效文件或拟合标尺，请先录入或智能推定。").foregroundStyle(.orange) }
            }
            if let preview {
                Text(preview.canAdopt ? "确认排图方案" : "冲突预览 · 未通过约束复核，不能采纳").font(.title2.bold())
                Text("\(preview.train.number) · \(origin) → \(destination)").font(.headline)
                HStack {
                    Text("发车 \(time(preview.train.stops.first?.departureTime.seconds))")
                    Text(preview.departureShift < 0 ? "提前 \(-preview.departureShift) 秒" : "顺延 \(preview.departureShift) 秒").foregroundColor(preview.departureShift == 0 ? Color.secondary : Color.orange)
                    Text("终到 \(time(preview.train.stops.last?.arrivalTime.seconds))")
                    Text("用时 \(preview.duration/60)分\(preview.duration%60)秒").bold()
                    Spacer()
                    Button("返回调整") { invalidate() }
                }
                .font(.headline)
                Text("技术停车 \(TechnicalWaitBudget.display(preview.technicalWaitSeconds + (preview.adjustment?.extraWait ?? 0))) / \(technicalWait) · 新车附加耗时 \(preview.newTrainAdjustmentCost) 秒 · 总调整量 \(preview.totalAdjustment) 秒").font(.headline).monospacedDigit()
                Text("既有列车调整 \(preview.adjustment?.affectedCount ?? 0) / \(preview.maximumAdjustedTrains.map(String.init) ?? "不限") 趟").font(.headline).monospacedDigit()
                if let adjustment=preview.adjustment {
                    GroupBox {
                        VStack(alignment:.leading,spacing:10) {
                            HStack {
                                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                                Text("需要调整 \(adjustment.affectedCount) 趟既有列车").font(.headline)
                                Spacer()
                                Text("既有车调整量 \(adjustment.totalWait) 秒").monospacedDigit().fontWeight(.semibold)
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
                }
                if !preview.newTrainChanges.isEmpty {
                    GroupBox {
                        VStack(alignment:.leading,spacing:8) {
                            Text("新车技术停车分配").font(.headline)
                            Text("指定客运停站仅计延长的秒数，新增技术停车不办理客运。").font(.body)
                            ScrollView {VStack(alignment:.leading,spacing:6) {
                                ForEach(Array(preview.newTrainChanges.enumerated()),id:\.offset) { row in Text(row.element).font(.body).fixedSize(horizontal:false,vertical:true) }
                            }.frame(maxWidth:.infinity,alignment:.leading)}.frame(minHeight:55,maxHeight:155)
                        }.padding(5)
                    }
                }
                if !preview.canAdopt {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:5) {
                            ForEach(preview.reviewWarnings.indices,id:\.self) { i in
                                Text(preview.reviewWarnings[i]).fixedSize(horizontal:false,vertical:true)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(height:130).foregroundStyle(.red)
                } else {
                    if !preview.advice.isEmpty {
                        Text(preview.advice).font(.body).fixedSize(horizontal:false,vertical:true)
                    }
                    HStack(spacing:8) {
                        Image(systemName:preview.same+preview.opposite+preview.pending == 0 ? "checkmark.circle.fill":"exclamationmark.triangle.fill")
                        Text("同向交叉 \(preview.same) · 对向交叉 \(preview.opposite) · 待核 \(preview.pending)")
                            .font(.body.weight(.semibold))
                    }.foregroundStyle(preview.same+preview.opposite+preview.pending > 0 || preview.skipped > 0 ? Color.orange : Color.green)
                    if preview.skipped>0 {Text("未参与复核的无关记录：\(preview.skipped)").foregroundStyle(.orange)}
                    if !preview.headwayMessage.isEmpty {Text(preview.headwayMessage).font(.callout).fixedSize(horizontal:false,vertical:true)}
                    DisclosureGroup("冲突分析与复核明细") {
                        ScrollView {VStack(alignment:.leading,spacing:6) {
                            Text(preview.advice).font(.callout).fixedSize(horizontal:false,vertical:true)
                            Text("结果仅为运行图规划校核，不代表具备实际开行条件。\(preview.truncated ? "明细截断。":"")").font(.callout).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading)}.frame(maxHeight:125)
                    }
                }
                Table(Array(preview.train.stops.enumerated()).map { Row(index:$0.offset,stop:$0.element) }) {
                    TableColumn("车站") { Text($0.stop.station) }
                    TableColumn("到达") { Text(time($0.stop.arrivalTime.seconds)).monospacedDigit() }
                    TableColumn("出发") { Text(time($0.stop.departureTime.seconds)).monospacedDigit() }
                    TableColumn("性质") { row in Text(row.index == 0 ? "始发" : row.index == preview.train.stops.count-1 ? "终到" : row.stop.hasStop ? (row.stop.business ? "客运停车":"技术停车") : "通过") }
                }.frame(minHeight:220)
            } else {
                HStack {
                    Text("中间站停车计划 · 指定时长为下限").font(.headline)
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
                    }.frame(minHeight:220)
                }
            }
            if !message.isEmpty {
                ScrollView { Text(message).foregroundStyle(.red).font(.body).frame(maxWidth:.infinity,alignment:.leading) }
                    .frame(maxHeight:120)
            }
            }.frame(maxWidth:.infinity,alignment:.leading)
            }.disabled(isSearching)
            if let progress {
                TimelineView(.animation(minimumInterval:1,paused:!isSearching)) { _ in
                    Text(progress.summary).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Button("取消") { invalidate();dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let preview {
                    if preview.canAdopt {
                        Button("确定") {
                            if workspace.commitRulerPaint(preview,paintRules:draftRules) { dismiss() }
                            else { message="文档已变化、车次已存在或方案复核未通过，请重新预览。"; self.preview=nil }
                        }.buttonStyle(.borderedProminent)
                    }
                } else {
                    if isSearching {
                        Button("停止搜索") { progress?.stop() }
                    } else {
                        Button("预览排图") {
                            if unlimited || (PaintSearchBudget.parseMinutes(solveMinutes) ?? 0)>1800 {
                                warnDuration=true
                            } else { prepare() }
                        }.disabled(!canPreview).keyboardShortcut(.defaultAction)
                    }
                }
            }
        }.padding(20).frame(minWidth:780,minHeight:min(370,available),idealHeight:min(790,available),maxHeight:available)
        .alert("求解可能长时间占用计算资源",isPresented:$warnDuration) {
            Button("继续求解") {prepare()}
            Button("取消",role:.cancel) {}
        } message: {Text("可随时停止搜索。取得高质量方案后可能提前结束。")}
        .onChange(of:solveMinutes) {invalidate()}
        .onChange(of:unlimited) {invalidate()}
        .onChange(of:railID) { origin=""; destination=""; dwell=[:]; rulerID=options.first?.id; gap=String((rail.headwayRules ?? .legacyDiagnostic).trackingSeconds);clearance=String((rail.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds); invalidate() }
        .onChange(of:number) { invalidate() }
        .onChange(of:category) { invalidate() }
        .onChange(of:departure) { invalidate() }
        .onChange(of:useDepartureWindow) { invalidate() }
        .onChange(of:latestDeparture) { invalidate() }
        .onChange(of:avoidMaintenance) { invalidate() }
        .onChange(of:avoidConstruction) { invalidate() }
        .onChange(of:technicalWait) { invalidate() }
        .onChange(of:maximumAdjustedTrains) { invalidate() }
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
        .onChange(of:rulerID) { refreshFittedAllowance(); invalidate() }
        .onChange(of:down) { refreshFittedAllowance(); invalidate() }
        .onChange(of:options.map(\.id)) { if !options.contains(where:{$0.id==rulerID}) {rulerID=options.first?.id;refreshFittedAllowance();invalidate()} }
        .onChange(of:fittedStart) { invalidate() }
        .onChange(of:fittedStop) { invalidate() }
        .onChange(of:dwell) { invalidate() }
        .onDisappear { invalidate() }
    }
    private struct Row: Identifiable { let index:Int; let stop:TimetableStop; var id:Int { index } }
    private func invalidate() {
        progress=nil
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
        let rangeMode=useDepartureWindow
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
        guard let waitLimit=TechnicalWaitBudget.parse(technicalWait) else {message="技术停车总时长请按时:分:秒输入（例如 05:00:00）。";return}
        let cap:Int?
        let value=maximumAdjustedTrains.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.isEmpty || value=="不限" {cap=nil}
        else {
            guard value.utf8.allSatisfy({(48...57).contains($0)}),let number=Int(value),number>=0 else {message="最多调整既有列车数必须为非负整数或不限。";return}
            cap=number
        }
        guard let minGap=Int64(gap),minGap>0,minGap<=3600 else {message="最小追踪间隔须为1–3600秒整数。";return}
        guard let c=Int64(clearance) else{message="最小车站间隔须为整数秒。";return}
        let rule=RailwayHeadwayRules(trackingSeconds:minGap,stationClearanceSeconds:c)
        guard rule.valid else{message="两项间隔各须为 1–3600 秒。";return}
        var rail=self.rail
        let existing=rail.headwayRules ?? .legacyDiagnostic
        guard minGap>=existing.trackingSeconds,c>=existing.stationClearanceSeconds else{message="排图不能降低线路既有间隔。如需调小，请先在线路事件中明确配置。";return}
        draftRules = rule == existing ? nil : rule
        rail.headwayRules=rule
        let seconds = unlimited ? nil : PaintSearchBudget.parseMinutes(solveMinutes)
        guard unlimited || seconds != nil else {message="求解时限请填写正数（分钟）。";return}
        let tracking=PaintProgress()
        progress=tracking
        let request=RulerPaintPlanner.Request(document:workspace.document,rail:rail,ruler:ruler,documentID:workspace.session.documentID,revision:workspace.session.revision,number:n,category:category,origin:origin,destination:destination,departure:departure,latestDeparture:latestDeparture,clock:clock,rangeMode:rangeMode,avoidConflicts:true,searchLimit:searchLimit,durations:durations,priority:.joint,technicalWaitLimit:waitLimit,maximumAdjustedTrains:cap,forbidSelection:.init(maintenance:avoidMaintenance,construction:avoidConstruction),solveSeconds:seconds,progress:tracking)
        let token=UUID();searchToken=token
        let worker=Task.detached(priority:.userInitiated) { defer { tracking.finish() }; return CPSATPaintPlanner.preview(request) }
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
