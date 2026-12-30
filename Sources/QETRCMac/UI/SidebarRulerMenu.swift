import SwiftUI

struct SidebarRulerMenu: View {
    let renderer: DiagramRenderer
    let state: WindowState
    @State private var overviewRail: Railway? = nil

    var body: some View {
        let rails = renderer.railways.filter { renderer.sidebarRulers[$0.id] != nil }
        Menu {
            ForEach(rails) { rail in
                if rails.count > 1 {
                    Menu(rail.name) { choices(rail) }
                } else { choices(rail) }
            }
        } label: {
            if let rail = rails.first, rails.count == 1, let current = renderer.sidebarRulers[rail.id] {
                let count = renderer.sidebarOptions[rail.id]?.filter { $0.title == current.title }.count ?? 0
                Text("\(current.title)（共\(count)套）｜\(current.name)")
            } else { Text("切换线路标尺") }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 255).controlSize(.small)
        .help("切换左侧通通时分，或查看拟合标尺总表；不改变文件标尺")
        .sheet(item:$overviewRail) { rail in
            if let study = renderer.studies[rail.id] {
                FittedRulerOverviewSheet(overview:.init(railway:rail,rulers:study.rulers))
            }
        }
    }

    @ViewBuilder private func choices(_ rail: Railway) -> some View {
        let all = renderer.sidebarOptions[rail.id] ?? []
        let count = RailwayLeg.chain(rail.stations,down:true).count + RailwayLeg.chain(rail.stations,down:false).count
        ForEach(all) { item in
            Button {
                state.sidebarChoices[rail.id] = item.id
            } label: {
                let label = "\(item.title) · \(item.name)（\(item.seconds.count)/\(count) 段）"
                if item.id == renderer.sidebarRulers[rail.id]?.id {
                    Label(label,systemImage:"checkmark")
                } else { Text(label) }
            }
        }
        if renderer.studies[rail.id] != nil {
            Divider()
            Button("查看拟合标尺总表…") { overviewRail = rail }
            Button("恢复文件标尺") {
                state.sidebarStudies[rail.id] = nil
                state.sidebarChoices[rail.id] = nil
            }
        }
    }
}
