import SwiftUI

private func trackLabel(_ count: Int) -> String {
    switch count {
    case 1: "单线"
    case 2: "双线"
    default: "\(count) 线"
    }
}

struct StationMileageField: View {
    let workspace: DiagramWorkspace
    let index: Int

    var body: some View {
        let stations = workspace.activeRailway.stations
        if stations.indices.contains(index), let label = stations[index].mileageLabel {
            Text(label).foregroundStyle(.secondary).fixedSize()
            TextField(label, value: Binding(
                get: { stations[index].displayedMileage },
                set: { value in
                    guard value.isFinite, value != stations[index].displayedMileage else { return }
                    if stations[index].direction == 2 {
                        workspace.updateStation(at: index, counter: value)
                    } else {
                        workspace.updateStation(at: index, kilometer: value)
                    }
                }
            ), format: .number.grouping(.never).precision(.fractionLength(1...3)))
            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 88)
            .accessibilityLabel("\(stations[index].name) \(label)（km）")
            Text("km").foregroundStyle(.secondary)
        }
    }
}

struct RailwayTrackSummary: View {
    let workspace: DiagramWorkspace
    let intervals: [Int: RailwayTrackGroup]
    @State private var pending: Int?

    var body: some View {
        let stations = workspace.activeRailway.stations
        let counts = Dictionary(grouping: intervals.values, by: { $0.tracks(stations) }).mapValues(\.count)
        if !intervals.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("区间正线数").fontWeight(.medium)
                    Spacer()
                    Menu("全线统一设置") {
                        ForEach(1...6, id: \.self) { count in
                            Button(trackLabel(count)) { pending = count }
                                .disabled(counts[.value(count)] == intervals.count)
                        }
                    }.fixedSize()
                }
                Text(counts.map { key, count in
                    switch key {
                    case .mixed: "上下行不同 \(count) 段"
                    case .value(let n): "\(n.map(trackLabel) ?? "未设置") \(count) 段"
                    }
                }.sorted().joined(separator: " · "))
                Text("单线检查所有交叉，双线只查同向，三线及以上不判交叉冲突。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout)
            .alert("统一设置全线正线数？", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), presenting: pending) { count in
                Button("取消", role: .cancel) {}
                Button("应用到全线") { workspace.setMainTracks(count) }
            } message: { count in
                Text("将「\(workspace.activeRailway.name)」全部 \(intervals.count) 个区间设为\(trackLabel(count))，覆盖原有分段设置。此操作可撤销。")
            }
        }
    }
}

struct IntervalTrackPicker: View {
    let workspace: DiagramWorkspace
    let index: Int
    let group: RailwayTrackGroup

    var body: some View {
        let stations = workspace.activeRailway.stations
        let names = group.names(stations)
        let current = group.tracks(stations)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(names.indices, id: \.self) { i in
                        Text(names[i]).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Picker("正线数", selection: Binding(
                    get: { current },
                    set: { if case .value(let count) = $0 { workspace.setMainTracks(count, endingAt: index) } }
                )) {
                    if current == .mixed {
                        Text("上下行不同").tag(RailwayTrackGroup.Tracks.mixed).disabled(true)
                    }
                    Text("未设置").tag(RailwayTrackGroup.Tracks.value(nil))
                    ForEach(1...6, id: \.self) { Text(trackLabel($0)).tag(RailwayTrackGroup.Tracks.value($0)) }
                    if case .value(let n?) = current, n > 6 {
                        Text(trackLabel(n)).tag(current)
                    }
                }.fixedSize().accessibilityLabel(names.joined(separator: "，") + " 正线数")
            }
            if group.warnsAboutSingle(stations) {
                Label("分设区间设为单线，请核查线路配置。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }.font(.callout)
    }
}
