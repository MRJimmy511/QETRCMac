import SwiftUI

struct RulerInterpolationView: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    @State private var trainID: UUID?
    @State private var railwayID: UUID
    @State private var down: UUID?
    @State private var up: UUID?
    @State private var rule = RulerDistribution.qt(1)
    @State private var preview: RulerInterpolation?
    @State private var error = ""

    init(workspace: DiagramWorkspace) {
        self.workspace = workspace
        _trainID = State(initialValue: workspace.selectedTrainID ?? workspace.document.trains.first?.id)
        _railwayID = State(initialValue: workspace.activeRailway.id)
    }

    private var rulers: [Ruler] {
        workspace.document.railways.first { $0.id == railwayID }?.rulers ?? []
    }

    private func suggest() {
        let grade = workspace.document.trains.first { $0.id == trainID }?.category ?? ""
        func match(_ direction: String) -> UUID? {
            let base = "推定 · \(grade) · \(direction)"
            let options = rulers.filter { $0.name == base || $0.name.hasPrefix(base + " (") }
            return options.count == 1 ? options.first?.id : nil
        }
        down = match("下行")
        up = match("上行")
        preview = nil
        error = ""
    }

    private func picker(_ label: String, _ selection: Binding<UUID?>) -> some View {
        Picker(label, selection: selection) {
            Text("不插值").tag(nil as UUID?)
            ForEach(Array(rulers.enumerated()), id:\.element.id) { index,r in
                Text("\(index+1) · \(r.name)").tag(Optional(r.id))
            }
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("按方向标尺插值").font(.title2.bold())
            HStack {
                Picker("列车",selection:$trainID) {
                    ForEach(Array(workspace.document.trains.enumerated()),id:\.element.id) { i,t in
                        Text("\(i+1) · \(t.number) · \(t.category)").tag(Optional(t.id))
                    }
                }
                Picker("线路",selection:$railwayID) {
                    ForEach(workspace.document.railways) { Text($0.name).tag($0.id) }
                }
            }
            HStack {
                picker("下行", $down)
                picker("上行", $up)
            }
            Picker("计算方法", selection:$rule) {
                ForEach([1,5,10,30,60],id:\.self) { p in
                    Text("Qt 扣除起停附加 · \(p) 秒").tag(RulerDistribution.qt(p))
                }
                Text("附加参与比例分配 · 研究对照").tag(RulerDistribution.weighted)
            }
            Text("仅补两个已知时刻之间的通过站。按绑定方向读取标尺，缺段不改用里程。请核对自动匹配的组名。").foregroundStyle(.secondary)
            if rule == .qt(1) { Text("沿用 Qt 1.9.10 的 1 秒取整规则，整秒结果也会向后进 1 秒。").font(.caption) }
            if let preview {
                Text("预计新增 \(preview.instants.count) 个通过站 · 提示 \(preview.issues.count) 条").bold()
                List {
                    ForEach(preview.issues.indices,id:\.self) { Text(preview.issues[$0]).foregroundStyle(.orange) }
                    ForEach(preview.instants) { item in
                        HStack {
                            Text(item.from + " → " + item.to).frame(width:260,alignment:.leading)
                            Text(item.station)
                            Spacer()
                            Text((item.day > 0 ? "+\(item.day)日 " : "") + TrainTimeCalculations.display(item.seconds % 86400))
                        }.monospacedDigit()
                    }
                }
            } else {
                Spacer()
                Text(rulers.isEmpty ? "所选线路没有标尺，请先推定或录入标尺。" : "仅在确认写入后修改这趟列车，原有时刻及站序保持不变。")
                Spacer()
            }
            Divider()
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Text(error).foregroundStyle(.red)
                Spacer()
                Button("预览插值") {
                    guard let trainID else { return }
                    error = ""
                    preview = .prepare(workspace.session,trainID:trainID,railwayID:railwayID,
                                       rulers:[0:down,1:up].compactMapValues { $0 },rule:rule)
                }.disabled(trainID == nil || (up == nil && down == nil))
                if let preview, !preview.instants.isEmpty {
                    Button("写入 \(preview.instants.count) 个通过站") {
                        if preview.apply(to:workspace.session) {
                            workspace.status = "已插入 \(preview.instants.count) 个通过站"
                            dismiss()
                        } else { error = "文档已变化，请重新预览。" }
                    }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(22).frame(width:730,height:510)
        .onAppear { suggest() }
        .onChange(of:trainID) { suggest() }
        .onChange(of:railwayID) { suggest() }
        .onChange(of:rule) { preview = nil }
        .onChange(of:down) { preview = nil }
        .onChange(of:up) { preview = nil }
    }
}
