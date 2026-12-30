import SwiftUI

struct NewTrainPopover: View {
    var workspace: DiagramWorkspace
    let mode: NewTrainMode
    let dismiss: () -> Void
    @State private var number = ""
    private enum Field: Hashable { case number, target }
    @FocusState private var focusedField: Field?
    @State private var editingType = false
    @State private var chosenCategory: String?
    @State private var origin = ""
    @State private var destination = ""
    @State private var templateID: Train.ID?
    @State private var anchorID: TrainCopyTiming.Anchor.ID?
    @State private var target = ""
    @State private var preview: DiagramWorkspace.TrainCopyDraft?
    @State private var feedback: String?

    private var template: Train? {
        workspace.document.trains.first { $0.id == templateID }
    }

    private var category: String {
        chosenCategory ?? TrainPrefix.newTrainType(for: number)?.rawValue ?? "未分类"
    }

    private var stationNames: [String] {
        var seen = Set<String>()
        return workspace.document.railways.flatMap(\.stations).map(\.name)
            .filter { seen.insert($0).inserted }
    }

    private var targetClock: TrainTimeValue? {
        // Expanded UI hours, bounded by the existing TrainTimeValue storage.
        QETRCTimeCompatibility.parseEditor(target.trimmingCharacters(in: .whitespacesAndNewlines),
                                           periodHours: Int(Int32.max) / 3_600 + 1)
    }

    @ViewBuilder var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(mode == .blank ? "新增空白列车" : "按照现有列车模板新增")
                .font(.headline)
            TextField("新车次号", text: $number, prompt: Text("输入不重复的车次号"))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("新车次号")
                .focused($focusedField, equals: .number)
            if mode == .blank { blankFields } else { templateFields }
            if let feedback {
                Text(feedback).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button("取消", action: dismiss).keyboardShortcut(.cancelAction)
                Spacer()
                if mode == .blank {
                    Button("创建列车", action: createBlank).disabled(number.isEmpty || editingType)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("确认创建", action: createFromPreview)
                        .disabled(preview == nil)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(16)
        .frame(width: mode == .blank ? 320 : 480)
        .onAppear {
            focusedField = .number
            if mode == .template { templateID = workspace.selectedTrainID ?? workspace.document.trains.first?.id }
        }
        .onChange(of: templateID) { _, _ in
            anchorID = nil
            target = ""
            refreshPreview()
        }
        .onChange(of: number) { _, _ in refreshPreview() }
        .onChange(of: target) { _, _ in refreshPreview() }
        .onChange(of: workspace.session.revision) { _, _ in
            if preview != nil {
                preview = nil
                feedback = "运行图已变化，请重新选择时间锚点。"
            }
        }
        .onChange(of: workspace.session.documentID) { _, _ in dismiss() }
    }

    private var blankFields: some View {
        VStack(alignment: .leading) {
            TrainTypeMenu(category: category, existing: workspace.namedTrainTypes, editing: $editingType) { chosenCategory = $0 }
            if let code = TrainPrefix(rawValue: category) {
                LabeledContent("列车属性", value: code.propertyTitle)
            }
            stationPicker("始发站", selection: $origin)
            stationPicker("终到站", selection: $destination)
        }
    }

    private func stationPicker(_ title: String, selection: Binding<String>) -> some View {
        HStack {
            Text(title)
            ExistingStationPicker(title:title,current:selection.wrappedValue,stations:stationNames, allowsUnspecified:true) { selection.wrappedValue=$0 }
        }
    }

    private var templateFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("模板列车", selection: $templateID) {
                Text("选择模板").tag(nil as Train.ID?)
                ForEach(workspace.document.trains) { train in
                    Text("\(train.number) · \(train.summary)").tag(Optional(train.id))
                }
            }
            if let template {
                anchorTable(template)
                if let anchor = anchor(in: template) {
                    adjustmentPanel(anchor: anchor)
                } else if !template.stops.isEmpty {
                    Text("点击时刻表中的到达、出发或通过时刻。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func adjustmentPanel(anchor: TrainCopyTiming.Anchor) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(anchor.station) · \(anchor.id.kind.rawValue) \(TrainTimeCalculations.display(anchor.seconds))")
                .font(.callout.weight(.semibold))
            TextField("目标时刻", text: $target, prompt: Text("例如 07:35:00"))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("目标时刻")
                .focused($focusedField, equals: .target)
                .onAppear { focusedField = .target }
            if let seconds = targetClock?.secondsSinceStart {
                let offset = seconds - anchor.seconds
                let sign = offset < 0 ? "−" : "+"
                Text("偏移 \(sign)\(TrainTimeCalculations.display(abs(offset)))")
                    .font(.callout.weight(.semibold)).monospacedDigit()
                    .accessibilityIdentifier("new-train-offset")
                if let preview, let row = preview.rows.first {
                    Text("\(row.sourceNumber) → \(row.number) · \(row.stopCount) 条车站记录")
                        .font(.callout)
                    Text("沿用模板径路；交路和上下行别名需另设。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if !target.isEmpty {
                Text("请输入有效时刻，例如 07:35 或 07:35:00。")
                    .font(.caption).foregroundStyle(.red)
            }
            Text("跨天用展开小时，例如次日 00:05 输入 24:05:00。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder private func anchorTable(_ template: Train) -> some View {
        if let anchors = try? TrainCopyTiming.anchors(template.stops, periodHours: workspace.document.options.periodHours) {
            if template.stops.isEmpty {
                Text("模板没有时刻表。").foregroundStyle(.secondary)
            } else {
                let byStop = Dictionary(grouping: anchors, by: \.id.stopIndex)
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                    GridRow {
                        Text("车站").frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(TrainCopyTiming.Kind.allCases, id: \.self) { Text($0.rawValue).frame(width: 82) }
                    }
                }.font(.caption.weight(.semibold))
                ScrollView {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                        ForEach(template.stops.indices, id: \.self) { index in
                            GridRow {
                                Text(template.stops[index].station).frame(maxWidth: .infinity, alignment: .leading)
                                ForEach(TrainCopyTiming.Kind.allCases, id: \.self) { kind in
                                    anchorCell(byStop[index]?.first { $0.id.kind == kind })
                                        .frame(width: 82)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                }
                .frame(height: min(CGFloat(template.stops.count) * 29 + 5, 170))
            }
        } else {
            Text("模板存在超周期时刻，或运行图周期无效，无法安全计算锚点。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func anchorCell(_ anchor: TrainCopyTiming.Anchor?) -> some View {
        if let anchor {
            Button {
                if anchorID != anchor.id { target = "" }
                anchorID = anchor.id
                refreshPreview()
                focusedField = .target
            } label: {
                Text(TrainTimeCalculations.display(anchor.seconds))
                    .monospacedDigit()
            }
            .buttonStyle(.bordered)
            .tint(anchorID == anchor.id ? .accentColor : .secondary)
            .accessibilityLabel("\(anchor.station) \(anchor.id.kind.rawValue) \(TrainTimeCalculations.display(anchor.seconds))")
            .accessibilityAddTraits(anchorID == anchor.id ? .isSelected : [])
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    private func anchor(in train: Train) -> TrainCopyTiming.Anchor? {
        guard let anchorID else { return nil }
        return (try? TrainCopyTiming.anchors(train.stops, periodHours: workspace.document.options.periodHours))?
            .first { $0.id == anchorID }
    }

    private func createBlank() {
        if workspace.createBlankTrain(number: number, category: category, origin: origin, destination: destination) {
            workspace.isInspectorVisible = true
            dismiss()
        } else { feedback = workspace.status }
    }

    private func refreshPreview() {
        preview = nil
        feedback = nil
        guard mode == .template, let templateID, let anchorID, let targetClock,
              !number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        preview = workspace.prepareAnchoredTrainCopy(sourceID: templateID, anchor: anchorID,
                                                       target: targetClock, number: number)
        feedback = preview == nil ? workspace.status : nil
    }

    private func createFromPreview() {
        guard let preview else { return }
        if workspace.commitTrainCopies(preview) == 1 {
            workspace.isInspectorVisible = true
            dismiss()
        } else { feedback = workspace.status }
    }
}
