import SwiftUI

private func trackLabel(_ count: Int) -> String {
    switch count {
    case 1: "单线"
    case 2: "双线"
    default: "\(count) 线"
    }
}

struct RailwayTrackSummary: View {
    let workspace: DiagramWorkspace
    @State private var pending: Int?

    var body: some View {
        let stations = workspace.activeRailway.stations.dropFirst()
        let counts = Dictionary(grouping: stations, by: { $0.previousTrackCount ?? 0 }).mapValues(\.count)
        if !stations.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("区间正线数").fontWeight(.medium)
                    Spacer()
                    Menu("全线统一设置") {
                        ForEach(1...6, id: \.self) { count in
                            Button(trackLabel(count)) { pending = count }
                                .disabled(counts[count] == stations.count)
                        }
                    }.fixedSize()
                }
                Text(counts.keys.sorted().map {
                    "\($0 == 0 ? "未设置" : trackLabel($0)) \(counts[$0]!) 段"
                }.joined(separator: " · "))
                Text("可在下方各站单独设置前一区间。单线检查所有交叉，双线只查同向，三线及以上不判交叉冲突。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout)
            .alert("统一设置全线正线数？", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), presenting: pending) { count in
                Button("取消", role: .cancel) {}
                Button("应用到全线") { workspace.setMainTracks(count) }
            } message: { count in
                Text("将「\(workspace.activeRailway.name)」全部 \(stations.count) 个区间设为\(trackLabel(count))，覆盖原有分段设置。此操作可撤销。")
            }
        }
    }
}

struct IntervalTrackPicker: View {
    let workspace: DiagramWorkspace
    let index: Int

    var body: some View {
        let stations = workspace.activeRailway.stations
        if index > 0 && stations.indices.contains(index) {
            let name = "\(stations[index-1].name) — \(stations[index].name)"
            HStack {
                Text(name).lineLimit(2).help(name)
                Spacer()
                Picker("正线数", selection: Binding(
                    get: { stations[index].previousTrackCount },
                    set: { workspace.setMainTracks($0, endingAt: index) }
                )) {
                    Text("未设置").tag(Int?.none)
                    ForEach(1...6, id: \.self) { Text(trackLabel($0)).tag(Optional($0)) }
                    if let n = stations[index].previousTrackCount, n > 6 {
                        Text(trackLabel(n)).tag(Optional(n))
                    }
                }.fixedSize().accessibilityLabel("\(name) 正线数")
            }.font(.callout)
        }
    }
}
