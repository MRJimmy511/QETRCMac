import SwiftUI

/// Read-only matrix of all inferred through times, using the same directed
/// RailwayLeg keys as the plot. A missing observation is never fabricated.
struct FittedRulerOverview {
    struct Direction {
        let name: String
        let columns: [SidebarRuler]
        let legs: [RailwayLeg]
        let stations: [Station]

        func label(_ leg: RailwayLeg) -> String {
            stations[leg.from].name + " → " + stations[leg.to].name
        }
        func count(_ col: SidebarRuler) -> Int {
            legs.filter { col.seconds[$0] != nil }.count
        }
        func sum(_ col: SidebarRuler) -> Int {
            legs.compactMap { col.seconds[$0] }.reduce(0,+)
        }
        var tsv: String {
            let header = ([name + "区间（秒）"] + columns.map(\.name)).joined(separator:"\t")
            let lines = legs.map { leg in
                ([label(leg)] + columns.map { $0.seconds[leg].map(String.init) ?? "" }).joined(separator:"\t")
            }
            let coverage = (["覆盖区间"] + columns.map { "\(count($0))/\(legs.count)" }).joined(separator:"\t")
            let totals = (["覆盖段合计（秒）"] + columns.map { col in count(col) > 0 ? String(sum(col)) : "" }).joined(separator:"\t")
            return ([header]+lines+[coverage,totals]).joined(separator:"\n")
        }
    }

    let railway: Railway
    let rulers: [SidebarRuler]

    var directions: [Direction] {
        [true,false].compactMap { down in
            let legs = RailwayLeg.chain(railway.stations,down:down)
            let columns = rulers.filter { col in legs.contains { col.seconds[$0] != nil } }
            guard !columns.isEmpty else { return nil }
            return Direction(name:down ? "下行" : "上行",columns:columns,legs:legs,stations:railway.stations)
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
            Text(dir.name + " · " + String(dir.columns.count) + " 套标尺").font(.headline).padding(.vertical,5)
            Grid(alignment:.leading,horizontalSpacing:0,verticalSpacing:0) {
                GridRow {
                    cell("区间",width:260,header:true)
                    ForEach(dir.columns) { col in
                        cell(col.name,width:115,header:true)
                    }
                }.background(.quaternary)
                GridRow {
                    cell("覆盖区间数",width:260,header:true)
                    ForEach(dir.columns) { col in
                        cell("\(dir.count(col))/\(dir.legs.count)",width:115,header:true)
                    }
                }.background(Color.secondary.opacity(0.06))
                ForEach(Array(dir.legs.enumerated()),id:\.offset) { i,leg in
                    GridRow {
                        cell("\(i+1)  \(dir.label(leg))",width:260)
                        ForEach(dir.columns) { col in
                            cell(col.seconds[leg].map(String.init) ?? "—",width:115)
                                .foregroundStyle(col.seconds[leg] != nil ? Color.primary : Color.secondary)
                        }
                    }.background(i.isMultiple(of:2) ? Color.secondary.opacity(0.05) : Color.clear)
                }
                GridRow {
                    cell("覆盖段合计（秒）",width:260,header:true)
                    ForEach(dir.columns) { col in cell(String(dir.sum(col)),width:115,header:true) }
                }.background(.quaternary)
            }.textSelection(.enabled)
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("\(overview.railway.name) · 拟合标尺总表").font(.headline)
                Spacer()
                Button("复制总表（TSV）") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(overview.tsv,forType:.string)
                }
                .disabled(overview.directions.isEmpty)
            }
            Text("通通时分，单位秒；各方向分列，— 表示未推定，不表示0秒。")
                .font(.caption).foregroundStyle(.secondary)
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
