import SwiftUI

struct SmartRulerView: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    @State private var railwayID: UUID
    @State private var selected: Set<UUID>
    @State private var grades: [UUID: String]
    @State private var direction = 2
    @State private var speedMode = true
    @State private var tolerance = RulerCalibration().tolerance
    @State private var fixedStart: Int? = nil
    @State private var fixedStop: Int? = nil
    @State private var departureWaitText = "0"
    private var departureWait: Int? {
        guard let seconds = Int(departureWaitText.trimmingCharacters(in: .whitespacesAndNewlines)), (0...120).contains(seconds) else { return nil }
        return seconds
    }
    @State private var estimateReserve = false
    @State private var reserveLimit = 60
    @State private var study: SpeedRulerStudy?
    @State private var showOverview = true
    @State private var method = SmartRulerFit.Method.shared
    @State private var missingArePasses = false
    @State private var cutoff = 60
    @State private var grid = AllowanceGrid.ten
    @State private var proposal: AutomaticGradePlan?
    @State private var prior: ([UUID:String], Set<UUID>)?
    @State private var summary = false
    @State private var search = ""
    @State private var preview: SmartRulerDraft?
    @State private var showIssues = false
    @State private var error = ""

    init(workspace: DiagramWorkspace) {
        self.workspace = workspace
        _railwayID = State(initialValue: workspace.activeRailway.id)
        _selected = State(initialValue: Set(workspace.document.trains.map(\.id)))
        _grades = State(initialValue: Dictionary(uniqueKeysWithValues: workspace.document.trains.map {
            ($0.id, $0.category.isEmpty ? "待分组" : $0.category)
        }))
    }

    private var chosen: [UUID: String] { grades.filter { selected.contains($0.key) } }
    private var samples: [Train] {
        workspace.document.trains.filter { train in
            search.isEmpty || train.number.localizedCaseInsensitiveContains(search) || train.category.contains(search)
        }
    }
    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("分组", selection: $speedMode) {
                    Text("实测速度").tag(true)
                    Text("原有分组").tag(false)
                }.pickerStyle(.segmented).frame(width: 240)
                Picker("线路", selection: $railwayID) {
                    ForEach(workspace.document.railways) { Text($0.name).tag($0.id) }
                }
                Picker("方向", selection: $direction) {
                    Text("双向分算").tag(2)
                    Text("下行").tag(0)
                    Text("上行").tag(1)
                }.frame(width: 200)
            }
            HStack {
                if speedMode {
                    Stepper("归并容差  \(tolerance) 秒", value: $tolerance, in: 5...180, step: 5)
                } else {
                    Picker("方法", selection: $method) {
                        ForEach(SmartRulerFit.Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.frame(width: 280)
                }
                Stepper("残差阈值  \(cutoff) 秒", value: $cutoff, in: 5...600, step: 5)
                Spacer()
                if speedMode {
                    Text(estimateReserve && fixedStart != nil && fixedStop != nil ? "由重复少停站列车确定参考，按车次留出验证余量。" : "连续 3 段同向超差不归并，孤立异常单独核查。").foregroundStyle(.secondary)
                } else { Text(method == .leastSquares ? "阈值仅标记异常" : "Huber 对大残差降权，保留样本")
                    .foregroundStyle(.secondary) }
            }
            if speedMode {
                HStack {
                    Picker("起车附加", selection: $fixedStart) {
                        Text("由列车推定").tag(Int?.none)
                        ForEach(RulerCalibration.standard, id: \.self) { Text("\($0) 秒").tag(Optional($0)) }
                    }.frame(width: 270)
                    Picker("停车附加", selection: $fixedStop) {
                        Text("由列车推定").tag(Int?.none)
                        ForEach(RulerCalibration.standard, id: \.self) { Text("\($0) 秒").tag(Optional($0)) }
                    }.frame(width: 270)
                    HStack(spacing: 5) {
                        Text("余量时间")
                        TextField("秒数", text: $departureWaitText)
                            .accessibilityLabel("余量时间（秒）")
                            .textFieldStyle(.roundedBorder).frame(width: 58)
                        Text("秒").foregroundStyle(.secondary)
                        if departureWait == nil { Text("0–120").foregroundStyle(.red).font(.caption) }
                    }.help("输入 0–120 秒的整数，默认 0")
                    Spacer()
                }
                if fixedStart != nil && fixedStop != nil {
                    HStack {
                        Toggle("估计机动余量并比较启停5/10/15秒",isOn:$estimateReserve)
                        if estimateReserve { Stepper("余量上限 \(reserveLimit) 秒",value:$reserveLimit,in:5...180,step:5) }
                        Spacer()
                    }
                }
                Text("余量时间仅从停车后发车的区间扣除（例如关门确认至实际起动的等待）；启停均固定时可另行估计潜在机动余量。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack {
                    Picker("起停附加归算", selection: $grid) {
                        ForEach(AllowanceGrid.allCases, id: \.self) { Text("\($0.rawValue) 秒").tag($0) }
                    }.pickerStyle(.segmented).frame(width: 310)
                    Text("就近取整，半档向上。仅调整起、停附加，纯运行仍精确到秒。").foregroundStyle(.secondary)
                }
            }
            if !speedMode && method == .shared {
                HStack {
                    Toggle("确认缺测中间站均通过，启用跨站联合拟合", isOn: $missingArePasses)
                    Text("可能有漏记停车时请勿勾选。自动分组仅使用实测相邻段。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                TextField("搜索车次或原类型", text: $search).textFieldStyle(.roundedBorder)
                Button("选中搜索结果") { selected.formUnion(samples.map(\.id)) }
                Button("清空选择") { selected.removeAll() }
                if !speedMode {
                    if let prior {
                        Button("还原分组和勾选") {
                            grades = prior.0
                            selected = prior.1
                            self.prior = nil
                        }
                    }
                    Button("自动分组") {
                        let baseline = SmartRulerDraft.prepare(
                            session: workspace.session, railwayID: railwayID, grades: chosen,
                            direction: direction, method: method, cutoff: cutoff, grid: .second)
                        proposal = AutomaticGradePlan(rows: baseline.rows, grades: grades, method: method, cutoff: cutoff)
                    }.disabled(selected.isEmpty || (!speedMode && chosen.values.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }))
                }
                Text("已选 \(selected.count) 趟")
            }
            HStack(alignment: .top, spacing: 24) {
                List(samples) { train in
                    HStack {
                        Toggle(train.number, isOn: Binding(get: { selected.contains(train.id) }, set: {
                            if $0 { selected.insert(train.id) } else { selected.remove(train.id) }
                        })).frame(width: 155, alignment: .leading)
                        Text(train.category).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                        if !speedMode { TextField("推定分组", text: Binding(get: { grades[train.id] ?? "" }, set: { grades[train.id] = $0 })).textFieldStyle(.roundedBorder) }
                    }
                }
                if speedMode {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("按实测区间时分识别").font(.headline)
                        Text("先按方向比较通通时分；指定附加作为固定约束，否则用同区间停车差估计。字头仅用于结果命名。")
                        Text("至少 3 个共同区间。起停独立指定或推定；未知附加不参与反推，缺段留空。")
                        Text("拟合结果可直接用于自动排图，也可生成文件标尺；文档修改后未保存的推定需重新计算。")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }.frame(width: 250)
                } else {
                    VStack(alignment: .leading) {
                        Text("按原类型分组").font(.headline)
                        Text("可修改每趟车的分组，原车不变。请核实未分类列车。同组不代表同一速度等级。")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        let groups = Dictionary(grouping: chosen.values) { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        List(groups.keys.sorted(), id: \.self) { grade in
                            LabeledContent(grade.isEmpty ? "请补充分组" : grade, value: "\(groups[grade]!.count) 趟")
                        }
                    }.frame(width: 240)
                }
            }
            if !speedMode, let proposal {
                let review = proposal.review
                HStack {
                    Text("偏离候选 \(review.count) 趟次 · 至少 4 段，删任一段偏差仍超过 10%。仅供复核。")
                    Spacer()
                    if !proposal.assignments.isEmpty {
                        Button("应用分组（\(proposal.assignments.count) 趟）") {
                            prior = (grades,selected)
                            grades.merge(proposal.assignments) { _,new in new }
                        }
                    }
                    if !proposal.sparse.isEmpty {
                        Button("本次排除稀疏候选（\(proposal.sparse.count) 趟）") {
                            prior = (grades,selected)
                            selected.subtract(proposal.sparse)
                        }.help(review.filter { proposal.sparse.contains($0.trainID) }.map(\.number).joined(separator:"、"))
                    }
                    Button("关闭提示") { self.proposal = nil }
                }.font(.caption)
                if proposal.notes.isEmpty {
                    Text("未找到可可靠拆分的同向样本，保留原组。").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment:.leading) {
                            ForEach(proposal.notes,id:\.self) { Text($0) }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:58)
                }
                if !review.isEmpty {
                    List(review) { hint in
                        HStack {
                            Text(hint.number).bold()
                            Text(hint.down ? "下行" : "上行")
                            Text("\(hint.edges) 段 · 扣除起停后用时" + (hint.slower ? "偏长" : "偏短") + String(format:" %.1f%%", abs(hint.ratio-1)*100))
                            Spacer()
                            Button("定位并核对分组") { search = hint.number }
                        }
                    }.frame(height:86)
                }
            }
            Text(missingArePasses && method == .shared
                 ? "分组、方向独立。相同起讫测点至少 3 趟，跨站总时分仅在有独立约束时拆分。不会补写列车时刻。"
                 : "每个方向、每个分组独立推定。区间至少需要 3 趟车；起停组合不足时不生成标尺。").foregroundStyle(.secondary)
        }
    }

    private func seconds(_ label: String, _ value: Binding<Int>) -> some View {
        TextField(label, text: Binding(get: { value.wrappedValue < 0 ? "" : String(value.wrappedValue) }, set: { text in
            value.wrappedValue = Int(text).flatMap { (0...Int(Int32.max)).contains($0) ? $0 : nil } ?? -1
        }))
        .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 62)
    }

    private func results(_ draft: Binding<SmartRulerDraft>) -> some View {
        let rows = draft.wrappedValue.rows
        let errors = rows.filter(\.valid).flatMap { row in row.observations.map { abs(row.residual($0)) } }
        let totals = draft.wrappedValue.spanResiduals
        let mae = Double(errors.reduce(0,+)) / Double(max(1, errors.count))
        let spanIssues = totals.compactMap { item -> String? in
            abs(item.error) > cutoff ? "\(item.number) 跨站总时分残差 \(item.error) 秒" : nil
        }
        let issues = draft.wrappedValue.diagnostics + spanIssues + rows.filter(\.valid).flatMap { row in
            row.observations.compactMap { o -> String? in
                let e = row.residual(o)
                return abs(e) > cutoff ? "\(row.grade) · \(o.number)    \(row.interval.from) → \(row.interval.to)    计划 \(o.seconds) 秒    残差 \(e) 秒" : nil
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("可估 \(rows.count) / \(draft.wrappedValue.total) 个分组区间").font(.headline)
                Text(errors.isEmpty ? "无相邻站样本" : "相邻观测 \(errors.count)   拟合 MAE \(mae, specifier: "%.1f") 秒")
                Spacer()
                Button(summary ? "查看区间" : "分组覆盖") { summary.toggle(); showIssues = false }
                Toggle("诊断与异常（\(issues.count)）", isOn: $showIssues).toggleStyle(.button)
            }
            if missingArePasses && method == .shared {
                let mean = Double(totals.reduce(0) { $0 + abs($1.error) }) / Double(max(1,totals.count))
                Text("假设缺站通过 · 可复算跨站观测 \(totals.count) 条" +
                     (totals.isEmpty ? "" : String(format:"，总时分 MAE %.1f 秒",mean)) +
                     "。样本列为相邻观测 / 跨站覆盖，橙色段依赖跨站推定。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if showIssues || rows.isEmpty {
                List(issues.indices, id: \.self) { Text(issues[$0]).textSelection(.enabled) }
            } else if summary {
                coverage(rows)
            } else {
                HStack {
                    Text("写入 · 分组 / 方向").frame(width: 150, alignment: .leading)
                    Text("区间").frame(width: 165, alignment: .leading)
                    ForEach(["纯运行","起附加","停附加"], id: \.self) { Text($0).frame(width: 62) }
                    ForEach(["通通","起通","通停","起停"], id: \.self) { Text($0).frame(width: 72) }
                    Text("样本")
                }.font(.headline).padding(.leading, 10)
                List(draft.rows) { $row in
                    HStack {
                        Toggle("\(row.grade) · \(row.down ? "下" : "上")", isOn: $row.include)
                            .frame(width: 150, alignment: .leading)
                        Text("\(row.interval.from) → \(row.interval.to)").frame(width: 165, alignment: .leading)
                        seconds("纯运行", $row.interval.runtime)
                        seconds("起附加", $row.interval.startAllowance)
                            .help(String(format:"归算前 %.2f 秒",row.fittedStart ?? 0))
                        seconds("停附加", $row.interval.stopAllowance)
                            .help(String(format:"归算前 %.2f 秒",row.fittedStop ?? 0))
                        ForEach(0..<4, id: \.self) { i in
                            Text(draft.wrappedValue.accepts(row) ? TrainTimeCalculations.display(Int64(row.predicted[i])) : "无效")
                                .frame(width: 72).help("该组合 \(row.counts[i]) 条观测")
                        }
                        Text(row.spanCount > 0 ? "\(row.observations.count) / \(row.spanCount)" : "\(row.observations.count)")
                            .foregroundStyle(row.observations.count < 3 ? Color.orange : Color.primary)
                    }.monospacedDigit().padding(.vertical, 2)
                }
            }
            Text("纯运行按秒，起停附加须为 \(grid.rawValue) 秒的倍数。悬停查看估计值。只写入勾选段，缺段不可全线排图，起停合计须小于周期。")
                .foregroundStyle(.secondary)
        }
    }

    private func coverage(_ rows: [SmartRulerDraft.Row]) -> some View {
        let groups = Dictionary(grouping: rows.filter { $0.include && preview?.accepts($0) == true }, by: \.rulerKey)
        let stations = workspace.document.railways.first { $0.id == railwayID }?.stations ?? []
        return VStack(alignment: .leading) {
            Text("勾选的有效区间 · 仅列有解组。起停值为各段范围，缺段不能据此全线排图。")
            List(groups.keys.sorted(), id: \.self) { name in
                let group = groups[name] ?? []
                let mask = group.first?.down == true ? 1 : 2
                let total = max(0, stations.filter { ($0.direction ?? 3) & mask != 0 }.count - 1)
                let a = group.map { $0.interval.startAllowance }
                let b = group.map { $0.interval.stopAllowance }
                let sparse = group.filter { $0.counts.filter { $0 > 0 }.count < 3 }.count
                HStack {
                    Text(name).frame(width:190,alignment:.leading)
                    Text("\(group.count)/\(total) 段").foregroundStyle(group.count == total ? Color.primary : Color.orange)
                    Spacer()
                    Text("起 \(a.min() ?? 0)–\(a.max() ?? 0) 秒　停 \(b.min() ?? 0)–\(b.max() ?? 0) 秒")
                    Spacer()
                    Text("\(sparse) 段依赖共享附加")
                }.monospacedDigit()
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("智能标尺推定").font(.title2.bold())
            if let study {
                Picker("推定结果",selection:$showOverview) {
                    Text("标尺总表").tag(true)
                    Text("完整报告").tag(false)
                }.pickerStyle(.segmented).frame(width:250)
                if showOverview, let railway = workspace.document.railways.first(where: { $0.id == study.railwayID }) {
                    FittedRulerOverviewView(overview:.init(railway:railway,rulers:study.rulers))
                } else {
                    ScrollView {
                        Text(study.report).textSelection(.enabled).monospacedDigit()
                            .frame(maxWidth:.infinity, alignment:.leading)
                    }
                }
            } else if let draft = Binding($preview) {
                results(draft)
            } else {
                settings
            }
            Divider()
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Text(error).foregroundStyle(.red)
                Spacer()
                if let study {
                    Button("返回设置") { self.study = nil; showOverview = true; error = "" }
                    Button("复制完整报告") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(study.report,forType:.string)
                    }
                    if let railway=workspace.document.railways.first(where:{$0.id==study.railwayID}) {
                        Button("生成文件标尺") {
                            if workspace.persistFittedPaintRulers(on:railway) {dismiss()}
                        }.disabled(!workspace.paintRulerOptions(on:railway).contains{$0.fitted != nil && $0.materialize(on:railway) != nil})
                        .help("将起停附加已知的拟合标尺加入当前文档，不覆盖原标尺。")
                    }
                    Button("在左栏显示 \(study.rulers.count) 套") {
                        guard study.documentID == workspace.session.documentID, study.revision == workspace.session.revision else {
                            error = "文档已变化，请重新推定。"
                            return
                        }
                        workspace.windowState.sidebarStudies[railwayID] = study
                        workspace.windowState.sidebarChoices[railwayID] = nil
                        workspace.windowState.sideTablesCollapsed = false
                        workspace.status = "已载入拟合标尺，可在线路 → 查看标尺中切换。"
                        dismiss()
                    }.disabled(study.rulers.isEmpty)
                } else if let preview {
                    let selectedRows = preview.rows.filter(\.include)
                    Button("返回分组") { self.preview = nil; error = ""; showIssues = false }
                    Button("生成 \(Set(selectedRows.map(\.rulerKey)).count) 套标尺") {
                        if preview.apply(to: workspace.session) {
                            workspace.status = "已生成智能标尺，可在线路编辑中查看"
                            dismiss()
                        } else { error = "文档或结果已变化，请返回重新推定。" }
                    }
                    .disabled(selectedRows.isEmpty || !selectedRows.allSatisfy { preview.accepts($0) })
                } else {
                    Button("推定并预览") {
                        if speedMode {
                            guard let departureWait else { error = "余量时间请输入 0–120 秒整数。"; return }
                            let result = SpeedRulerStudy.prepare(session:workspace.session, railwayID:railwayID, selected:selected,
                                             direction:direction, tolerance:tolerance, cutoff:cutoff, fixedStart:fixedStart, fixedStop:fixedStop,
                                             departureWait:departureWait, reserveLimit:estimateReserve ? reserveLimit : nil)
                            study = result
                            if !result.rulers.isEmpty {
                                workspace.windowState.rulerCatalogStudies[railwayID] = result
                            }
                            return
                        }
                        preview = .prepare(session: workspace.session, railwayID: railwayID, grades: chosen,
                                           direction: direction, method: method, cutoff: cutoff, grid: grid, missingArePasses: missingArePasses)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected.isEmpty || (speedMode && departureWait == nil) || (!speedMode && chosen.values.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }))
                }
            }
        }
        .onChange(of: grades) { proposal = nil }
        .onChange(of: selected) { proposal = nil }
        .onChange(of: railwayID) { proposal = nil; missingArePasses = false }
        .onChange(of: direction) { proposal = nil }
        .onChange(of: method) { proposal = nil; missingArePasses = false }
        .onChange(of: cutoff) { proposal = nil }
        .padding(22).frame(width: 1010, height: 610)
    }
}
