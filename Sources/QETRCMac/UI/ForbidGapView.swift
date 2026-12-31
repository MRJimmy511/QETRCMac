import SwiftUI

/// A manual, interval-scoped picker reached only from the existing editor.
struct ForbidGapView:View {
    @Environment(\.dismiss) private var dismiss
    let workspace:DiagramWorkspace
    let railwayID:UUID
    @State private var category="综合维修"
    @State private var leg:RailwayLeg?
    @State private var beforeID:String?
    @State private var afterID:String?
    @State private var search=""
    @State private var records=[ForbidGapDraft.Passage]()
    @State private var error=""
    @State private var gapError=""
    @State private var gap:ForbidGapDraft.Gap?
    @State private var revision:DocumentRevision?
    private var rail:Railway? { workspace.document.railways.first{$0.id==railwayID} }
    private var legs:[RailwayLeg] {
        guard let rail else{return []}
        return RailwayLeg.chain(rail.stations,down:true)+RailwayLeg.chain(rail.stations,down:false)
    }
    init(workspace:DiagramWorkspace) {
        self.workspace=workspace
        self.railwayID=workspace.activeRailway.id
        let stations=workspace.activeRailway.stations
        _leg=State(initialValue:(RailwayLeg.chain(stations,down:true)+RailwayLeg.chain(stations,down:false)).first)
    }
    private var visible:[ForbidGapDraft.Passage] {
        records.filter{$0.measured && (search.isEmpty || $0.number.localizedCaseInsensitiveContains(search) || $0.id==beforeID || $0.id==afterID)}
    }
    private func time(_ seconds:Int64)->String {
        guard let period=TrainTimeCalculations.periodSeconds(workspace.document.options.periodHours) else{return "—"}
        return TrainTimeCalculations.display(FourClockEnvelope.modulo(seconds,period))
    }
    private func label(_ p:ForbidGapDraft.Passage)->String {
        "\(p.number) · \(p.down ? "下行":"上行") · \(time(p.enter))–\(time(p.exit))"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("按两条运行线设置天窗").font(.title2.bold())
            Text("手动选定前后运行线，以两车在区间两端的实际时刻为边界，并核查两线之间没有其他列车穿越。").foregroundStyle(.secondary)
            Picker("天窗类别",selection:$category) {Text("综合维修").tag("综合维修");Text("综合施工").tag("综合施工")}.pickerStyle(.segmented)
            Picker("区间",selection:$leg) {
                Text("请选择").tag(Optional<RailwayLeg>.none)
                if let rail {
                    ForEach(legs,id:\.self) {item in
                        Text("\(rail.stations[item.from].name) → \(rail.stations[item.to].name)（\(ForbidGapDraft.shared(railway:rail,leg:item,category:category) ? "双向":(item.isDown ? "下行":"上行"))）").tag(Optional(item))
                    }
                }
            }
            TextField("搜索车次",text:$search).textFieldStyle(.roundedBorder)
            Picker("前车（左边界）",selection:$beforeID) {
                Text("请选择").tag(Optional<String>.none)
                ForEach(visible) {p in Text(label(p)).tag(Optional(p.id))}
            }
            Picker("后车（右边界）",selection:$afterID) {
                Text("请选择").tag(Optional<String>.none)
                ForEach(visible) {p in Text(label(p)).tag(Optional(p.id))}
            }
            if let gap=currentGap,let e=gap.window.fourClock {
                VStack(alignment:.leading,spacing:4) {
                    Text("起端 \(time(e.fromStart))–\(time(e.fromEnd))").font(.headline)
                    Text("终端 \(time(e.toStart))–\(time(e.toEnd))")
                    Text("保存精确至秒；旧版仅识别保守矩形范围。").font(.caption).foregroundStyle(.secondary)
                }
            } else if !message.isEmpty {Text(message).foregroundStyle(.orange)}
            Spacer()
            Divider()
            HStack {Button("取消"){dismiss()};Spacer();Button("添加天窗"){confirm()}.buttonStyle(.borderedProminent).disabled(currentGap==nil)}
        }.padding(20).frame(minWidth:620,minHeight:360)
        .onAppear{reload()}
        .onChange(of:leg){reload()}
        .onChange(of:category){reload()}
        .onChange(of:beforeID){refreshGap()}
        .onChange(of:afterID){refreshGap()}
    }
    private var currentGap:ForbidGapDraft.Gap? {revision==workspace.session.revision ? gap:nil}
    private var message:String {
        if !error.isEmpty{return error}
        if revision != workspace.session.revision{return "运行图已修改，请重新选择。"}
        return gapError
    }
    private func refreshGap() {
        gap=nil;gapError=""
        guard revision==workspace.session.revision,let rail,let leg,let beforeID,let afterID else{return}
        do {gap=try ForbidGapDraft.make(document:workspace.document,railway:rail,leg:leg,category:category,beforeID:beforeID,afterID:afterID)}
        catch {gapError=error.localizedDescription}
    }
    private func reload() {
        beforeID=nil;afterID=nil;records=[];error="";gap=nil;gapError=""
        revision=workspace.session.revision
        guard let rail,let leg else{return}
        do {records=try ForbidGapDraft.passages(document:workspace.document,railway:rail,leg:leg,category:category)}
        catch {self.error=error.localizedDescription}
    }
    private func confirm() {
        guard let leg,let beforeID,let afterID,let revision,
              workspace.commitForbidGap(railwayID:railwayID,revision:revision,leg:leg,category:category,beforeID:beforeID,afterID:afterID) else {
            error="方案已变化或空档复核失败，请重新选择。";return
        }
        dismiss()
    }
}
