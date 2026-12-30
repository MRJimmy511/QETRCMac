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
    @State private var gap = "360"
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
    }
    init(workspace: DiagramWorkspace) {
        self.workspace=workspace
        _railID=State(initialValue:workspace.activeRailway.id)
        _rulerID=State(initialValue:workspace.activeRailway.rulers.first?.id)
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
                    Text("最小事件间隔")
                    TextField("秒数",text:$gap).textFieldStyle(.roundedBorder).frame(width:65)
                    Text("秒")
                }
                Spacer()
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
            Divider()
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Text(message).foregroundStyle(.red).font(.caption)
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
        .onChange(of:railID) { origin=""; destination=""; dwell=[:]; rulerID=rail.rulers.first?.id; invalidate() }
        .onChange(of:number) { invalidate() }
        .onChange(of:category) { invalidate() }
        .onChange(of:departure) { invalidate() }
        .onChange(of:avoidConflicts) { invalidate() }
        .onChange(of:gap) { invalidate() }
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
            if avoidConflicts {
                guard let minGap=Int64(gap), minGap>0, minGap<=3600 else {message="最小事件间隔须为1–3600秒整数。";return}
                let route=path
                let configuration=Dictionary(uniqueKeysWithValues:route.compactMap{ index -> (Int,GreedyPaintEngine.StationConfig)? in
                    let name=rail.stations[index].name
                    guard let seconds=durations[name] else {return nil}
                    return (index,.init(stopSeconds:seconds))
                })
                let request=GreedyPaintEngine.Request(railway:rail,ruler:ruler,direction:route.first!<route.last! ? 0:1,
                    start:route.first!,end:route.last!,anchor:route.first!,anchorTime:clock,
                    localStarting:true,localTerminal:true,stations:configuration,gapSeconds:minGap)
                guard let result=GreedyPaintEngine(document:workspace.document,request:request)?.paint(),
                      result.status == .complete,
                      result.stops.map(\.station) == table.map(\.station) else {message="贪心排图未找到完整候选；可调整发车或间隔，或查看固定时刻理论方案。";return}
                // Greedy may prolong a planned halt or introduce a technical halt.
                // This workflow never silently changes the requested stop plan.
                guard result.stops.dropFirst().dropLast().allSatisfy({ stop in
                    guard let arrival=stop.arrivalTime.clock,let departure=stop.departureTime.clock else {return false}
                    return arrival.forwardWithinPeriod(to:departure,periodHours:periodHours)?.seconds == (durations[stop.station] ?? 0)
                }) else {message="贪心候选会改变指定的停站计划；未生成。请调整发车条件。";return}
                // A zero-dwell technical stop still consumes start/stop allowances.
                // Compare to the same directed ruler at the actual departure, not merely dwell.
                guard let actualDeparture=result.stops.first?.departureTime.clock,
                      let expected=try? RulerDirectScheduler.generate(railway:rail,ruler:ruler,origin:origin,destination:destination,departure:actualDeparture,dwell:durations,periodHours:periodHours),
                      zip(result.stops,expected).allSatisfy({ a,b in
                          a.arrivalTime.seconds == b.arrivalTime.seconds && a.departureTime.seconds == b.departureTime.seconds
                      }) else {message="贪心候选需要额外启停或停站；未生成，请调整发车时刻或间隔。";return}
                table=result.stops
            }
            var train=Train(number:n,category:category,origin:origin,destination:destination,color:.accentColor,stops:table)
            train.applyCategory(category)
            var doc=workspace.document; doc.trains.append(train)
            let report=DiagramAnalysis.runningLineConflicts(in:doc)
            let details=report.details.filter{$0.firstID==train.id || $0.secondID==train.id}
            let pending=report.pending.filter{$0.firstID==train.id || $0.secondID==train.id}
            let total=table.first!.departureTime.clock!.forwardWithinPeriod(to:table.last!.arrivalTime.clock!,periodHours:periodHours)?.seconds ?? 0
            let shift = clock.forwardWithinPeriod(to:table.first!.departureTime.clock!,periodHours:periodHours)?.seconds ?? 0
            preview=Preview(train:train,docID:workspace.session.documentID,revision:workspace.session.revision,
                            same:details.filter{$0.kind == .same}.count,opposite:details.filter{$0.kind == .opposite}.count,
                            pending:pending.count,skipped:report.skipped+report.unbound,
                            truncated:report.details.count>=RunningLineReport.detailLimit || report.pending.count>=RunningLineReport.detailLimit,duration:total,departureShift:shift)
        } catch {message="排图未完成：\(error)"}
    }
}
