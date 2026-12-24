import SwiftUI

/// Controls for the active Inspector. Scope and candidate edits are temporary UI state.
struct InspectorBatchOperations: View {
    @Bindable var workspace: DiagramWorkspace

    private struct Confirmation {
        let title: String
        let ids: Set<Train.ID>
        let documentID: UUID
        let revision: DocumentRevision
        let apply: (Set<Train.ID>) -> Void
    }

    @State private var negative = false
    @State private var hours = "00"
    @State private var minutes = "05"
    @State private var seconds = "00"
    @State private var copyCountText = "1"
    @State private var editingType = false
    @State private var category = ""
    @State private var lineWidth = "0"
    @State private var lineStyle = 1
    @State private var lineColor = Color.accentColor
    @State private var tag = ""
    @State private var draft: DiagramWorkspace.TrainCopyDraft?
    @State private var confirmation: Confirmation?
    @State private var message: String?
    @State private var showsCopy = true
    @State private var showsType = false
    @State private var showsStyle = false
    @State private var showsTime = false
    @State private var showsTags = false

    private var targets: Set<Train.ID> {
        workspace.selectedTrainIDs.intersection(workspace.document.trains.map(\.id))
    }

    private var offset: Int64? {
        Self.offset(negative: negative, hours: hours, minutes: minutes, seconds: seconds)
    }

    static func offset(negative: Bool, hours: String, minutes: String, seconds: String) -> Int64? {
        guard let h = Int64(hours), let m = Int64(minutes), let s = Int64(seconds),
              (0...24).contains(h), (0...59).contains(m), (0...59).contains(s) else { return nil }
        let total = h * 3600 + m * 60 + s
        guard total <= 86_400 else { return nil }
        return negative ? -total : total
    }

    private var width: Double? {
        guard let value = Double(lineWidth.trimmingCharacters(in: .whitespaces)), (0...8).contains(value) else { return nil }
        return value
    }

    var body: some View {
        Section(targets.count > 1 ? "批量操作" : "操作") {
            Text("目标：\(targets.count) 趟列车").font(.callout)

            DisclosureGroup("平移与复制", isExpanded: $showsCopy) { timeAndCopy }
            DisclosureGroup("列车类型", isExpanded: $showsType) { typeAndVisibility }
            DisclosureGroup("运行线样式", isExpanded: $showsStyle) { styles }
            DisclosureGroup("时刻表自动处理", isExpanded: $showsTime) { automaticTimetable }
            DisclosureGroup("标签管理", isExpanded: $showsTags) { tags }

            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.bordered)
        .onChange(of: targets) { _, _ in clearDraft() }
        .onChange(of: offset) { _, _ in clearDraft() }
        .onChange(of: copyCountText) { _, _ in clearDraft() }
        .onChange(of: workspace.windowState.batchInspectorFocusRequest) { _, _ in showsCopy = true }
        .confirmationDialog(confirmation?.title ?? "确认批量修改",
                            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                            titleVisibility: .visible, presenting: confirmation) { pending in
            Button("确认修改 \(pending.ids.count) 趟") {
                guard pending.documentID == workspace.session.documentID, pending.revision == workspace.session.revision,
                      pending.ids == targets else {
                    message = "运行图或目标列车已变化，请重新选择。"
                    return
                }
                apply { pending.apply(pending.ids) }
            }
            Button("取消", role: .cancel) { confirmation = nil }
        } message: { pending in
            Text("此操作将修改 \(pending.ids.count) 趟列车，可通过撤销恢复。")
        }
    }

    private func offsetField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField(label, text: text)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
    }

    private var timeAndCopy: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("时间偏移")
            HStack(alignment: .bottom, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("方向").font(.caption).foregroundStyle(.secondary)
                    Picker("偏移方向", selection: $negative) {
                        Text("+").tag(false)
                        Text("−").tag(true)
                    }
                    .labelsHidden()
                    .frame(width: 50)
                }
                offsetField("小时", text: $hours)
                offsetField("分钟", text: $minutes)
                offsetField("秒", text: $seconds)
            }
            if let offset {
                Text("\(offset < 0 ? "提前" : offset > 0 ? "延后" : "保持原时刻") \(TrainTimeCalculations.displayOffset(offset))")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else {
                Text("分钟和秒须为 00–59，最大偏移 24:00:00。").font(.caption).foregroundStyle(.red)
            }
            Button("平移原车时刻") {
                guard let offset, offset != 0 else { return }
                confirm("平移时刻 \(TrainTimeCalculations.displayOffset(offset))") {
                    workspace.shiftFilteredTrains(bySeconds: offset, targets: $0)
                }
            }
            .disabled(targets.isEmpty || offset == nil || offset == 0)
            copyControls
        }
    }

    private var copyControls: some View {
        let count = Int(copyCountText) ?? 0
        let maximum = offset.map {
            $0 == 0 && !targets.isEmpty ? 1 : workspace.maximumTrainCopyCount(targets: targets, intervalSeconds: $0)
        } ?? 0
        let valid = count > 0 && count <= maximum
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("等间隔复制").font(.callout.weight(.semibold))
            Text("使用上面的时分秒作为间隔，正值延后，负值提前。")
                .font(.caption).foregroundStyle(.secondary)
            TextField("每趟复制数量", text: $copyCountText)
                .textFieldStyle(.roundedBorder)
            Text("当前每趟最多 \(maximum) 条")
                .font(.caption).foregroundStyle(.secondary)
            if let offset, valid {
                let from = TrainTimeCalculations.displayOffset(offset)
                let to = TrainTimeCalculations.displayOffset(offset * Int64(count))
                Text(count == 1 ? "偏移 \(from)" : "偏移 \(from) 至 \(to)")
                    .font(.caption).monospacedDigit()
                Text("来源 \(targets.count) 趟 · 预计新增 \(targets.count * count) 趟")
                    .font(.caption)
            } else {
                Text("总偏移须小于 24 小时，复制数量还受运行图周期及预览负荷限制。零间隔仅允许单次原时刻复制。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("预览副本") {
                guard valid, let offset else { return }
                draft = offset == 0
                    ? workspace.prepareTrainCopies(targets: targets, offsetSeconds: offset)
                    : workspace.prepareIntervalTrainCopies(targets: targets, intervalSeconds: offset, count: count)
                message = draft == nil ? workspace.status : nil
            }
            .disabled(!valid)
            if let draft {
                copyPreview(draft)
            }
        }
    }

    private func copyPreview(_ draft: DiagramWorkspace.TrainCopyDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("拟创建 \(draft.rows.count) 趟")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(draft.rows.indices, id: \.self) { index in
                        let row = draft.rows[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(row.sourceNumber) · \(TrainTimeCalculations.displayOffset(row.offsetSeconds))")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            TextField("新车次", text: Binding(
                                get: {
                                    guard let current = self.draft?.rows, current.indices.contains(index),
                                          current[index].id == row.id else { return row.number }
                                    return current[index].number
                                },
                                set: { value in
                                    guard let current = self.draft?.rows, current.indices.contains(index),
                                          current[index].id == row.id else { return }
                                    self.draft?.rows[index].number = value
                                }))
                                .accessibilityLabel("新车次，来源 \(row.sourceNumber)，偏移 \(TrainTimeCalculations.displayOffset(row.offsetSeconds))")
                        }
                    }
                }
            }
            .frame(height: min(CGFloat(draft.rows.count) * 52, 250))
            HStack {
                Button("确认创建 \(draft.rows.count) 趟") {
                    if workspace.commitTrainCopies(draft) > 0 {
                        self.draft = nil
                    }
                    message = workspace.status
                }
                Button("取消预览") { clearDraft() }
            }
        }
    }

    private var typeAndVisibility: some View {
        VStack(alignment: .leading, spacing: 8) {
            if targets.count > 1 {
                TrainTypeMenu(category: category, existing: workspace.namedTrainTypes, editing: $editingType) { category = $0 }
                if let code = TrainPrefix(rawValue: category) {
                    LabeledContent("列车属性", value: code.propertyTitle)
                }
                Button("设置列车类型") { confirm("设置列车类型") { workspace.setCategoryForFilteredTrains(category, targets: $0) } }
                    .disabled(category.isEmpty || editingType)
            }
            automatic(.inferTypes)
        }
        .disabled(targets.isEmpty)
    }

    private var styles: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("线宽（0 为默认）", text: $lineWidth)
            Picker("线型", selection: $lineStyle) {
                Text("不绘制").tag(0)
                Text("实线").tag(1)
                Text("虚线").tag(2)
                Text("点线").tag(3)
                Text("点划线").tag(4)
                Text("双点划线").tag(5)
            }
            ColorPicker("颜色", selection: $lineColor, supportsOpacity: false)
            Button("设置运行线样式") {
                guard let width else { return }
                confirm("设置运行线样式") {
                    workspace.setPenForFilteredTrains(width: width, style: lineStyle, color: lineColor, targets: $0)
                }
            }.disabled(width == nil)
            Button("恢复默认线宽和线型") {
                confirm("恢复默认线宽和线型") { workspace.resetPenForFilteredTrains(targets: $0) }
            }
            automatic(.penStyles)
        }
        .disabled(targets.isEmpty)
    }

    private var automaticTimetable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("营业站依据：\(workspace.activeRailway.name)").font(.caption).foregroundStyle(.secondary)
            automatic(.businessStops)
            automatic(.terminals)
            automatic(.correctTimetables)
        }
        .disabled(targets.isEmpty)
    }

    private var tags: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("标签名称", text: $tag)
            HStack {
                Button("添加标签") { apply { workspace.addTagToFilteredTrains(tag, targets: targets) } }
                Button("删除标签", role: .destructive) {
                    confirm("删除标签「\(tag)」") { workspace.removeTagFromFilteredTrains(tag, targets: $0) }
                }
            }
            .disabled(tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .disabled(targets.isEmpty)
    }

    private func automatic(_ command: DiagramWorkspace.AutomaticTrainEdit) -> some View {
        Button(command.title) { confirm(command.title) { workspace.applyAutomaticTrainEdit(command, targets: $0) } }
    }

    private func confirm(_ title: String, _ action: @escaping (Set<Train.ID>) -> Void) {
        guard !targets.isEmpty else { return }
        confirmation = .init(title: title, ids: targets, documentID: workspace.session.documentID,
                             revision: workspace.session.revision, apply: action)
    }

    private func clearDraft() {
        draft = nil
    }

    private func apply(_ action: () -> Void) {
        let previous = workspace.session.revision
        let previousMessage = workspace.status
        action()
        message = workspace.session.revision == previous && workspace.status == previousMessage ? "无需修改" : workspace.status
    }
}

struct InspectorTrainVisibility: View {
    let workspace: DiagramWorkspace
    let trains: [Train]

    private struct PendingChange {
        let visible: Bool
        let targets: Set<Train.ID>
        let documentID: UUID
        let revision: DocumentRevision

        var title: String { visible ? "显示已选运行线？" : "隐藏已选运行线？" }
    }

    @State private var pending: PendingChange?
    private var targets: Set<Train.ID> { Set(trains.map(\.id)) }
    private var visibleCount: Int { trains.filter(\.visible).count }

    var body: some View {
        Section {
            Toggle("显示运行线", isOn: Binding(
                get: { !trains.isEmpty && visibleCount == trains.count },
                set: { visible in
                    if trains.count == 1 {
                        workspace.setVisibilityForFilteredTrains(visible, targets: targets)
                    } else if !targets.isEmpty {
                        pending = PendingChange(visible: visible, targets: targets,
                                                documentID: workspace.session.documentID,
                                                revision: workspace.session.revision)
                    }
                }))
                .toggleStyle(.switch)
            if trains.count > 1 {
                Text("已选 \(trains.count) 趟，其中 \(visibleCount) 趟显示")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .confirmationDialog(pending?.title ?? "显示运行线",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { change in
            Button(change.visible ? "显示 \(change.targets.count) 趟" : "隐藏 \(change.targets.count) 趟") {
                guard change.documentID == workspace.session.documentID,
                      change.revision == workspace.session.revision, change.targets == targets else {
                    workspace.status = "运行图或目标列车已变化，请重新选择"
                    return
                }
                workspace.setVisibilityForFilteredTrains(change.visible, targets: change.targets)
            }
            Button("取消", role: .cancel) { pending = nil }
        }
    }
}
