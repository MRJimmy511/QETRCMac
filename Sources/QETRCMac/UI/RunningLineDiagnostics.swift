import SwiftUI

/// A per-window, read-only projection. Never expose a count from an older edit,
/// even when undo returns to a previous state ID.
@Observable @MainActor
final class RunningLineMonitor {
    struct Key: Equatable {
        let documentID: UUID
        let revision: DocumentRevision

        @MainActor init(_ session: DocumentSession) {
            documentID = session.documentID
            revision = session.revision
        }
    }
    private var completed: (Key, RunningLineReport)?

    func result(_ session: DocumentSession) -> RunningLineReport? {
        completed?.0 == Key(session) ? completed?.1 : nil
    }

    func refresh(_ session: DocumentSession, key: Key) async {
        guard key != completed?.0 else { return }
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        guard !Task.isCancelled, Key(session) == key else { return }
        let input = RunningLineInput(session.document, bindings: session.bindingResult)
        let job = Task.detached(priority: .utility) { input.analyze() }
        let report = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
        guard !Task.isCancelled, Key(session) == key else { return }
        completed = (key, report)
    }
}

struct RunningLineBadge: View {
    let workspace: DiagramWorkspace
    let monitor: RunningLineMonitor

    var body: some View {
        let session = workspace.session
        let key = RunningLineMonitor.Key(session)
        Button {
            workspace.isAnalysisPresented = true
        } label: {
            if let report = monitor.result(session) {
                if report.validPeriod {
                    HStack(spacing: 5) {
                        Text("区间冲突 \(report.count)")
                            .foregroundStyle(report.count > 0 ? Color.red : Color.secondary)
                        if report.bufferAlarms>0 {Text("缓冲警报 \(report.bufferAlarms)").foregroundStyle(.red)}
                        if report.uncertain > 0 { Text("待核 \(report.uncertain)").foregroundStyle(.orange) }
                        if report.skipped + report.unbound > 0 {
                            Image(systemName: "exclamationmark.triangle").accessibilityLabel("部分数据未检查")
                        }
                    }
                } else {
                    Text("区间冲突 · 周期无效")
                }
            } else {
                Text("正在检查区间…")
            }
        }
        .buttonStyle(.plain).monospacedDigit().lineLimit(1).layoutPriority(1)
        .help("查看全图运行线冲突及待核实区间")
        .task(id: key) { await monitor.refresh(session, key: key) }
    }
}

struct RunningLineDiagnosis: View {
    let report: RunningLineReport?

    var body: some View {
        Section("区间运行线冲突") {
            if let report, report.validPeriod {
                HStack {
                    Text("冲突点 \(report.count) 处").fontWeight(.semibold)
                        .foregroundStyle(report.count > 0 ? Color.red : Color.primary)
                    Spacer()
                    Text("同向交叉 \(report.sameDirection) · 对向交叉 \(report.opposing)")
                        .foregroundStyle(.secondary)
                }.monospacedDigit()
                if report.skipped + report.unbound > 0 {
                    Text("检查不完整：\(report.unbound) 趟未绑定，\(report.skipped) 段方向、坐标或时刻无效。")
                        .foregroundStyle(.orange)
                }
                if report.uncertain > 0 {
                    DisclosureGroup("另有 \(report.uncertain) 处对向交叉待核实") {
                        Text("请在「线路」中设置区间正线数。")
                            .font(.caption).foregroundStyle(.secondary)
                        rows(report.pending, total: report.uncertain)
                    }
                }
                rows(report.details, total: report.count)
                if report.bufferViolations>0 {
                    DisclosureGroup("运行线连续间隔不足 \(report.bufferViolations) 处（缓冲警报 \(report.bufferAlarms)）") {
                        ForEach(report.bufferDetails) {item in
                            VStack(alignment:.leading,spacing:3) {
                                Text("\(item.first) · \(item.second) · 最小间隔 \(item.gapSeconds,specifier:"%.1f") 秒").foregroundStyle(item.alarm ? Color.red:Color.orange)
                                Text("\(item.railway) · \(item.from) — \(item.to) · \(item.opposing ? "最小车站间隔":"最小追踪间隔") \(item.trackingSeconds) 秒").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if report.bufferDetails.count<report.bufferViolations {Text("仅列出前 \(report.bufferDetails.count) 处。").font(.caption)}
                    }
                }
            } else if report != nil {
                Text("运行图周期无效，无法检查区间冲突。").foregroundStyle(.orange)
            } else {
                Text("正在检查区间…")
            }
        }
    }

    @ViewBuilder private func rows(_ details: [RunningLineReport.Detail], total: Int) -> some View {
        ForEach(details) { item in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("\(item.first) × \(item.second)").fontWeight(.medium)
                    Spacer()
                    Text(item.kind.rawValue)
                    if item.isOverlap {
                        Text("整段重合").foregroundStyle(.secondary)
                    } else {
                        Text(TrainTimeCalculations.display(item.seconds)).monospacedDigit()
                    }
                }
                Text("\(item.railway) · \(item.from) — \(item.to)" + (item.interpolated ? " · 跨站估算" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if total > details.count {
            Text("已统计全部 \(total) 处，仅列出前 \(details.count) 处。").font(.caption)
        }
    }
}
