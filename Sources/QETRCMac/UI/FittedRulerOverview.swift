import SwiftUI

/// Read-only matrix of all inferred through times, using the same directed
/// RailwayLeg keys as the plot. A missing observation is never fabricated.
struct FittedRulerOverview {
    struct Direction {
        let name: String
        let columns: [SidebarRuler]
        let legs: [RailwayLeg]
        let stations: [Station]
        let showSource: Bool
        let showAdditions: Bool

        func label(_ leg: RailwayLeg) -> String {
            stations[leg.from].name + " → " + stations[leg.to].name
        }
        func name(_ col: SidebarRuler) -> String {
            showSource ? col.title + " · " + col.name : col.name
        }
        func value(_ col: SidebarRuler, _ leg: RailwayLeg, missing: String = "—") -> String {
            guard let seconds = col.seconds[leg] else { return missing }
            guard showAdditions else { return String(seconds) }
            if let extra = col.additions[leg] {
                return "\(seconds) / \(extra.start) / \(extra.stop)"
            }
            return "\(seconds) / — / —"
        }
        func count(_ col: SidebarRuler) -> Int {
            legs.filter { col.seconds[$0] != nil }.count
        }
        func sum(_ col: SidebarRuler) -> Int {
            legs.compactMap { col.seconds[$0] }.reduce(0,+)
        }
        var tsv: String {
            let header = ([name + "区间（秒）"] + columns.map { name($0) }).joined(separator:"\t")
            let lines = legs.map { leg in
                ([label(leg)] + columns.map { value($0,leg,missing:"") }).joined(separator:"\t")
            }
            let coverage = (["覆盖区间"] + columns.map { "\(count($0))/\(legs.count)" }).joined(separator:"\t")
            let totals = (["覆盖段合计（秒）"] + columns.map { col in count(col) > 0 ? String(sum(col)) : "" }).joined(separator:"\t")
            return ([header]+lines+[coverage,totals]).joined(separator:"\n")
        }
    }

    let railway: Railway
    let rulers: [SidebarRuler]
    var showSource = false
    var showAdditions = false

    static func catalog(railway:Railway, fitted:[SidebarRuler], includeFile:Bool = true, includeFitted:Bool = true, showAdditions:Bool = false) -> Self {
        let stored = includeFile ? SidebarRuler.stored(on:railway).map {
            SidebarRuler(id:$0.id,title:"文件",name:$0.name,seconds:$0.seconds,additions:$0.additions)
        } : []
        let study = includeFitted ? fitted.map {
            SidebarRuler(id:$0.id,title:"拟合",name:$0.name,seconds:$0.seconds,additions:$0.additions)
        } : []
        return .init(railway:railway,rulers:stored+study,showSource:true,showAdditions:showAdditions)
    }
    var directions: [Direction] {
        [true,false].compactMap { down in
            let legs = RailwayLeg.chain(railway.stations,down:down)
            let columns = rulers.filter { col in legs.contains { col.seconds[$0] != nil } }
            guard !columns.isEmpty else { return nil }
            return Direction(name:down ? "下行" : "上行",columns:columns,legs:legs,stations:railway.stations,showSource:showSource,showAdditions:showAdditions)
        }
    }
    var tsv: String { directions.map(\.tsv).joined(separator:"\n\n") }
}

struct FittedRulerOverviewView: View {
    let overview: FittedRulerOverview

    private func cell(_ value: String, width: CGFloat, header: Bool = false) -> some View {
        Text(value)
            .font(header ? .callout.weight(.semibold) : .callout)
            .monospacedDigit()
            .lineLimit(2)
            .frame(width:width, alignment:.leading)
            .frame(minHeight:28, alignment:.leading)
            .padding(.horizontal,6)
    }

    private func grid(_ dir: FittedRulerOverview.Direction) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(dir.name + " · 本方向 " + String(dir.columns.count) + " 套标尺").font(.headline).padding(.vertical,5)
            Grid(alignment:.leading,horizontalSpacing:0,verticalSpacing:0) {
                GridRow {
                    cell("区间",width:260,header:true)
                    ForEach(dir.columns) { col in
                        cell(dir.name(col),width:dir.showAdditions ? 150 : 115,header:true)
                    }
                }.background(.quaternary)
                GridRow {
                    cell("覆盖区间数",width:260,header:true)
                    ForEach(dir.columns) { col in
                        cell("\(dir.count(col))/\(dir.legs.count)",width:dir.showAdditions ? 150 : 115,header:true)
                    }
                }.background(Color.secondary.opacity(0.06))
                ForEach(Array(dir.legs.enumerated()),id:\.offset) { i,leg in
                    GridRow {
                        cell("\(i+1)  \(dir.label(leg))",width:260)
                        ForEach(dir.columns) { col in
                            cell(dir.value(col,leg),width:dir.showAdditions ? 150 : 115)
                                .foregroundStyle(col.seconds[leg] != nil ? Color.primary : Color.secondary)
                        }
                    }.background(i.isMultiple(of:2) ? Color.secondary.opacity(0.05) : Color.clear)
                }
                GridRow {
                    cell("覆盖段合计（秒）",width:260,header:true)
                    ForEach(dir.columns) { col in cell(String(dir.sum(col)),width:dir.showAdditions ? 150 : 115,header:true) }
                }.background(.quaternary)
            }.textSelection(.enabled)
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("\(overview.railway.name) · \(overview.showSource ? "标尺总表" : "拟合标尺总表")").font(.headline)
                Spacer()
                Button("复制总表（TSV）") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(overview.tsv,forType:.string)
                }
                .disabled(overview.directions.isEmpty)
            }
            Text("合计 \(overview.rulers.count) 套不同标尺；双向标尺在上下行各显示一次，单向标尺仅在所属方向显示。").font(.caption).foregroundStyle(.secondary)
            Text(overview.showAdditions ? "通通 / 起车 / 停车（秒）；拟合项显示排图代表值；逐车附加见完整报告。— 表示缺测，不表示0秒。" : "通通时分，单位秒；各方向分列，— 表示缺测，不表示0秒。")
                .font(.caption).foregroundStyle(.secondary)
            if overview.directions.isEmpty {
                Text("当前选择没有可查看的标尺。").foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            ScrollView([.horizontal,.vertical]) {
                VStack(alignment:.leading,spacing:18) {
                    ForEach(overview.directions,id:\.name) { dir in grid(dir) }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
}

struct FittedRulerOverviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let overview: FittedRulerOverview
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            FittedRulerOverviewView(overview:overview)
            Divider()
            HStack { Spacer(); Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(minWidth:850,minHeight:520,idealHeight:650)
    }
}


/// One menu entrance, two independent data sources. The catalog is read-only
/// and does not change document rulers. Sidebar switching is explicit.
struct RulerCatalogSheet: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    @State private var railwayID: UUID
    @State private var source = 0
    @State private var showAdditions = false

    init(workspace:DiagramWorkspace) {
        self.workspace = workspace
        _railwayID = State(initialValue:workspace.activeRailway.id)
    }
    var body: some View {
        let rail = workspace.document.railways.first { $0.id == railwayID } ?? workspace.activeRailway
        let study = workspace.windowState.currentRulerStudy(railwayID:rail.id,documentID:workspace.session.documentID,revision:workspace.session.revision)
        let fitted = study?.rulers.map { model -> SidebarRuler in
            var result=model
            for leg in model.seconds.keys {
                if let pair=study?.paintAllowances[model.id]?[leg.isDown],let a=pair.start,let b=pair.stop {
                    result.additions[leg] = .init(start:a,stop:b)
                }
            }
            return result
        } ?? []
        let stored = SidebarRuler.stored(on:rail)
        VStack(alignment:.leading,spacing:12) {
            Text("查看标尺").font(.title2.bold())
            HStack {
                Picker("线路",selection:$railwayID) {
                    ForEach(workspace.document.railways) { Text($0.name).tag($0.id) }
                }
                Picker("标尺来源",selection:$source) {
                    Text("全部（\(stored.count+fitted.count)）").tag(0)
                    Text("文件（\(stored.count)）").tag(1)
                    Text("拟合（\(fitted.count)）").tag(2)
                }.pickerStyle(.segmented).frame(width:340)
                Toggle("显示起停附加",isOn:$showAdditions)
            }
            if stored.isEmpty { Text("无文件标尺；拟合标尺也可直接用于自动排图。").foregroundStyle(.secondary).font(.caption) }
            if fitted.isEmpty { Text("当前线路尚无有效拟合结果；已有文件标尺可直接使用。").foregroundStyle(.secondary).font(.caption) }
            FittedRulerOverviewView(overview:.catalog(railway:rail,fitted:fitted,includeFile:source != 2,includeFitted:source != 1,showAdditions:showAdditions))
            Divider()
            HStack {
                Menu("在左栏显示标尺") {
                    if !stored.isEmpty {
                        Section("文件标尺") {
                            ForEach(stored) { item in
                                Button(item.name) {
                                    workspace.windowState.sidebarStudies[rail.id] = nil
                                    workspace.windowState.sidebarChoices[rail.id] = item.id
                                    workspace.windowState.sideTablesCollapsed = false
                                    workspace.status = "左栏已显示文件标尺：\(item.name)"
                                }
                            }
                        }
                    }
                    if let study, !fitted.isEmpty {
                        Section("拟合标尺") {
                            ForEach(fitted) { item in
                                Button(item.name) {
                                    workspace.windowState.sidebarStudies[rail.id] = study
                                    workspace.windowState.sidebarChoices[rail.id] = item.id
                                    workspace.windowState.sideTablesCollapsed = false
                                    workspace.status = "左栏已显示拟合标尺：\(item.name)"
                                }
                            }
                        }
                    }
                }.disabled(stored.isEmpty && fitted.isEmpty)
                if !fitted.isEmpty {
                    Button("生成文件标尺") {
                        if workspace.persistFittedPaintRulers(on:rail) { dismiss() }
                    }.disabled(!workspace.paintRulerOptions(on:rail).contains{$0.fitted != nil && $0.materialize(on:rail) != nil})
                    .help("仅将起停附加已知的拟合标尺写入当前文档；缺段不补造，文件仍须手动保存。")
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(minWidth:1050,minHeight:580,idealHeight:690)
    }
}
