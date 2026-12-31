import Foundation
import SwiftUI
import UniformTypeIdentifiers
import Observation
import AppKit
import CoreFoundation

extension UTType {
    static let qETRCDocument = UTType(importedAs: "org.qetrc.pyetgr", conformingTo: .json)
    static let qETRCTimetable = UTType(importedAs: "org.qetrc.trc", conformingTo: .plainText)
}

@MainActor @Observable
final class DiagramWorkspace {
    /// Compatibility facade: the session is the only stored document owner.
    /// Keep existing bindings and inout mutations writing through to that owner.
    let session: DocumentSession
    var bindingResult: DocumentBindingResult { session.bindingResult }
    // Set only by the real window adapter. Headless compatibility callers retain
    // the old interface; attached UI opens may not bypass E4 via open(_:).
    @ObservationIgnored var nativeOpenHandler: (@MainActor (URL) -> Void)?
    @ObservationIgnored var nativeLifecycleWindowID: UUID?
    var document: DiagramDocument {
        get { session.document }
        set { session.document = newValue }
        // Forward borrowed mutations too, rather than copying the document out
        // and back for every nested array edit in existing batch operations.
        _modify { yield &session.document }
    }
    /// One independent window store; public compatibility bindings forward here.
    let windowState = WindowState()
    var selectedTrainID: Train.ID? {
        get { windowState.selectedTrainID }
        set { windowState.selectedTrainID = newValue }
    }
    var selectedTrainIDs: Set<Train.ID> {
        get { windowState.selectedTrainIDs }
        set {
            guard newValue != windowState.selectedTrainIDs else { return }
            let ordered = document.trains.map(\.id).filter { newValue.contains($0) }
            let added = ordered.first { !windowState.selectedTrainIDs.contains($0) }
            windowState.selectTrains(ordered, primary: added ?? selectedTrainID)
        }
    }

    var selectedPageID: DiagramPage.ID? {
        get { windowState.selectedPageID }
        set { windowState.selectedPageID = newValue }
    }
    var selectedRailwayName: String? {
        get { windowState.selectedRailwayName }
        set { windowState.selectedRailwayName = newValue }
    }
    var searchText: String {
        get { windowState.searchText }
        set { windowState.searchText = newValue }
    }
    var activeCategories: Set<String> {
        get { windowState.activeCategories }
        set { windowState.activeCategories = newValue }
    }
    var activeTags: Set<String> {
        get { windowState.activeTags }
        set { windowState.activeTags = newValue }
    }
    var scale: CGFloat {
        get { windowState.scale }
        set { windowState.scale = newValue }
    }
    var isImporting: Bool {
        get { windowState.isImporting }
        set { windowState.isImporting = newValue }
    }
    var isOpenConfirmationPresented: Bool {
        get { windowState.isOpenConfirmationPresented }
        set { windowState.isOpenConfirmationPresented = newValue }
    }
    var pendingOpenURL: URL? {
        get { windowState.pendingOpenURL }
        set { windowState.pendingOpenURL = newValue }
    }
    var isInspectorVisible: Bool {
        get { windowState.isInspectorVisible }
        set { windowState.isInspectorVisible = newValue }
    }
    var isAnalysisPresented: Bool {
        get { windowState.isAnalysisPresented }
        set { windowState.isAnalysisPresented = newValue }
    }
    var isRailwayEditorPresented: Bool {
        get { windowState.isRailwayEditorPresented }
        set { windowState.isRailwayEditorPresented = newValue }
    }
    var isPageEditorPresented: Bool {
        get { windowState.isPageEditorPresented }
        set { windowState.isPageEditorPresented = newValue }
    }
    var isRoutingEditorPresented: Bool {
        get { windowState.isRoutingEditorPresented }
        set { windowState.isRoutingEditorPresented = newValue }
    }
    var isRouteFinderPresented: Bool {
        get { windowState.isRouteFinderPresented }
        set { windowState.isRouteFinderPresented = newValue }
    }
    var isComparisonPresented: Bool {
        get { windowState.isComparisonPresented }
        set { windowState.isComparisonPresented = newValue }
    }
    var isIntervalExchangePresented: Bool {
        get { windowState.isIntervalExchangePresented }
        set { windowState.isIntervalExchangePresented = newValue }
    }
    var isTimetableAdjustPresented: Bool {
        get { windowState.isTimetableAdjustPresented }
        set { windowState.isTimetableAdjustPresented = newValue }
    }
    var isTypeRulesPresented: Bool {
        get { windowState.isTypeRulesPresented }
        set { windowState.isTypeRulesPresented = newValue }
    }
    var isTagEditorPresented: Bool {
        get { windowState.isTagEditorPresented }
        set { windowState.isTagEditorPresented = newValue }
    }
    var isSavedFilterEditorPresented: Bool {
        get { windowState.isSavedFilterEditorPresented }
        set { windowState.isSavedFilterEditorPresented = newValue }
    }
    var status: String {
        get { windowState.status }
        set { windowState.status = newValue }
    }
    /// Transient analysis output; not authoritative document data.
    var comparisonResults: [TimetableDifference] = []
    var sourceURL: URL? {
        get { session.sourceURL }
        set { session.sourceURL = newValue }
    }
    typealias SaveDestinationPicker = @MainActor (String, @escaping @MainActor (URL?) -> Void) -> Void
    private let saveDestinationPicker: SaveDestinationPicker?
    /// Legacy flag writes bridge to state identity; transactions derive this value.
    var isDirty: Bool {
        get { session.isDirty }
        set {
            if newValue { session.markLegacyDirty() }
            // A legacy flag assignment cannot prove that any bytes were saved.
            // false is deliberately ignored; only successful full saves confirm it.
        }
    }

    init(document: DiagramDocument, saveDependencies: DocumentSaveService.Dependencies = .init(),
         saveDestinationPicker: SaveDestinationPicker? = nil) {
        var initial = document
        for name in Set(document.trains.flatMap(\.tags)).sorted()
        where !initial.tagDefinitions.contains(where: { $0.name == name }) {
            initial.tagDefinitions.append(TrainTagDefinition(name: name))
        }
        self.session = DocumentSession(document: initial, saveDependencies: saveDependencies)
        self.saveDestinationPicker = saveDestinationPicker
        self.selectedPageID = document.pages.first?.id
        self.selectedRailwayName = document.pages.first?.railwayNames.first ?? document.railways.first?.name
    }
    var filteredTrains: [Train] {
        document.trains.filter { train in
            let textMatch = searchText.isEmpty || train.allNumbers.contains(where: { $0.localizedStandardContains(searchText) }) || train.category.localizedStandardContains(searchText) || train.tags.contains(where: { $0.localizedStandardContains(searchText) })
            let categoryMatch = activeCategories.isEmpty || activeCategories.contains(train.category)
            let tagMatch = activeTags.isEmpty || !activeTags.isDisjoint(with: train.tags)
            return textMatch && categoryMatch && tagMatch
        }
    }
    var canvasTrains: [Train] { filteredTrains }
    var trainCategories: [String] { Array(Set(document.trains.map(\.category))).sorted() }
    var trainTags: [String] { Array(Set(document.tagDefinitions.map(\.name) + document.trains.flatMap(\.tags))).sorted() }
    var selectedTrain: Train? { document.trains.first { $0.id == selectedTrainID } }
    var activePage: DiagramPage { document.pages.first(where: { $0.id == selectedPageID }) ?? document.pages.first ?? DiagramPage(name: "默认运行图", railwayNames: document.railways.map(\.name)) }
    var activePageIndex: Int { document.pages.firstIndex(where: { $0.id == activePage.id }) ?? 0 }
    var activeRailway: Railway {
        if let selectedRailwayName,
           activePage.railwayNames.contains(selectedRailwayName),
           let railway = document.railways.first(where: { $0.name == selectedRailwayName }) {
            return railway
        }
        return document.railways.first(where: { activePage.railwayNames.contains($0.name) }) ?? document.railway
    }
    var pageRailways: [Railway] {
        railways(on:activePage)
    }
    func railways(on page:DiagramPage) -> [Railway] {
        page.railwayNames.compactMap { name in
            let matches = document.railways.filter { $0.name == name }
            return matches.count == 1 ? matches[0] : nil
        }
    }
    var activeRailwayIndex: Int { document.railways.firstIndex(where: { $0.name == activeRailway.name }) ?? 0 }

    /// Sidebar is the only page/railway selector. Keep a railway when it
    /// belongs to the newly selected page; otherwise choose its first actual
    /// line. These are window selections, not document mutations.
    func selectNavigationPage(_ id:DiagramPage.ID) {
        guard let page=document.pages.first(where:{$0.id==id}) else{return}
        selectedPageID=page.id
        let lines=railways(on:page)
        if !lines.contains(where:{$0.name==selectedRailwayName}) {selectedRailwayName=lines.first?.name}
    }

    func selectNavigationRailway(_ id:UUID) {
        guard let railway=pageRailways.first(where:{$0.id==id}) else{return}
        selectedRailwayName=railway.name
    }

    func requestOpen(_ url: URL) {
        if let nativeOpenHandler { nativeOpenHandler(url); return }
        do {
            if let owner = try session.fileRegistry.existingOwner(of: url) {
                session.fileRegistry.activate(owner); return
            }
        } catch { status = "无法读取该运行图：\(error.localizedDescription)"; return }
        guard isDirty else { open(url); return }
        pendingOpenURL = url
        isOpenConfirmationPresented = true
    }

    func confirmOpenDiscardingChanges() {
        guard let url = pendingOpenURL else { return }
        pendingOpenURL = nil
        isOpenConfirmationPresented = false
        open(url)
    }

    func cancelPendingOpen() {
        pendingOpenURL = nil
        isOpenConfirmationPresented = false
    }

    func open(_ url: URL) {
        if let nativeOpenHandler { nativeOpenHandler(url); return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let permit: OpenDocumentRegistry.Permit
            switch try session.fileRegistry.beginOpen(url, session: session) {
            case .existing: return
            case .reserved(let reservation): permit = reservation
            }
            defer { session.fileRegistry.release(permit) }
            let loaded = try DocumentLoadService.load(from: url)
            try session.fileRegistry.validate(permit, session: session)
            acceptLoadedDocument(loaded, from: url)
        } catch { status = "无法读取该运行图：\(error.localizedDescription)" }
    }
    func acceptLoadedDocument(_ loaded: DocumentLoadService.LoadedDocument, from url: URL) {
        session.replaceDocument(loaded.document, importMetadata: loaded.metadata)
        selectedTrainID = document.trains.first?.id
        selectedPageID = document.pages.first?.id
        selectedRailwayName = document.pages.first?.railwayNames.first ?? document.railways.first?.name
        sourceURL = url
        status = "已打开 \(url.lastPathComponent)"
        if !session.importDiagnostics.isEmpty {
            status += "（\(session.importDiagnostics.count) 项导入提示" + (session.importSafetyPolicy == .requiresSaveAs ? "；需另存，原始文件受保护）" : "）")
        }
    }
    func newDiagram() { session.replaceDocument(.preview); selectedTrainID = nil; selectedPageID = document.pages.first?.id; selectedRailwayName = document.pages.first?.railwayNames.first ?? document.railways.first?.name; sourceURL = nil; status = "已创建运行图" }
    func refresh() { status = "已重新铺画 · \(document.trains.filter(\.visible).count) 列车" }
    func setAllTrainVisibility(_ visible: Bool) {
        guard document.trains.contains(where: { $0.visible != visible }) else { return }
        let committed = session.performTransaction(.init("全部运行线显隐")) { candidate in
            for index in candidate.trains.indices { candidate.trains[index].visible = visible }
            return .changed
        }
        guard committed else { return }
        status = visible ? "已显示全部列车运行线" : "已隐藏全部列车运行线"
    }
    func showAllTrains() { setAllTrainVisibility(true) }

    /// Store-owned presentation mutation for the native inspector.  In
    /// particular, a canonical train-number change must also rewrite qETRC's
    /// routing and path references; mutating a SwiftUI binding directly cannot
    /// uphold that invariant or register an undo step.
    func updateTrainPresentation(id: Train.ID, number: String? = nil, downNumber: String? = nil, upNumber: String? = nil, category: String? = nil, passenger: Int? = nil, color: Color? = nil, lineWidth: Double? = nil, lineStyle: Int? = nil, visible: Bool? = nil) {
        guard let index = document.trains.firstIndex(where: { $0.id == id }) else { return }
        let oldNumber = document.trains[index].number
        if let number {
            guard !number.isEmpty else { status = "车次不能为空"; return }
            guard number == oldNumber || !document.trains.contains(where: { $0.number == number }) else { status = "车次 \(number) 已存在"; return }
        }
        let old = document.trains[index]
        var updated = old
        if let number { updated.number = number }
        if let downNumber { updated.downNumber = downNumber }
        if let upNumber { updated.upNumber = upNumber }
        if let category { updated.applyCategory(category) }
        if let passenger { updated.passenger = passenger }
        if let color { updated.color = color; updated.colorHex = color.hexString }
        if let lineWidth { updated.lineWidth = max(0, lineWidth) }
        if let lineStyle { updated.lineStyle = min(max(lineStyle, 0), 5) }
        if let visible { updated.visible = visible }
        guard updated.number != old.number || updated.downNumber != old.downNumber || updated.upNumber != old.upNumber
            || updated.category != old.category || updated.passenger != old.passenger
            || updated.color != old.color || updated.colorHex != old.colorHex
            || updated.lineWidth != old.lineWidth || updated.lineStyle != old.lineStyle || updated.visible != old.visible else { return }
        let newNumber = updated.number
        guard newNumber == oldNumber || document.trains.filter({ $0.number == oldNumber }).count == 1 else {
            status = "原车次存在歧义，不能安全改写名称引用"; return
        }
        let committed = session.performTransaction(.init("更新列车属性")) { candidate in
            candidate.resolvePathReferences()
            candidate.trains[index] = updated
            if newNumber != oldNumber {
                for routingIndex in candidate.routings.indices {
                    candidate.routings[routingIndex].entries = candidate.routings[routingIndex].entries.map {
                        var entry = $0
                        if entry.trainNumber == oldNumber { entry.trainNumber = newNumber }
                        return entry
                    }
                }
                for pathIndex in candidate.paths.indices {
                    candidate.paths[pathIndex].trainReferences = candidate.paths[pathIndex].trainReferences.map {
                        if case .resolved(let trainID, _, let order) = $0, trainID == id {
                            return .resolved(trainID: id, originalName: newNumber, pathOrder: order)
                        }
                        return $0
                    }
                }
            }
            return .changed
        }
        guard committed else { return }
        status = newNumber == oldNumber ? "已更新列车 \(newNumber)" : "已更名列车 \(oldNumber) → \(newNumber)"
    }

    func addTrain() {
        let first = document.railway.stations.first?.name ?? "始发站"
        let last = document.railway.stations.last?.name ?? "终到站"
        appendNewTrain(Train(number: "新建列车", category: "未分类", origin: first, destination: last, color: .accentColor,
                             stops: [.init(station: first, arrival: 480, departure: 480),
                                     .init(station: last, arrival: 600, departure: 600)]))
    }

    @discardableResult
    func createBlankTrain(number: String, category: String, origin: String, destination: String) -> Bool {
        let number = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty, !document.trains.contains(where: { $0.number == number }) else {
            status = number.isEmpty ? "车次不能为空" : "车次 \(number) 已存在"
            return false
        }
        var train = Train(number: number, category: category, origin: origin, destination: destination,
                          color: .accentColor, stops: [])
        train.applyCategory(category)
        return appendNewTrain(train)
    }

    @discardableResult
    func commitRulerPaint(_ preview:RulerPaintPlanner.Preview,paintRules:RailwayHeadwayRules?) -> Bool {
        guard preview.canAdopt else {return false}
        return commitRulerPaint(preview.train,documentID:preview.docID,revision:preview.revision,
            adjustmentPlan:preview.adjustment,maximumAdjustedTrains:preview.maximumAdjustedTrains,
            forbidRailwayID:preview.forbidRailwayID,forbidSelection:preview.forbidSelection,paintRules:paintRules)
    }

    func commitRulerPaint(_ train:Train, documentID:UUID, revision:DocumentRevision,
                          adjustment:ExistingTrainAdjustmentAdvice.Suggestion?=nil,
                          adjustmentPlan:ExistingTrainAdjustmentAdvice.Plan?=nil, maximumAdjustedTrains:Int?=nil,
                          forbidRailwayID:UUID?=nil,forbidSelection:ForbidPolicy.Selection = .all,paintRules:RailwayHeadwayRules?=nil)->Bool {
        guard documentID == session.documentID, revision == session.revision,
              !document.trains.contains(where:{$0.number==train.number}), train.stops.count>=2 else { return false }
        guard maximumAdjustedTrains.map({$0>=0}) ?? true else{return false}
        let plan=adjustmentPlan ?? adjustment.map{.init(adjustments:[$0])} ?? .init(adjustments:[])
        guard maximumAdjustedTrains.map({plan.affectedCount<=$0}) ?? true,
              session.performTransaction(.init("采纳排图方案"),{ candidate in
            if let rules=paintRules {
                guard rules.valid,let i=candidate.railways.firstIndex(where:{$0.id==forbidRailwayID}) else{return .unchanged}
                let prior=candidate.railways[i].headwayRules ?? .legacyDiagnostic
                guard rules.trackingSeconds>=prior.trackingSeconds,rules.stationClearanceSeconds>=prior.stationClearanceSeconds else{return .unchanged}
                candidate.railways[i].headwayRules=rules
            }
            let validation=forbidRailwayID.map{ForbidPolicy.filtering(candidate,railwayID:$0,selection:forbidSelection)} ?? candidate
            guard let adopted=ExistingTrainAdjustmentAdvice.applying(plan,proposed:train,to:validation) else{return .unchanged}
            candidate.trains=adopted.trains
            return .changed
        }) else{return false}
        selectedTrainID=train.id
        status="已铺画 \(train.number)，调整既有车 \(plan.affectedCount) 趟，可一次撤销。"
        windowState.trainRevealRequest=UUID()
        windowState.viewportRequest = .init(action:.revealTrain(train.id))
        return true
    }

    var existingStationNames:[String] {
        var seen=Set<String>(); return document.railways.flatMap(\.stations).map(\.name).filter { seen.insert($0).inserted }
    }

    @discardableResult
    private func appendNewTrain(_ train: Train) -> Bool {
        guard session.performTransaction(.init("添加列车"), { candidate in
            candidate.trains.append(train)
            return .changed
        }) else { return false }
        selectedTrainID = train.id
        status = "已添加列车 \(train.number)"
        return true
    }

    struct TrainCopyDraft {
        struct Row: Identifiable {
            let sourceID: Train.ID
            let sourceNumber: String
            let offsetSeconds: Int64
            fileprivate let train: Train
            var number: String
            var id: Train.ID { train.id }
            var stopCount: Int { train.stops.count }
        }

        fileprivate let documentID: UUID
        fileprivate let revision: DocumentRevision
        var rows: [Row]
        var offsetSeconds: Int64 { rows.first?.offsetSeconds ?? 0 }
    }

    func prepareTrainCopies(targets: Set<Train.ID>, offset: Int) -> TrainCopyDraft? {
        let (seconds, overflow) = Int64(offset).multipliedReportingOverflow(by: 60)
        guard !overflow else { status = "时间偏移超出范围"; return nil }
        return prepareTrainCopies(targets: targets, offsetSeconds: seconds)
    }

    func prepareAnchoredTrainCopy(sourceID: Train.ID, anchor: TrainCopyTiming.Anchor.ID,
                                  target: TrainTimeValue, number: String) -> TrainCopyDraft? {
        guard let source = document.trains.first(where: { $0.id == sourceID }),
              !number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !document.trains.contains(where: { $0.number == number.trimmingCharacters(in: .whitespacesAndNewlines) }),
              let targetSeconds = target.secondsSinceStart else {
            status = "请选择模板并输入有效、不重复的新车次及目标时刻"
            return nil
        }
        do {
            let anchors = try TrainCopyTiming.anchors(source.stops, periodHours: document.options.periodHours)
            guard let original = anchors.first(where: { $0.id == anchor }) else {
                status = "所选锚点已失效"
                return nil
            }
            let (seconds, overflow) = targetSeconds.subtractingReportingOverflow(original.seconds)
            guard !overflow else { status = "时间偏移超出范围"; return nil }
            guard var draft = prepareTrainCopies(targets: [sourceID], offsetSeconds: seconds) else { return nil }
            draft.rows[0].number = number
            return draft
        } catch {
            status = error.localizedDescription
            return nil
        }
    }

    func prepareTrainCopies(targets: Set<Train.ID>, offsetSeconds: Int64, rebaseFirstCycle: Bool = false) -> TrainCopyDraft? {
        prepareTrainCopies(targets: targets, offsets: [offsetSeconds], rebaseFirstCycle: rebaseFirstCycle)
    }

    // Keep both generated rows and timetable records bounded independently of the time limit.
    private static let copyOffsetLimit: UInt64 = 86_399
    private static let copyRowLimit = 1_440
    private static let copyStopLimit = 100_000

    func maximumTrainCopyCount(targets: Set<Train.ID>, intervalSeconds: Int64) -> Int {
        let budget = maximumScheduledCopyCount(targets: targets, intervalSeconds: intervalSeconds)
        guard budget > 0, let period = TrainTimeCalculations.periodSeconds(document.options.periodHours) else { return 0 }
        var maximum = budget
        for source in document.trains where targets.contains(source.id) {
            guard let first = source.stops.lazy.compactMap({ $0.arrivalTime.seconds ?? $0.departureTime.seconds }).first else { continue }
            guard first < period else { return 0 }
            // The first recorded clock must still be in the initial cycle after shifting.
            // Later whole-cycle crossings are represented by the stop order.
            let available = intervalSeconds < 0 ? first : period - 1 - first
            maximum = min(maximum, Int(UInt64(available) / intervalSeconds.magnitude))
        }
        return maximum
    }

    private func maximumScheduledCopyCount(targets: Set<Train.ID>, intervalSeconds: Int64) -> Int {
        let sources = document.trains.filter { targets.contains($0.id) }
        guard !sources.isEmpty, sources.count == targets.count, intervalSeconds != 0 else { return 0 }
        let byTime = Int(Self.copyOffsetLimit / intervalSeconds.magnitude)
        var stopsPerCopy = 0
        for source in sources {
            guard source.stops.count <= Self.copyStopLimit - stopsPerCopy else { return 0 }
            stopsPerCopy += source.stops.count
        }
        let byStops = stopsPerCopy > 0 ? Self.copyStopLimit / stopsPerCopy : Self.copyRowLimit
        return min(byTime, Self.copyRowLimit / sources.count, byStops)
    }

    func prepareIntervalTrainCopies(targets: Set<Train.ID>, intervalSeconds: Int64, count: Int) -> TrainCopyDraft? {
        guard !targets.isEmpty, count > 0, intervalSeconds != 0 else {
            status = "请选择列车，并输入非零间隔和有效的复制数量"
            return nil
        }
        guard count <= Self.copyOffsetLimit / intervalSeconds.magnitude else {
            status = "时间间隔乘以复制数量必须小于 24 小时"
            return nil
        }
        guard count <= maximumScheduledCopyCount(targets: targets, intervalSeconds: intervalSeconds) else {
            status = "超出当前选择允许的复制数量，请减少数量或减少所选列车"
            return nil
        }
        return prepareTrainCopies(targets: targets, offsets: (1...count).map { intervalSeconds * Int64($0) })
    }

    private func prepareTrainCopies(targets: Set<Train.ID>, offsets: [Int64], rebaseFirstCycle: Bool = false) -> TrainCopyDraft? {
        let sources = document.trains.filter { targets.contains($0.id) }
        guard !targets.isEmpty, sources.count == targets.count else {
            status = "请选择仍在当前运行图中的列车"
            return nil
        }
        var existing = Set(document.trains.map(\.number))
        var nextSuffix: [String: Int] = [:]
        var rows: [TrainCopyDraft.Row] = []
        rows.reserveCapacity(sources.count * offsets.count)
        for source in sources {
            var offset = offsets[0]
            do {
                let shift = offset == 0 ? nil : try TrainCopyTiming.prepareShift(source.stops, periodHours: document.options.periodHours)
                for seconds in offsets {
                    offset = seconds
                    let stops = try shift?(seconds, rebaseFirstCycle) ?? source.stops
                    let number = uniqueCopyNumber(for: source.number, existing: &existing,
                                                  nextSuffix: &nextSuffix, numbered: offsets.count > 1)
                    let train = copiedTrain(from: source, number: number, stops: stops)
                    rows.append(.init(sourceID: source.id, sourceNumber: source.number, offsetSeconds: seconds,
                                      train: train, number: number))
                }
            } catch {
                status = "\(source.number) · \(TrainTimeCalculations.displayOffset(offset))：\(error.localizedDescription)"
                return nil
            }
        }
        return .init(documentID: session.documentID, revision: session.revision, rows: rows)
    }

    @discardableResult
    func commitTrainCopies(_ draft: TrainCopyDraft, selectCopies: Bool = true) -> Int {
        guard draft.documentID == session.documentID, draft.revision == session.revision,
              !draft.rows.isEmpty else {
            status = "运行图已变化，请重新预览副本"
            return 0
        }
        var names = Set(document.trains.map(\.number))
        var copies: [Train] = []
        for row in draft.rows {
            let number = row.number.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty, names.insert(number).inserted else {
                status = number.isEmpty ? "副本车次不能为空" : "车次 \(number) 重复"
                return 0
            }
            var train = row.train
            train.number = number
            copies.append(train)
        }
        let committed = session.performTransaction(.init("批量复制运行线")) { candidate in
            candidate.resolvePathReferences()
            let assignments = Dictionary(uniqueKeysWithValues: Set(draft.rows.map(\.sourceID)).map { source in
                (source, candidate.orderedPathAssignments(for: source).map { assignment in
                    (assignment.path, candidate.paths[assignment.path].trainReferences[assignment.member].pathOrder)
                })
            })
            for (row, copy) in zip(draft.rows, copies) {
                for (path, order) in assignments[row.sourceID] ?? [] {
                    candidate.paths[path].trainReferences.append(
                        .resolved(trainID: copy.id, originalName: copy.number, pathOrder: order))
                }
            }
            candidate.trains.append(contentsOf: copies)
            return .changed
        }
        guard committed else { status = "未能创建副本"; return 0 }
        if selectCopies {
            windowState.selectTrains(copies.map(\.id), primary: copies.last?.id)
        } else {
            selectedTrainID = copies.last?.id
        }
        status = "已复制 \(copies.count) 趟列车"
        return copies.count
    }

    func duplicateSelectedTrain(offset: Int = 5) {
        let (seconds, overflow) = Int64(offset).multipliedReportingOverflow(by: 60)
        guard !overflow, let id = selectedTrainID,
              let draft = prepareTrainCopies(targets: [id], offsetSeconds: seconds, rebaseFirstCycle: true) else { return }
        commitTrainCopies(draft, selectCopies: false)
    }

    @discardableResult
    func duplicateFilteredTrains(offset: Int = 5, targets: Set<Train.ID>? = nil, selectCopies: Bool = false) -> Int {
        guard let draft = prepareTrainCopies(targets: batchTrainTargets(targets), offset: offset) else { return 0 }
        return commitTrainCopies(draft, selectCopies: selectCopies)
    }

    private func uniqueCopyNumber(for number: String, existing: inout Set<String>,
                                  nextSuffix: inout [String: Int], numbered: Bool) -> String {
        let base = "\(number)-副本"
        if !numbered, existing.insert(base).inserted { return base }
        var suffix = nextSuffix[base] ?? (numbered ? 1 : 2)
        while !existing.insert("\(base)\(suffix)").inserted { suffix += 1 }
        nextSuffix[base] = suffix + 1
        return "\(base)\(suffix)"
    }

    private func copiedTrain(from source: Train, number: String, stops: [TimetableStop]) -> Train {
        return Train(number: number, downNumber: "", upNumber: "", category: source.category, passenger: source.passenger,
              origin: source.origin, destination: source.destination,
              color: source.color, colorHex: source.colorHex, lineWidth: source.lineWidth,
              lineStyle: source.lineStyle, visible: source.visible, autoItem: source.autoItem,
              stops: stops, tags: source.tags, preservedPayload: source.preservedPayload)
    }

    /// Splits the selected train after the specified timetable row.  The first
    /// part retains the original train number; the following part receives a
    /// unique continuation number.  Terminal timing follows qETRC's split
    /// semantics (a terminal has arrival == departure), and routing/path
    /// references are expanded in place rather than left stale.
    @discardableResult
    func splitSelectedTrain(after stopIndex: Int) -> Bool {
        guard let selectedID = selectedTrainID,
              let trainIndex = document.trains.firstIndex(where: { $0.id == selectedID }) else { return false }
        let source = document.trains[trainIndex]
        guard source.stops.indices.contains(stopIndex), stopIndex + 1 < source.stops.count else {
            status = "请选择列车中间的经停站作为拆分点"
            return false
        }
        var existing = Set(document.trains.map(\.number))
        existing.remove(source.number)
        let continuationNumber = uniqueContinuationNumber(for: source.number, existing: &existing)
        var firstStops = Array(source.stops[...stopIndex])
        var secondStops = Array(source.stops[(stopIndex + 1)...])
        firstStops[firstStops.count - 1].departureTime = firstStops[firstStops.count - 1].arrivalTime
        secondStops[0].arrivalTime = secondStops[0].departureTime
        let first = Train(number: source.number, downNumber: source.downNumber, upNumber: source.upNumber, category: source.category, passenger: source.passenger,
                          origin: firstStops[0].station, destination: firstStops.last?.station ?? source.destination,
                          color: source.color, colorHex: source.colorHex, lineWidth: source.lineWidth,
                          lineStyle: source.lineStyle, visible: source.visible, autoItem: source.autoItem, stops: firstStops,
                          tags: source.tags, preservedPayload: source.preservedPayload)
        let second = Train(number: continuationNumber, downNumber: "", upNumber: "", category: source.category, passenger: source.passenger,
                           origin: secondStops[0].station, destination: secondStops.last?.station ?? source.destination,
                           color: source.color, colorHex: source.colorHex, lineWidth: source.lineWidth,
                           lineStyle: source.lineStyle, visible: source.visible, autoItem: source.autoItem, stops: secondStops,
                           tags: source.tags, preservedPayload: source.preservedPayload)
        session.performTransaction(.init("拆分车次")) { candidate in
        candidate.removePathAssignments(for: [source.id])
        candidate.trains.replaceSubrange(trainIndex...trainIndex, with: [first, second])
        for routingIndex in candidate.routings.indices {
            candidate.routings[routingIndex].entries = candidate.routings[routingIndex].entries.flatMap { entry in
                guard entry.trainNumber == source.number else { return [entry] }
                return [
                    RoutingEntry(trainNumber: source.number, link: entry.link, virtual: false),
                    RoutingEntry(trainNumber: continuationNumber, link: entry.link, virtual: false)
                ]
            }
        }
        return .changed
        }
        selectedTrainID = first.id
        isDirty = true
        status = "已将 \(source.number) 拆分为 \(source.number) 和 \(continuationNumber)"
        return true
    }

    private func uniqueContinuationNumber(for number: String, existing: inout Set<String>) -> String {
        let base = "\(number)-续"
        var candidate = base
        var suffix = 1
        while existing.contains(candidate) {
            suffix += 1
            candidate = "\(base)\(suffix)"
        }
        existing.insert(candidate)
        return candidate
    }

    /// Merges the selected train with a following train.  If both timetable
    /// pieces meet at the same station, that handover row is collapsed into one
    /// stop; otherwise the two tables are joined without inventing a station.
    /// The selected train number remains the canonical reference.
    @discardableResult
    func mergeSelectedTrain(with followingID: Train.ID) -> Bool {
        guard let selectedID = selectedTrainID,
              selectedID != followingID,
              let firstIndex = document.trains.firstIndex(where: { $0.id == selectedID }),
              let secondIndex = document.trains.firstIndex(where: { $0.id == followingID }) else { return false }
        let first = document.trains[firstIndex]
        let second = document.trains[secondIndex]
        guard !first.stops.isEmpty, !second.stops.isEmpty else {
            status = "合并车次需要两段非空时刻表"
            return false
        }
        if first.stops.last?.station == second.stops.first?.station,
           (first.stops.last?.hasKnownTimes != true || second.stops.first?.hasKnownTimes != true) {
            status = "交接站含未知或非法时刻，不能安全合并记录"; return false
        }
        var stops = first.stops
        if stops.last?.station == second.stops.first?.station, var handover = stops.popLast() {
            let next = second.stops[0]
            if let old = handover.departureTime.seconds, let new = next.departureTime.seconds, new > old {
                handover.departureTime = next.departureTime
            }
            handover.business = handover.business || next.business
            if handover.track.isEmpty { handover.track = next.track }
            if handover.note.isEmpty { handover.note = next.note }
            else if !next.note.isEmpty && handover.note != next.note { handover.note += "；\(next.note)" }
            stops.append(handover)
            stops.append(contentsOf: second.stops.dropFirst())
        } else {
            stops.append(contentsOf: second.stops)
        }
        let merged = Train(number: first.number, downNumber: first.downNumber, upNumber: first.upNumber, category: first.category, passenger: first.passenger,
                           origin: stops[0].station, destination: stops.last?.station ?? first.destination,
                           color: first.color, colorHex: first.colorHex, lineWidth: first.lineWidth,
                           lineStyle: first.lineStyle, visible: first.visible, autoItem: first.autoItem, stops: stops,
                           tags: Array(Set(first.tags + second.tags)).sorted(), preservedPayload: first.preservedPayload)
        let insertionIndex = min(firstIndex, secondIndex)
        let removalIndices = [firstIndex, secondIndex].sorted(by: >)
        session.performTransaction(.init("合并车次")) { candidate in
        candidate.removePathAssignments(for: [first.id, second.id])
        for index in removalIndices { candidate.trains.remove(at: index) }
        candidate.trains.insert(merged, at: insertionIndex)
        for routingIndex in candidate.routings.indices {
            let rewritten = candidate.routings[routingIndex].entries.map { entry -> RoutingEntry in
                entry.trainNumber == second.number
                    ? RoutingEntry(trainNumber: first.number, link: entry.link, virtual: false)
                    : entry
            }
            candidate.routings[routingIndex].entries = rewritten.reduce(into: []) { result, entry in
                if result.last?.trainNumber != entry.trainNumber { result.append(entry) }
            }
        }
        return .changed
        }
        selectedTrainID = merged.id
        isDirty = true
        status = "已合并 \(first.number) 与 \(second.number)"
        return true
    }

    func addPage() {
        captureUndo()
        let name = "运行图 \(document.pages.count + 1)"
        let page = DiagramPage(name: name, railwayNames: document.railways.map(\.name))
        document.pages.append(page)
        selectedPageID = page.id
        isDirty = true
        status = "已添加 \(name)"
    }

    /// Applies user-editable page metadata as one undoable Store mutation. The
    /// page remains a value model; SwiftUI never owns document state.
func updateActivePage(name: String? = nil, note: String? = nil, startHour: Int? = nil, endHour: Int? = nil, secondsPerPixel: Double? = nil, pixelsPerKilometer: Double? = nil, secondsPerPixelY: Double? = nil, minuteMarkGapPixels: Double? = nil, minutesPerVerticalLine: Double? = nil, minutesPerVerticalSecond: Double? = nil, minutesPerVerticalBold: Double? = nil, dashSecondLevelVerticalLines: Bool? = nil, defaultGridWidth: Double? = nil, boldGridWidth: Double? = nil, validWidth: Int? = nil, gridColorHex: String? = nil, textColorHex: String? = nil, backgroundColorHex: String? = nil, inverseColors: Bool? = nil, hiddenCategories: Set<String>? = nil, showLinkLines: Int? = nil, showNonLocalLinkLines: Bool? = nil, maxLinkLineDuration: Int? = nil, linkLineLabelType: Int? = nil, linkLineColor: Int? = nil, floatingLinkLine: Bool? = nil, baseLinkHeight: Int? = nil, stepLinkHeight: Int? = nil, showRulerBar: Bool? = nil, showMileBar: Bool? = nil, showCountBar: Bool? = nil, avoidLabelOverlap: Bool? = nil, startLabelHeight: Int? = nil, endLabelHeight: Int? = nil, baseLabelHeight: Int? = nil, stepLabelHeight: Int? = nil, trainLabelColor: Int? = nil, trainNameMarkStyle: Int? = nil, showEndTrainName: Bool? = nil, hideStartLabelStarting: Bool? = nil, hideStartLabelNonStarting: Bool? = nil, hideEndLabelTerminal: Bool? = nil, hideEndLabelNonTerminal: Bool? = nil, hideEndLabelLink: Bool? = nil, showLineInStation: Bool? = nil, showFullTrainName: Bool? = nil, showTimeMark: Int? = nil, secondRoundOption: Int? = nil, showStationLevel: Int? = nil, boldLineLevel: Int? = nil) {
        guard document.pages.indices.contains(activePageIndex) else { return }
        let old = document.pages[activePageIndex]
        var updated = old
        if let name { updated.name = name }
        if let note { updated.note = note }
        if let startHour { updated.startHour = startHour }
        if let endHour { updated.endHour = endHour }
        if let secondsPerPixel { updated.secondsPerPixel = max(1, secondsPerPixel) }
        if let secondsPerPixelY { updated.secondsPerPixelY = min(max(secondsPerPixelY, 0.1), 120) }
        if let minuteMarkGapPixels { updated.minuteMarkGapPixels = min(max(minuteMarkGapPixels, 1), 10_000) }
        if let pixelsPerKilometer { updated.pixelsPerKilometer = min(max(pixelsPerKilometer, 0.1), 100) }
        if let minutesPerVerticalLine { updated.minutesPerVerticalLine = max(0.1, minutesPerVerticalLine) }
        if let minutesPerVerticalSecond { updated.minutesPerVerticalSecond = max(updated.minutesPerVerticalLine, minutesPerVerticalSecond) }
        if let minutesPerVerticalBold { updated.minutesPerVerticalBold = max(updated.minutesPerVerticalSecond, minutesPerVerticalBold) }
        if let dashSecondLevelVerticalLines { updated.dashSecondLevelVerticalLines = dashSecondLevelVerticalLines }
        if let defaultGridWidth { updated.defaultGridWidth = min(max(defaultGridWidth, 0.1), 10) }
        if let boldGridWidth { updated.boldGridWidth = min(max(boldGridWidth, 0.1), 10) }
        if let validWidth { updated.validWidth = min(max(validWidth, 1), 64) }
        if let gridColorHex { updated.gridColorHex = gridColorHex }
        if let textColorHex { updated.textColorHex = textColorHex }
        if let backgroundColorHex { updated.backgroundColorHex = backgroundColorHex }
        if let inverseColors { updated.inverseColors = inverseColors }
        if let hiddenCategories { updated.hiddenCategories = hiddenCategories }
        if let showLinkLines { updated.showLinkLines = min(max(showLinkLines, 0), 2) }
        if let showNonLocalLinkLines { updated.showNonLocalLinkLines = showNonLocalLinkLines }
        if let maxLinkLineDuration { updated.maxLinkLineDuration = max(0, maxLinkLineDuration) }
        if let linkLineLabelType { updated.linkLineLabelType = min(max(linkLineLabelType, 0), 2) }
        if let linkLineColor { updated.linkLineColor = min(max(linkLineColor, 0), 1) }
        if let floatingLinkLine { updated.floatingLinkLine = floatingLinkLine }
        if let baseLinkHeight { updated.baseLinkHeight = max(0, baseLinkHeight) }
        if let stepLinkHeight { updated.stepLinkHeight = max(0, stepLinkHeight) }
        if let showRulerBar { updated.showRulerBar = showRulerBar }
        if let showMileBar { updated.showMileBar = showMileBar }
        if let showCountBar { updated.showCountBar = showCountBar }
        if let avoidLabelOverlap { updated.avoidLabelOverlap = avoidLabelOverlap }
        if let startLabelHeight { updated.startLabelHeight = max(0, startLabelHeight) }
        if let endLabelHeight { updated.endLabelHeight = max(0, endLabelHeight) }
        if let baseLabelHeight { updated.baseLabelHeight = max(0, baseLabelHeight) }
        if let stepLabelHeight { updated.stepLabelHeight = max(0, stepLabelHeight) }
        if let trainLabelColor { updated.trainLabelColor = min(max(trainLabelColor, 0), 1) }
        if let trainNameMarkStyle { updated.trainNameMarkStyle = min(max(trainNameMarkStyle, 0), 1) }
        if let showEndTrainName { updated.showEndTrainName = showEndTrainName }
        if let hideStartLabelStarting { updated.hideStartLabelStarting = hideStartLabelStarting }
        if let hideStartLabelNonStarting { updated.hideStartLabelNonStarting = hideStartLabelNonStarting }
        if let hideEndLabelTerminal { updated.hideEndLabelTerminal = hideEndLabelTerminal }
        if let hideEndLabelNonTerminal { updated.hideEndLabelNonTerminal = hideEndLabelNonTerminal }
        if let hideEndLabelLink { updated.hideEndLabelLink = hideEndLabelLink }
        if let showLineInStation { updated.showLineInStation = showLineInStation }
        if let showFullTrainName { updated.showFullTrainName = showFullTrainName }
        if let showTimeMark { updated.showTimeMark = min(max(showTimeMark, 0), 2) }
        if let secondRoundOption { updated.secondRoundOption = min(max(secondRoundOption, 0), 1) }
        if let showStationLevel { updated.showStationLevel = min(max(showStationLevel, 1), 9) }
if let boldLineLevel { updated.boldLineLevel = min(max(boldLineLevel, 1), 9) }
guard updated.name != old.name || updated.note != old.note || updated.startHour != old.startHour || updated.endHour != old.endHour || updated.secondsPerPixel != old.secondsPerPixel || updated.pixelsPerKilometer != old.pixelsPerKilometer || updated.secondsPerPixelY != old.secondsPerPixelY || updated.minuteMarkGapPixels != old.minuteMarkGapPixels || updated.minutesPerVerticalLine != old.minutesPerVerticalLine || updated.minutesPerVerticalSecond != old.minutesPerVerticalSecond || updated.minutesPerVerticalBold != old.minutesPerVerticalBold || updated.dashSecondLevelVerticalLines != old.dashSecondLevelVerticalLines || updated.defaultGridWidth != old.defaultGridWidth || updated.boldGridWidth != old.boldGridWidth || updated.validWidth != old.validWidth || updated.gridColorHex != old.gridColorHex || updated.textColorHex != old.textColorHex || updated.backgroundColorHex != old.backgroundColorHex || updated.inverseColors != old.inverseColors || updated.hiddenCategories != old.hiddenCategories || updated.showLinkLines != old.showLinkLines || updated.showNonLocalLinkLines != old.showNonLocalLinkLines || updated.maxLinkLineDuration != old.maxLinkLineDuration || updated.linkLineLabelType != old.linkLineLabelType || updated.linkLineColor != old.linkLineColor || updated.floatingLinkLine != old.floatingLinkLine || updated.baseLinkHeight != old.baseLinkHeight || updated.stepLinkHeight != old.stepLinkHeight || updated.showRulerBar != old.showRulerBar || updated.showMileBar != old.showMileBar || updated.showCountBar != old.showCountBar || updated.avoidLabelOverlap != old.avoidLabelOverlap || updated.startLabelHeight != old.startLabelHeight || updated.endLabelHeight != old.endLabelHeight || updated.baseLabelHeight != old.baseLabelHeight || updated.stepLabelHeight != old.stepLabelHeight || updated.trainLabelColor != old.trainLabelColor || updated.trainNameMarkStyle != old.trainNameMarkStyle || updated.showEndTrainName != old.showEndTrainName || updated.hideStartLabelStarting != old.hideStartLabelStarting || updated.hideStartLabelNonStarting != old.hideStartLabelNonStarting || updated.hideEndLabelTerminal != old.hideEndLabelTerminal || updated.hideEndLabelNonTerminal != old.hideEndLabelNonTerminal || updated.hideEndLabelLink != old.hideEndLabelLink || updated.showLineInStation != old.showLineInStation || updated.showFullTrainName != old.showFullTrainName || updated.showTimeMark != old.showTimeMark || updated.showStationLevel != old.showStationLevel || updated.boldLineLevel != old.boldLineLevel else { return }
        captureUndo()
        document.pages[activePageIndex] = updated
        isDirty = true
        status = "已更新页面 \(updated.name)"
    }

    func updateActivePageMargins(_ margins: DiagramMargins) {
        guard document.pages.indices.contains(activePageIndex),
              document.pages[activePageIndex].margins != margins else { return }
        captureUndo()
        document.pages[activePageIndex].margins = margins
        isDirty = true
        status = "已更新页面边距"
    }

    func updateOptions(maxPassedStations: Int? = nil, periodHours: Int? = nil) {
        let old = document.options
        var updated = old
        // qETRC uses -1 as the meaningful "disable automatic binding" value.
        if let maxPassedStations { updated.maxPassedStations = max(-1, maxPassedStations) }
        if let periodHours {
            guard TrainTimeCalculations.periodSeconds(periodHours) != nil else { status = "周期必须是可计算的正整数，未修改配置"; return }
            updated.periodHours = periodHours; updated.preservesMalformedPeriod = false
        }
        guard updated.maxPassedStations != old.maxPassedStations || updated.periodHours != old.periodHours else { return }
        captureUndo()
        document.options = updated
        isDirty = true
        status = "已更新运行图选项"
    }

    /// A deliberate type-visibility command updates actual line visibility.
    /// Merely reopening persisted not_show_types is not such a command (Qt
    /// ViewCategory::actTypeShowChanged versus DiagramWidget::paintTrain).
    func setCategory(_ category: String, hiddenOnActivePage hidden: Bool) {
        guard let pageIndex=document.pages.firstIndex(where:{ $0.id == selectedPageID }) else { return }
        guard document.pages[pageIndex].hiddenCategories.contains(category) != hidden ||
              document.trains.contains(where: { $0.category == category && $0.visible == hidden }) else { return }
        session.performTransaction(.init("修改类型显隐")) { candidate in
            if hidden { candidate.pages[pageIndex].hiddenCategories.insert(category) }
            else { candidate.pages[pageIndex].hiddenCategories.remove(category) }
            for index in candidate.trains.indices where candidate.trains[index].category == category {
                candidate.trains[index].visible = !hidden
            }
            return .changed
        }
    }

    func duplicateActivePage() {
        guard document.pages.indices.contains(activePageIndex) else { return }
        captureUndo()
        let source = document.pages[activePageIndex]
        let names = Set(document.pages.map(\.name))
        var suffix = 1
        var name = "\(source.name) 副本"
        while names.contains(name) { suffix += 1; name = "\(source.name) 副本 \(suffix)" }
let copy = DiagramPage(name: name, railwayNames: source.railwayNames, note: source.note, startHour: source.startHour, endHour: source.endHour, secondsPerPixel: source.secondsPerPixel, pixelsPerKilometer: source.pixelsPerKilometer, secondsPerPixelY: source.secondsPerPixelY, minutesPerVerticalLine: source.minutesPerVerticalLine, minutesPerVerticalSecond: source.minutesPerVerticalSecond, minutesPerVerticalBold: source.minutesPerVerticalBold, dashSecondLevelVerticalLines: source.dashSecondLevelVerticalLines, defaultGridWidth: source.defaultGridWidth, boldGridWidth: source.boldGridWidth, validWidth: source.validWidth, gridColorHex: source.gridColorHex, textColorHex: source.textColorHex, backgroundColorHex: source.backgroundColorHex, inverseColors: source.inverseColors, hiddenCategories: source.hiddenCategories, showLinkLines: source.showLinkLines, showNonLocalLinkLines: source.showNonLocalLinkLines, maxLinkLineDuration: source.maxLinkLineDuration, linkLineLabelType: source.linkLineLabelType, linkLineColor: source.linkLineColor, floatingLinkLine: source.floatingLinkLine, baseLinkHeight: source.baseLinkHeight, stepLinkHeight: source.stepLinkHeight, showRulerBar: source.showRulerBar, showMileBar: source.showMileBar, showCountBar: source.showCountBar, avoidLabelOverlap: source.avoidLabelOverlap, startLabelHeight: source.startLabelHeight, endLabelHeight: source.endLabelHeight, baseLabelHeight: source.baseLabelHeight, stepLabelHeight: source.stepLabelHeight, trainLabelColor: source.trainLabelColor, trainNameMarkStyle: source.trainNameMarkStyle, showEndTrainName: source.showEndTrainName, hideStartLabelStarting: source.hideStartLabelStarting, hideStartLabelNonStarting: source.hideStartLabelNonStarting, hideEndLabelTerminal: source.hideEndLabelTerminal, hideEndLabelNonTerminal: source.hideEndLabelNonTerminal, hideEndLabelLink: source.hideEndLabelLink, showLineInStation: source.showLineInStation, showFullTrainName: source.showFullTrainName, showTimeMark: source.showTimeMark, secondRoundOption: source.secondRoundOption, showStationLevel: source.showStationLevel, boldLineLevel: source.boldLineLevel, preservedPayload: source.preservedPayload)
        var copiedPage = copy
        copiedPage.margins = source.margins
        copiedPage.minuteMarkGapPixels = source.minuteMarkGapPixels
        document.pages.insert(copiedPage, at: activePageIndex + 1)
        selectedPageID = copiedPage.id
        isDirty = true; status = "已创建页面副本 \(name)"
    }

    /// Mirrors qETRC's page-context action "apply display settings to all
    /// diagram pages". Page identity, rails, range and annotation are not
    /// presentation settings and intentionally remain untouched.
    @discardableResult
    func applyActivePageDisplaySettingsToAllPages() -> Int {
        guard document.pages.indices.contains(activePageIndex) else { return 0 }
        let source = document.pages[activePageIndex]
        var changed = 0
        var pages = document.pages
        for index in pages.indices where index != activePageIndex {
            let old = pages[index]
            pages[index].secondsPerPixel = source.secondsPerPixel
            pages[index].pixelsPerKilometer = source.pixelsPerKilometer
            pages[index].secondsPerPixelY = source.secondsPerPixelY
            pages[index].minuteMarkGapPixels = source.minuteMarkGapPixels
            pages[index].margins = source.margins
            pages[index].minutesPerVerticalLine = source.minutesPerVerticalLine
            pages[index].minutesPerVerticalSecond = source.minutesPerVerticalSecond
            pages[index].minutesPerVerticalBold = source.minutesPerVerticalBold
            pages[index].dashSecondLevelVerticalLines = source.dashSecondLevelVerticalLines
            pages[index].defaultGridWidth = source.defaultGridWidth
            pages[index].boldGridWidth = source.boldGridWidth
            pages[index].validWidth = source.validWidth
            pages[index].gridColorHex = source.gridColorHex
            pages[index].textColorHex = source.textColorHex
            pages[index].backgroundColorHex = source.backgroundColorHex
            pages[index].inverseColors = source.inverseColors
            pages[index].hiddenCategories = source.hiddenCategories
            pages[index].showLinkLines = source.showLinkLines
            pages[index].showNonLocalLinkLines = source.showNonLocalLinkLines
            pages[index].maxLinkLineDuration = source.maxLinkLineDuration
            pages[index].linkLineLabelType = source.linkLineLabelType
            pages[index].linkLineColor = source.linkLineColor
            pages[index].floatingLinkLine = source.floatingLinkLine
            pages[index].baseLinkHeight = source.baseLinkHeight
            pages[index].stepLinkHeight = source.stepLinkHeight
            pages[index].showRulerBar = source.showRulerBar
            pages[index].showMileBar = source.showMileBar
            pages[index].showCountBar = source.showCountBar
            pages[index].avoidLabelOverlap = source.avoidLabelOverlap
            pages[index].startLabelHeight = source.startLabelHeight
            pages[index].endLabelHeight = source.endLabelHeight
            pages[index].baseLabelHeight = source.baseLabelHeight
            pages[index].stepLabelHeight = source.stepLabelHeight
            pages[index].trainLabelColor = source.trainLabelColor
            pages[index].trainNameMarkStyle = source.trainNameMarkStyle
            pages[index].showEndTrainName = source.showEndTrainName
            pages[index].hideStartLabelStarting = source.hideStartLabelStarting
            pages[index].hideStartLabelNonStarting = source.hideStartLabelNonStarting
            pages[index].hideEndLabelTerminal = source.hideEndLabelTerminal
            pages[index].hideEndLabelNonTerminal = source.hideEndLabelNonTerminal
            pages[index].hideEndLabelLink = source.hideEndLabelLink
            pages[index].showLineInStation = source.showLineInStation
            pages[index].showFullTrainName = source.showFullTrainName
            pages[index].showTimeMark = source.showTimeMark
            pages[index].secondRoundOption = source.secondRoundOption
            pages[index].showStationLevel = source.showStationLevel
            pages[index].boldLineLevel = source.boldLineLevel
            if pages[index].margins != old.margins ||
                pages[index].secondsPerPixel != old.secondsPerPixel ||
                pages[index].minutesPerVerticalLine != old.minutesPerVerticalLine ||
                pages[index].minutesPerVerticalSecond != old.minutesPerVerticalSecond ||
                pages[index].minutesPerVerticalBold != old.minutesPerVerticalBold ||
                pages[index].dashSecondLevelVerticalLines != old.dashSecondLevelVerticalLines ||
                pages[index].defaultGridWidth != old.defaultGridWidth ||
                pages[index].boldGridWidth != old.boldGridWidth ||
                pages[index].validWidth != old.validWidth ||
                pages[index].gridColorHex != old.gridColorHex ||
                pages[index].textColorHex != old.textColorHex ||
                pages[index].backgroundColorHex != old.backgroundColorHex ||
                pages[index].inverseColors != old.inverseColors ||
                pages[index].hiddenCategories != old.hiddenCategories ||
                pages[index].showLinkLines != old.showLinkLines ||
                pages[index].showNonLocalLinkLines != old.showNonLocalLinkLines ||
                pages[index].maxLinkLineDuration != old.maxLinkLineDuration ||
                pages[index].linkLineLabelType != old.linkLineLabelType ||
                pages[index].linkLineColor != old.linkLineColor ||
                pages[index].floatingLinkLine != old.floatingLinkLine ||
                pages[index].baseLinkHeight != old.baseLinkHeight ||
                pages[index].stepLinkHeight != old.stepLinkHeight ||
                pages[index].showRulerBar != old.showRulerBar ||
                pages[index].showMileBar != old.showMileBar ||
                pages[index].showCountBar != old.showCountBar ||
                pages[index].avoidLabelOverlap != old.avoidLabelOverlap ||
                pages[index].startLabelHeight != old.startLabelHeight ||
                pages[index].endLabelHeight != old.endLabelHeight ||
                pages[index].baseLabelHeight != old.baseLabelHeight ||
                pages[index].stepLabelHeight != old.stepLabelHeight ||
                pages[index].trainLabelColor != old.trainLabelColor ||
                pages[index].trainNameMarkStyle != old.trainNameMarkStyle ||
                pages[index].showEndTrainName != old.showEndTrainName ||
                pages[index].hideStartLabelStarting != old.hideStartLabelStarting ||
                pages[index].hideStartLabelNonStarting != old.hideStartLabelNonStarting ||
                pages[index].hideEndLabelTerminal != old.hideEndLabelTerminal ||
                pages[index].hideEndLabelNonTerminal != old.hideEndLabelNonTerminal ||
                pages[index].hideEndLabelLink != old.hideEndLabelLink ||
                pages[index].showLineInStation != old.showLineInStation ||
                pages[index].showFullTrainName != old.showFullTrainName ||
                pages[index].showTimeMark != old.showTimeMark ||
                pages[index].secondRoundOption != old.secondRoundOption ||
                pages[index].showStationLevel != old.showStationLevel ||
                pages[index].boldLineLevel != old.boldLineLevel {
                changed += 1
            }
        }
        guard changed > 0 else { status = "所有页面已使用当前显示设置"; return 0 }
        captureUndo()
        document.pages = pages
        isDirty = true
        status = "已将显示设置应用到 \(changed) 个运行图页面"
        return changed
    }

    func removeActivePage() {
        guard document.pages.count > 1, document.pages.indices.contains(activePageIndex) else { status = "至少保留一个运行图页面"; return }
        captureUndo(); let name = document.pages.remove(at: activePageIndex).name
        selectedPageID = document.pages.first?.id
        windowState.reconcileSelections(in: document)
        isDirty = true; status = "已删除 \(name)"
    }

    func setRailway(_ railwayName: String, includedInActivePage included: Bool) {
        guard document.railways.contains(where: { $0.name == railwayName }),
              document.pages.indices.contains(activePageIndex) else { return }
        let current = document.pages[activePageIndex].railwayNames
        let alreadyIncluded = current.contains(railwayName)
        guard alreadyIncluded != included else { return }
        if !included && current.count <= 1 {
            status = "运行图页面至少需要显示一条线路"
            return
        }
        captureUndo()
        if included {
            document.pages[activePageIndex].railwayNames.append(railwayName)
            selectedRailwayName = railwayName
        } else {
            document.pages[activePageIndex].railwayNames.removeAll { $0 == railwayName }
            if selectedRailwayName == railwayName { selectedRailwayName = nil }
        }
        windowState.reconcileSelections(in: document)
        isDirty = true
        status = included ? "已将 \(railwayName) 加入当前页面" : "已从当前页面移除 \(railwayName)"
    }

    func removeSelectedTrain() {
        guard let selectedTrainID, let index = document.trains.firstIndex(where: { $0.id == selectedTrainID }) else { return }
        let name = document.trains[index].number
        session.performTransaction(.init("删除列车")) { candidate in
            candidate.removePathAssignments(for: [selectedTrainID])
            candidate.trains.remove(at: index)
            // Preserve routing declarations as virtual entries, as Qt deletion does.
            if !candidate.trains.contains(where: { $0.number == name }) {
                for index in candidate.routings.indices {
                    for entry in candidate.routings[index].entries.indices where candidate.routings[index].entries[entry].trainNumber == name {
                        candidate.routings[index].entries[entry].virtual = true
                    }
                }
            }
            return .changed
        }
        self.selectedTrainID = document.trains.first?.id
        windowState.reconcileSelections(in: document)
        isDirty = true
        status = "已删除 \(name)"
    }

    func addStop(to trainID: Train.ID, station selectedStation:String? = nil) {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }) else { return }
        // Explicit UI station selection is always from existing document stations.
        // Preserve the legacy internal no-argument append for incomplete imports.
        let station = selectedStation ?? activeRailway.stations.last?.name ?? "新车站"
        guard selectedStation == nil || existingStationNames.contains(station) else { status="请选择既有车站";return }
        let source = document.trains[index].stops.last?.departureTime.clock ?? (document.trains[index].stops.isEmpty ? TrainTimeValue(hours: 10, minutes: 0) : nil)
        guard let source, source.isValid(periodHours: document.options.periodHours),
              let time = source.shifted(bySeconds: 600, periodHours: document.options.periodHours) else { status = "末站时刻或周期无效，未添加经停站"; return }
        session.performTransaction(.init("添加经停站")) { document in
            document.trains[index].stops.append(.init(station: station, arrivalTime: .init(time), departureTime: .init(time)))
            document.trains[index].destination = station
            return .changed
        }
    }

    /// Commits one complete timetable row from the inspector.  Keeping the
    /// row value-semantic prevents child controls from bypassing document
    /// history. Renaming a declared boundary updates that endpoint; an unrelated
    /// row edit must not declare unknown terminals or replace nonlocal endpoints.
    func updateStop(in trainID: Train.ID, at stopIndex: Int, to updatedStop: TimetableStop, expected: TimetableStop? = nil) {
        guard let trainIndex = document.trains.firstIndex(where: { $0.id == trainID }),
              document.trains[trainIndex].stops.indices.contains(stopIndex),
              document.trains[trainIndex].stops[stopIndex] != updatedStop else { return }
        if let expected, document.trains[trainIndex].stops[stopIndex] != expected { status = "经停站已变化，旧草稿未提交"; return }
        let previousStation = document.trains[trainIndex].stops[stopIndex].station
        let old = document.trains[trainIndex].stops[stopIndex]
        for (before, after) in [(old.arrivalTime, updatedStop.arrivalTime), (old.departureTime, updatedStop.departureTime)] where before != after {
            guard let clock = after.clock, clock.isValid(periodHours: document.options.periodHours) else {
                status = "时刻无效或超出运行图周期，未提交修改"; return
            }
        }
        let committed = session.performTransaction(.init("编辑经停站")) { candidate in
            candidate.trains[trainIndex].stops[stopIndex] = updatedStop
            if stopIndex == 0, !candidate.trains[trainIndex].origin.isEmpty,
               candidate.trains[trainIndex].origin == previousStation {
                candidate.trains[trainIndex].origin = updatedStop.station
            }
            if stopIndex == candidate.trains[trainIndex].stops.count - 1,
               !candidate.trains[trainIndex].destination.isEmpty,
               candidate.trains[trainIndex].destination == previousStation {
                candidate.trains[trainIndex].destination = updatedStop.station
            }
            return .changed
        }
        guard committed else { return }
        status = "已更新 \(document.trains[trainIndex].number) 的经停站"
    }

    func removeStop(from trainID: Train.ID, at stopIndex: Int) {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }), document.trains[index].stops.indices.contains(stopIndex) else { return }
        captureUndo(); document.trains[index].stops.remove(at: stopIndex)
        TrainOperations.resetTerminals(trains: &document.trains, identifiers: [trainID])
        isDirty = true; status = "已删除经停站"
    }

    func moveStop(in trainID: Train.ID, from stopIndex: Int, by offset: Int) {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }) else { return }
        let (destination, overflow) = stopIndex.addingReportingOverflow(offset)
        let stops = document.trains[index].stops
        guard !overflow, stops.indices.contains(stopIndex), stops.indices.contains(destination),
              stopIndex != destination else { return }
        let committed = session.performTransaction(.init("调整经停站顺序")) { candidate in
            var train = candidate.trains[index]
            let moved = train.stops.remove(at: stopIndex)
            train.stops.insert(moved, at: destination)
            if train.origin == stops.first?.station { train.origin = train.stops[0].station }
            if train.destination == stops.last?.station { train.destination = train.stops[train.stops.count - 1].station }
            guard train.stops != stops else { return .unchanged }
            candidate.trains[index] = train
            return .changed
        }
        if committed { status = "已调整经停站顺序" }
    }

    func applyRuler(_ ruler: Ruler, to trainID: Train.ID) {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }) else { return }
        let original=document.trains[index]
        guard let candidate=try? RulerDirectScheduler.rebuildExisting(original,railway:activeRailway,ruler:ruler,periodHours:document.options.periodHours),
              canRebuildOnActiveRailway(original) else {status="标尺时刻计算失败：请核实本线路内的起讫站、停站及标尺，未修改文档";return}
        guard candidate.stops != document.trains[index].stops || candidate.origin != document.trains[index].origin || candidate.destination != document.trains[index].destination else { return }
        session.performTransaction(.init("按标尺生成时刻表")) { document in document.trains[index] = candidate; return .changed }
        status = "已按标尺 \(ruler.name) 生成时刻表"
    }

    func interpolateSelectedTrain() {
        guard let selectedTrainID, let index = document.trains.firstIndex(where: { $0.id == selectedTrainID }) else { return }
        var candidate = document.trains[index]
        let runs = bindingResult.trains[candidate.id]?.runs.filter { $0.railwayID == activeRailway.id } ?? []
        let count = TimetableInterpolation.interpolate(train: &candidate, on: activeRailway, periodHours: document.options.periodHours, boundRuns: runs)
        guard count > 0 else { status = "没有可插值的中间车站"; return }
        guard TrainTimeCalculations.expand(candidate.stops, periodHours: document.options.periodHours) != nil else {
            status = "插值结果包含不可计算时刻，未修改文档"; return
        }
        session.performTransaction(.init("推定通过站时刻")) { document in document.trains[index] = candidate; return .changed }
        status = "已补齐 \(count) 个通过站时刻"
    }

    /// Qt's global simple interpolation walks every adapter (or every path
    /// adapter for a path-bound train).  The Swift model reconstructs that
    /// scope from valid paths; without one it only considers railways with at
    /// least two timetable stations, preventing unrelated baselines from
    /// contributing fabricated pass records.
    func interpolateSelectedTrainGlobally() {
        guard let selectedTrainID, let index = document.trains.firstIndex(where: { $0.id == selectedTrainID }) else { return }
        var candidate = document.trains[index]
        guard let binding = bindingResult.trains[candidate.id] else { status = "当前列车没有可推定的绑定区段"; return }
        let railwayCount = Set(binding.runs.map(\.railwayID)).count
        let count = TimetableInterpolation.interpolateGlobally(train: &candidate, document: document, binding: binding)
        guard count > 0 else { status = "当前列车没有需要推定的通过站时刻"; return }
        guard TrainTimeCalculations.expand(candidate.stops, periodHours: document.options.periodHours) != nil else {
            status = "插值结果包含不可计算时刻，未修改文档"; return
        }
        session.performTransaction(.init("全局推定通过站时刻")) { document in document.trains[index] = candidate; return .changed }
        status = "已在 \(railwayCount) 条线路上补齐 \(count) 个通过站时刻"
    }

    func shiftSelectedTrain(by minutes: Int) {
        guard let selectedTrainID else { return }
        shiftTrain(selectedTrainID, by: minutes)
    }

    func shiftTrain(_ trainID: Train.ID, by minutes: Int) {
        guard document.trains.contains(where: { $0.id == trainID }), minutes != 0 else { return }
        let committed = session.performTransaction(.init("平移列车时刻")) { document in
            let before = document.trains.map(\.stops)
            TrainOperations.shift(trains: &document.trains, identifiers: [trainID], by: minutes,
                                  periodHours: document.options.periodHours)
            return before == document.trains.map(\.stops) ? .unchanged : .changed
        }
        guard committed else { status = "时刻未改变；请检查时刻及周期有效性"; return }
        selectedTrainID = trainID
        status = "已平移时刻 \(minutes >= 0 ? "+" : "")\(minutes) 分钟"
    }

    func shiftStop(_ trainID: Train.ID, _ stopIndex: Int, by minutes: Int) {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }), document.trains[index].stops.indices.contains(stopIndex), minutes != 0 else { return }
        var stop = document.trains[index].stops[stopIndex]
        guard let arrival = TrainOperations.shifted(stop.arrivalTime, by: minutes, periodHours: document.options.periodHours),
              let departure = TrainOperations.shifted(stop.departureTime, by: minutes, periodHours: document.options.periodHours) else { status = "无法平移未知、非法或周期外时刻"; return }
        stop.arrivalTime = arrival; stop.departureTime = departure
        guard stop != document.trains[index].stops[stopIndex] else { return }
        updateStop(in: trainID, at: stopIndex, to: stop)
        selectedTrainID = trainID; status = "已调整经停站时刻 \(minutes >= 0 ? "+" : "")\(minutes) 分钟"
    }

    @discardableResult
    func adjustSelectedTrainTimetable(range: ClosedRange<Int>, by minutes: Int, includeStartArrival: Bool = true, includeEndDeparture: Bool = true) -> Bool {
        guard let selectedTrainID, let index = document.trains.firstIndex(where: { $0.id == selectedTrainID }) else { return false }
        var candidate = document.trains[index]
        guard TrainOperations.adjustTimetable(&candidate, range: range, by: minutes,
                                              includeStartArrival: includeStartArrival,
                                              includeEndDeparture: includeEndDeparture,
                                              periodHours: document.options.periodHours) else {
            status = "请选择有效区间和非零调整量"
            return false
        }
        captureUndo()
        document.trains[index] = candidate
        isDirty = true
        status = "已调整 \(candidate.number) 的选定区间时刻"
        return true
    }

    /// Store boundary for qETRC's interval-exchange tool. Both tables change
    /// within one undo step, so an interrupted edit cannot leave only one
    /// train modified.
    @discardableResult
    func exchangeTrainInterval(firstID: Train.ID, firstRange: ClosedRange<Int>, secondID: Train.ID, secondRange: ClosedRange<Int>, includeStart: Bool = true, includeEnd: Bool = true) -> Bool {
        guard firstID != secondID,
              let firstIndex = document.trains.firstIndex(where: { $0.id == firstID }),
              let secondIndex = document.trains.firstIndex(where: { $0.id == secondID }) else {
            status = "请选择两列不同的列车进行区间换线"
            return false
        }
        var first = document.trains[firstIndex]
        var second = document.trains[secondIndex]
        guard TrainOperations.exchangeInterval(&first, range: firstRange, with: &second, range: secondRange, includeStart: includeStart, includeEnd: includeEnd) else {
            status = "所选区间无效"
            return false
        }
        let oldFirst = document.trains[firstIndex], oldSecond = document.trains[secondIndex]
        guard first.stops != oldFirst.stops || second.stops != oldSecond.stops || first.origin != oldFirst.origin || first.destination != oldFirst.destination || second.origin != oldSecond.origin || second.destination != oldSecond.destination else { return false }
        captureUndo()
        document.trains[firstIndex] = first
        document.trains[secondIndex] = second
        selectedTrainID = firstID
        isDirty = true
        status = "已交换 \(first.number) 与 \(second.number) 的区间运行线"
        return true
    }

    func removeDuplicateStopsFromSelectedTrain() {
        guard let selectedTrainID, let index = document.trains.firstIndex(where: { $0.id == selectedTrainID }) else { return }
        let before = document.trains[index].stops.count
        var candidate = document.trains[index]
        TrainOperations.removeConsecutiveDuplicateStops(from: &candidate)
        guard candidate.stops.count < before else { status = "没有连续重复的车站"; return }
        captureUndo(); document.trains[index] = candidate; isDirty = true; status = "已删除 \(before - candidate.stops.count) 个连续重复车站"
    }

    func inferAllTrainTypes() { applyAutomaticTrainEdit(.inferTypes, targets: Set(document.trains.map(\.id))) }
    func addTypeRule() {
        let committed = session.performTransaction(.init("添加类型规则")) { candidate in
            candidate.typeRules.append(TrainTypeRule(category: "新类型", pattern: "^$", passenger: true))
            return .changed
        }
        guard committed else { return }
        status = "已添加类型规则"
    }
    func updateTypeRule(at index: Int, category: String? = nil, pattern: String? = nil, passenger: Bool? = nil) {
        guard document.typeRules.indices.contains(index) else { return }
        var rule = document.typeRules[index]
        if let category { rule.category = category }
        if let pattern { rule.pattern = pattern }
        if let passenger { rule.passenger = passenger }
        guard rule != document.typeRules[index] else { return }
        let committed = session.performTransaction(.init("更新类型规则")) { candidate in
            candidate.typeRules[index] = rule
            return .changed
        }
        guard committed else { return }
        status = "已更新类型规则"
    }
    func removeTypeRule(at index: Int) {
        guard document.typeRules.indices.contains(index) else { return }
        let committed = session.performTransaction(.init("删除类型规则")) { candidate in
            candidate.typeRules.remove(at: index)
            return .changed
        }
        guard committed else { return }
        status = "已删除类型规则"
    }
    func moveTypeRule(from source: IndexSet, to destination: Int) {
        guard !source.isEmpty, source.allSatisfy(document.typeRules.indices.contains),
              (0...document.typeRules.count).contains(destination) else { return }
        var moved = document.typeRules
        moved.move(fromOffsets: source, toOffset: destination)
        guard moved != document.typeRules else { return }
        let committed = session.performTransaction(.init("移动类型规则")) { candidate in
            candidate.typeRules = moved
            return .changed
        }
        guard committed else { return }
        status = "已调整类型规则顺序"
    }
    var typeStyleNames: [String] {
        Set(document.typeStyles.keys)
            .union(document.typeRules.map(\.category))
            .union(document.trains.map(\.category))
            .union(["default"])
            .sorted()
    }
    func updateTypeStyle(named name: String, colorHex: String? = nil, lineStyle: Int? = nil, lineWidth: Double? = nil) {
        let old = document.typeStyles[name] ?? document.typeStyles["default"] ?? TrainTypeStyle(colorHex: "#0000FF", lineStyle: 1, lineWidth: 1.5)
        var updated = old
        if let colorHex { updated.colorHex = colorHex }
        if let lineStyle { updated.lineStyle = min(max(lineStyle, 0), 5) }
        if let lineWidth { updated.lineWidth = max(0, lineWidth) }
        guard updated != document.typeStyles[name] else { return }
        let committed = session.performTransaction(.init("更新类型样式")) { candidate in
            candidate.typeStyles[name] = updated
            // Qt's serialized "default" key and named "其他_" share the
            // same TrainType. Keep these aliases equal inside one transaction.
            if name == "default" { candidate.typeStyles["其他_"] = updated }
            if name == "其他_" { candidate.typeStyles["default"] = updated }
            return .changed
        }
        guard committed else { return }
        status = "已更新类型 \(name) 的运行线样式"
    }
    enum AutomaticTrainEdit {
        case inferTypes, penStyles, businessStops, terminals, correctTimetables

        var title: String {
            switch self {
            case .inferTypes: "按车次判断列车类型"
            case .penStyles: "按类型设置运行线样式"
            case .businessStops: "按运营营业站设置停站业务"
            case .terminals: "按时刻表重设始发终到"
            case .correctTimetables: "更正时刻表顺序"
            }
        }
    }

    func autoSetPenStyles() { applyAutomaticTrainEdit(.penStyles, targets: Set(document.trains.map(\.id))) }
    func autoSetBusinessStops() { applyAutomaticTrainEdit(.businessStops, targets: Set(document.trains.map(\.id))) }
    func resetAllTerminals() { applyAutomaticTrainEdit(.terminals, targets: Set(document.trains.map(\.id))) }
    func correctAllTimetables() { applyAutomaticTrainEdit(.correctTimetables, targets: Set(document.trains.map(\.id))) }

    func applyAutomaticTrainEdit(_ edit: AutomaticTrainEdit, targets: Set<Train.ID>) {
        guard !targets.isEmpty else { return }
        let railway = activeRailway
        var failure: String?
        let committed = session.performTransaction(.init(edit.title)) { candidate in
            let indices = candidate.trains.indices.filter { targets.contains(candidate.trains[$0].id) }
            guard indices.count == targets.count else { return .unchanged }
            let original = indices.map { candidate.trains[$0] }
            var trains = original
            let period = candidate.options.periodHours
            switch edit {
            case .inferTypes:
                TrainOperations.inferCategories(trains: &trains, rules: candidate.typeRules)
            case .penStyles:
                TrainOperations.autoPenStyles(trains: &trains, typeStyles: candidate.typeStyles)
            case .businessStops:
                guard Set(railway.stations.map(\.name)).count == railway.stations.count else {
                    failure = "当前线路存在重名车站，无法唯一判断营业站"
                    return .unchanged
                }
                do { try TimeExchangeValidation.requireCalculable(trains.flatMap(\.stops), periodHours: period) }
                catch { failure = "无法设置营业站：\(error.localizedDescription)"; return .unchanged }
                _ = TrainOperations.autoBusiness(trains: &trains, on: railway, periodHours: period)
            case .terminals:
                TrainOperations.resetTerminals(trains: &trains)
            case .correctTimetables:
                let count = TrainOperations.correctTimetables(trains: &trains, periodHours: period)
                guard count > 0 else { return .unchanged }
                guard trains.allSatisfy({ TrainTimeCalculations.expand($0.stops, periodHours: period) != nil }) else {
                    failure = "存在不可计算的时刻，未更正"
                    return .unchanged
                }
            }
            var changed = false
            for ((index, old), updated) in zip(zip(indices, original), trains) {
                if old.category != updated.category || old.passenger != updated.passenger
                    || old.color != updated.color || old.colorHex != updated.colorHex
                    || old.lineStyle != updated.lineStyle || old.lineWidth != updated.lineWidth
                    || old.origin != updated.origin || old.destination != updated.destination
                    || old.stops != updated.stops {
                    candidate.trains[index] = updated
                    changed = true
                }
            }
            return changed ? .changed : .unchanged
        }
        status = failure ?? (committed ? "已处理目标列车：\(edit.title)" : "无需修改")
    }

    private func batchTrainTargets(_ targets: Set<Train.ID>?) -> Set<Train.ID> {
        guard let targets else { return Set(filteredTrains.map(\.id)) }
        return targets.intersection(document.trains.map(\.id))
    }

    func shiftFilteredTrains(by minutes: Int, targets: Set<Train.ID>? = nil) {
        let (offset, overflow) = Int64(minutes).multipliedReportingOverflow(by: 60)
        guard !overflow else { return }
        shiftFilteredTrains(bySeconds: offset, targets: targets)
    }

    func shiftFilteredTrains(bySeconds offset: Int64, targets: Set<Train.ID>? = nil) {
        let identifiers = batchTrainTargets(targets)
        guard !identifiers.isEmpty, offset != 0 else { return }
        let committed = session.performTransaction(.init("批量平移时刻")) { document in
            let before = document.trains.map(\.stops)
            TrainOperations.shift(trains: &document.trains, identifiers: identifiers, bySeconds: offset,
                                  periodHours: document.options.periodHours)
            return before == document.trains.map(\.stops) ? .unchanged : .changed
        }
        guard committed else { status = "时刻未改变；请检查时刻及周期有效性"; return }
        status = "已平移 \(identifiers.count) 列车时刻 \(TrainTimeCalculations.displayOffset(offset))"
    }

    private func editBatchTrains(_ title: String, targets: Set<Train.ID>?,
                                 edit: (inout Train) -> Bool, tag: String? = nil) {
        let identifiers = batchTrainTargets(targets)
        guard !identifiers.isEmpty else { return }
        var count = 0
        let committed = session.performTransaction(.init(title)) { candidate in
            for index in candidate.trains.indices where identifiers.contains(candidate.trains[index].id) {
                if edit(&candidate.trains[index]) { count += 1 }
            }
            guard count > 0 else { return .unchanged }
            if let tag, !candidate.tagDefinitions.contains(where: { $0.name == tag }) {
                candidate.tagDefinitions.append(TrainTagDefinition(name: tag))
            }
            return .changed
        }
        status = committed ? "\(title)：\(count) 趟" : "无需修改"
    }

    func setCategoryForFilteredTrains(_ category: String, targets: Set<Train.ID>? = nil) {
        let value = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        editBatchTrains("设置列车类型", targets: targets) { train in
            let previous = (train.category, train.passenger)
            train.applyCategory(value)
            return previous != (train.category, train.passenger)
        }
    }

    func setVisibilityForFilteredTrains(_ visible: Bool, targets: Set<Train.ID>? = nil) {
        editBatchTrains(visible ? "显示运行线" : "隐藏运行线", targets: targets) { train in
            guard train.visible != visible else { return false }
            train.visible = visible
            return true
        }
    }

    func setPenForFilteredTrains(width: Double, style: Int, color: Color? = nil, targets: Set<Train.ID>? = nil) {
        guard width.isFinite, width >= 0, (0...5).contains(style) else { return }
        let hex = color?.hexString
        editBatchTrains("设置运行线样式", targets: targets) { train in
            guard train.lineWidth != width || train.lineStyle != style || (hex != nil && train.colorHex != hex)
            else { return false }
            train.lineWidth = width
            train.lineStyle = style
            if let color { train.color = color; train.colorHex = hex }
            return true
        }
    }

    func resetPenForFilteredTrains(targets: Set<Train.ID>? = nil) {
        setPenForFilteredTrains(width: 0, style: 1, targets: targets)
    }

    func addTagToFilteredTrains(_ tag: String, targets: Set<Train.ID>? = nil) {
        let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        editBatchTrains("添加标签", targets: targets, edit: { train in
            guard !train.tags.contains(value) else { return false }
            train.tags.append(value)
            return true
        }, tag: value)
    }

    func removeTagFromFilteredTrains(_ tag: String, targets: Set<Train.ID>? = nil) {
        let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        editBatchTrains("删除标签", targets: targets) { train in
            guard train.tags.contains(value) else { return false }
            train.tags.removeAll { $0 == value }
            return true
        }
    }

    func greedyPlanSelectedTrain() {
        guard let ruler = paintRulerOptions(on:activeRailway).compactMap({$0.materialize(on:activeRailway)}).first else { status = "当前线路没有可用标尺，拟合附加未知时请在自动排图中输入"; return }
        greedyPlanSelectedTrain(using: ruler)
    }

    private func canRebuildOnActiveRailway(_ train:Train)->Bool {
        if let binding=bindingResult.trains[train.id] {
            if binding.mode == .ambiguous {return false}
            if binding.mode == .explicit {
                guard binding.runs.count==1,binding.runs.first?.railwayID==activeRailway.id else{return false}
            }
        }
        return true
    }

    func greedyPlanSelectedTrain(using ruler: Ruler) {
        guard let selectedTrainID,let index=document.trains.firstIndex(where:{$0.id==selectedTrainID}) else{return}
        let original=document.trains[index],rail=activeRailway,hours=document.options.periodHours
        guard canRebuildOnActiveRailway(original),
              var proposed=try? RulerDirectScheduler.rebuildExisting(original,railway:rail,ruler:ruler,periodHours:hours) else {
            status="贪心排图需要完整本线标尺及明确起讫站；原时刻表未改变。";return
        }
        var base=document;base.trains.remove(at:index)
        let rule=rail.headwayRules ?? .legacyDiagnostic
        guard let options=RulerDepartureAdvice.verifiedSuggestion(document:base,railway:rail,proposed:proposed,rule:rule,windowSeconds:0) else {
            status="线路数据不足，无法核验完整运行线；原时刻表未改变。";return
        }
        let offset:Int64
        if options.originalFeasible {offset=0}
        else if let nearest=[options.after,options.before].compactMap({$0}).min(by:{abs($0)<abs($1)}) {offset=nearest}
        else {
            if let advice=ExistingTrainAdjustmentAdvice.suggest(document:base,railway:rail,proposed:proposed) {
                status="指定发车时刻存在冲突；建议 \(advice.train)：\(advice.summary)。原车未修改。"
            } else {status="指定发车时刻存在冲突，原时刻表未改变。可在自动排图窗口指定发车范围。"}
            return
        }
        guard let shifted=RulerDepartureAdvice.shift(table:proposed.stops,by:offset,periodHours:hours) else{return}
        proposed.stops=shifted
        let changed=session.performTransaction(.init("贪心排图（锁定停站）")) { doc in
            guard doc.trains[index].stops != proposed.stops || doc.trains[index].origin != proposed.origin || doc.trains[index].destination != proposed.destination else{return .unchanged}
            doc.trains[index]=proposed;return .changed
        }
        let description=offset==0 ? "原发车时刻" : (offset<0 ? "提前 \(-offset) 秒" : "延后 \(offset) 秒")
        status=changed ? "按标尺 \(ruler.name) 贪心排图完成，\(description)，停站方案不变。" : "排图结果与当前时刻表一致"
    }

    func setRailwayHeadwayRules(railwayID:UUID,rules:RailwayHeadwayRules?) {
        guard rules?.valid != false else{return}
        session.performTransaction(.init("线路间隔规则")) { candidate in
            guard let index=candidate.railways.firstIndex(where:{$0.id==railwayID}),
                  candidate.railways[index].headwayRules != rules else{return .unchanged}
            candidate.railways[index].headwayRules=rules
            return .changed
        }
    }

    /// Automatic painting and diagnostics share the persisted railway rule.
    /// Apply a validated pair before computing a preview and capture the new
    /// document revision only after this transaction has completed.
    @discardableResult
    func synchronizePaintHeadwayRules(railwayID:UUID,rules:RailwayHeadwayRules)->Bool {
        guard rules.valid,let rail=document.railways.first(where:{$0.id==railwayID}) else{return false}
        // Only explicit edits in the railway editor may relax an existing rule.
        if let prior=rail.headwayRules,
           rules.trackingSeconds < prior.trackingSeconds || rules.stationClearanceSeconds < prior.stationClearanceSeconds {return false}
        let previous=session.revision
        let docID=session.documentID
        setRailwayHeadwayRules(railwayID:railwayID,rules:rules)
        let applied=document.railways.first(where:{$0.id==railwayID})?.headwayRules==rules
        // Only this known headway-only transaction may preserve a fit. Times,
        // station order and all measured train records are unchanged.
        if applied,session.revision != previous {
            let next=session.revision
            func rebased(_ studies:[UUID:SpeedRulerStudy])->[UUID:SpeedRulerStudy] {
                studies.mapValues { old in
                    guard old.documentID==docID,old.revision==previous else{return old}
                    return SpeedRulerStudy(documentID:docID,revision:next,railwayID:old.railwayID,rulers:old.rulers,paintAllowances:old.paintAllowances,report:old.report)
                }
            }
            windowState.rulerCatalogStudies=rebased(windowState.rulerCatalogStudies)
            windowState.sidebarStudies=rebased(windowState.sidebarStudies)
        }
        return applied
    }

    func setStationOperationPolicy(railwayID:UUID, stationName:String, meeting:Bool?, overtaking:Bool?) {
        setStationOperationPolicies(railwayID:railwayID,stationNames:[stationName],meeting:meeting,overtaking:overtaking)
    }

    /// Both railway editor and station-event panel write this same station
    /// metadata. A whole-line change is one undoable document transaction.
    func setStationOperationPolicies(railwayID:UUID,stationNames:Set<String>?=nil,meeting:Bool?,overtaking:Bool?) {
        session.performTransaction(.init(stationNames == nil ? "全线车站作业限制" : "车站作业限制")) { candidate in
            guard let r=candidate.railways.firstIndex(where:{$0.id==railwayID}) else{return .unchanged}
            var changed=false
            for i in candidate.railways[r].stations.indices {
                var station=candidate.railways[r].stations[i]
                if let stationNames,!stationNames.contains(station.name) {continue}
                guard meeting.map({$0 != station.allowsMeeting}) == true || overtaking.map({$0 != station.allowsOvertaking}) == true else{continue}
                if let meeting {station.allowsMeeting=meeting}
                if let overtaking {station.allowsOvertaking=overtaking}
                candidate.railways[r].stations[i]=station
                changed=true
            }
            return changed ? .changed : .unchanged
        }
    }

    func addStation() {
        captureUndo()
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        let mile = (document.railways[activeRailwayIndex].stations.last?.kilometer ?? 0) + 10
        document.railways[activeRailwayIndex].stations.append(Station(name: "新车站", kilometer: mile))
        isDirty = true; status = "已添加车站"
    }

    /// Store-owned mutation for non-name station metadata. Station names use
    /// renameStation(at:to:) because that operation also rewrites timetable,
    /// ruler and forbid references across the document.
    func updateStation(at stationIndex: Int, kilometer: Double? = nil, tracks: [String]? = nil, passenger: Bool? = nil, freight: Bool? = nil, direction: Int? = nil, level: Int? = nil, counter: Double? = nil, visible: Bool? = nil, prevSingle: Bool? = nil) {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].stations.indices.contains(stationIndex) else { return }
        captureUndo()
        if let kilometer { document.railways[activeRailwayIndex].stations[stationIndex].kilometer = kilometer }
        if let tracks { document.railways[activeRailwayIndex].stations[stationIndex].tracks = tracks }
        if let passenger { document.railways[activeRailwayIndex].stations[stationIndex].passenger = passenger }
        if let freight { document.railways[activeRailwayIndex].stations[stationIndex].freight = freight }
        if let direction { document.railways[activeRailwayIndex].stations[stationIndex].direction = min(max(direction, 0), 3) }
        if let level { document.railways[activeRailwayIndex].stations[stationIndex].level = min(max(level, 1), 9) }
        if let counter { document.railways[activeRailwayIndex].stations[stationIndex].counter = counter }
        if let visible { document.railways[activeRailwayIndex].stations[stationIndex].visible = visible }
        if let prevSingle { document.railways[activeRailwayIndex].stations[stationIndex].previousTrackCount = prevSingle ? 1 : 2 }
        isDirty = true; status = "已更新车站属性"
    }

    func addRailway() {
        captureUndo()
        let used = Set(document.railways.map(\.name)); var ordinal = document.railways.count + 1
        var name = "新线路 \(ordinal)"
        while used.contains(name) { ordinal += 1; name = "新线路 \(ordinal)" }
        document.railways.append(Railway(name: name, stations: []))
        for index in document.pages.indices { document.pages[index].railwayNames.append(name) }
        selectedRailwayName = name
        isDirty = true; status = "已添加线路 \(name)"
    }

    func renameActiveRailway(to proposedName: String) {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldName = document.railways[activeRailwayIndex].name
        guard !name.isEmpty, name != oldName else { return }
        guard document.railways.filter({ $0.name == oldName }).count == 1 else { status = "原线路名称有歧义，不能安全更名引用"; return }
        guard !document.railways.contains(where: { $0.name == name }) else {
            status = "线路名称 \(name) 已存在"
            return
        }
        session.performTransaction(.init("线路更名")) { candidate in
        candidate.resolvePathReferences()
        let railwayID = candidate.railways[activeRailwayIndex].id
        candidate.railways[activeRailwayIndex].name = name
        for pageIndex in candidate.pages.indices {
            candidate.pages[pageIndex].railwayNames = candidate.pages[pageIndex].railwayNames.map { $0 == oldName ? name : $0 }
        }
        for pathIndex in candidate.paths.indices {
            for segmentIndex in candidate.paths[pathIndex].segments.indices where candidate.paths[pathIndex].segments[segmentIndex].railwayReference.resolvedID(in: candidate.railways) == railwayID {
                candidate.paths[pathIndex].segments[segmentIndex].railwayReference = .resolved(railwayID: railwayID, originalName: name)
            }
        }
            return .changed
        }
        selectedRailwayName = name
        status = "已将线路 \(oldName) 重命名为 \(name)"
    }

    func setActiveOrdinateRuler(_ name: String?) {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        let valid = name.flatMap { candidate in
            document.railways[activeRailwayIndex].rulers.contains(where: { $0.name == candidate }) ? candidate : nil
        }
        guard document.railways[activeRailwayIndex].ordinateRulerName != valid else { return }
        captureUndo()
        document.railways[activeRailwayIndex].ordinateRulerName = valid
        isDirty = true
        status = valid.map { "已将 \($0) 设为排图标尺" } ?? "已改用公里纵坐标"
    }

    /// Creates an independent baseline copy of the line currently shown by the
    /// active page.  This mirrors qETRC's common "baseline" workflow: station
    /// data, rulers and maintenance windows start out identical, but all of the
    /// copied reference-type identities are new so each line can be edited on
    /// its own afterwards.
    func duplicateActiveRailway() {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        guard document.railways.filter({ $0.name == activeRailway.name }).count == 1 else { status = "线路名称有歧义，未复制"; return }
        captureUndo()
        let source = document.railways[activeRailwayIndex]
        let names = Set(document.railways.map(\.name))
        var suffix = 1
        var name = "\(source.name) 基线副本"
        while names.contains(name) {
            suffix += 1
            name = "\(source.name) 基线副本 \(suffix)"
        }
        let copiedRulers = source.rulers.map {
            Ruler(name: $0.name, intervals: $0.intervals, different: $0.different,
                  preservedPayload: $0.preservedPayload)
        }
        let copiedForbids = source.forbids.map {
            ForbidWindow(name: $0.name, from: $0.from, to: $0.to, start: $0.start, end: $0.end, fourClock: $0.fourClock, unknownFourClockPayload: $0.unknownFourClockPayload)
        }
        let copy = Railway(
            name: name,
            stations: source.stations,
            rulers: copiedRulers,
            ordinateRulerName: source.ordinateRulerName,
            forbids: copiedForbids,
            forbidSettings: source.forbidSettings,
            preservedPayload: source.preservedPayload
        )
        document.railways.insert(copy, at: activeRailwayIndex + 1)
        for index in document.pages.indices where document.pages[index].railwayNames.contains(source.name) {
            document.pages[index].railwayNames.append(name)
        }
        selectedRailwayName = name
        isDirty = true; status = "已创建线路基线副本 \(name)"
    }

    /// Reverses the active railway using the same data semantics as qETRC's
    /// Railway::reverse(): station order, mileage/counter-mileage, one-way
    /// passing direction and the preceding single-track flag are all inverted.
    /// Ruler and forbid endpoints are reversed as well so their geography keeps
    /// referring to the same physical intervals.
    func reverseActiveRailway() {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        let source = document.railways[activeRailwayIndex]
        guard document.railways.filter({ $0.name == source.name }).count == 1 else { status = "线路名称有歧义，未反排"; return }
        guard !source.forbids.contains(where:{$0.unknownFourClockPayload != nil}) else {status="存在未知格式天窗，未反排";return}
        guard !source.stations.isEmpty else { status = "当前线路没有可反排的车站"; return }
        session.performTransaction(.init("反排线路")) { candidate in
            candidate.resolvePathReferences()
            candidate.railways[activeRailwayIndex] = reversedRailway(source)
            return .changed
        }
        status = "已反排线路 \(source.name)"
    }

    private func reversedRailway(_ source: Railway) -> Railway {
        let railLength = source.stations.last?.kilometer ?? 0
        let counterLength = source.stations.last?.counter ?? railLength
        let transformed = source.stations.enumerated().map { index, station -> Station in
            var station = station
            let originalMile = station.kilometer
            if let originalCounter = station.counter {
                station.kilometer = counterLength - originalCounter
                station.counter = railLength - originalMile
            } else {
                let mirrored = railLength - originalMile
                station.kilometer = mirrored
                station.counter = mirrored
            }
            station.previousTrackCount = index + 1 < source.stations.count ? source.stations[index + 1].previousTrackCount : 2
            if station.direction == 1 { station.direction = 2 }
            else if station.direction == 2 { station.direction = 1 }
            return station
        }.reversed()
        let rulers = source.rulers.map { ruler in
            Ruler(name: ruler.name, intervals: ruler.intervals.reversed().map {
                RulerInterval(from: $0.to, to: $0.from, runtime: $0.runtime, startAllowance: $0.startAllowance, stopAllowance: $0.stopAllowance)
            }, different: ruler.different, preservedPayload: ruler.preservedPayload)
        }
        let forbids = source.forbids.map {
            ForbidWindow(name: $0.name, from: $0.to, to: $0.from, start: $0.start, end: $0.end, fourClock: $0.fourClock?.reversed(), unknownFourClockPayload: $0.unknownFourClockPayload)
        }
        var result = source
        result.stations = Array(transformed); result.rulers = rulers; result.forbids = forbids
        return result
    }

    /// Qt-compatible baseline join.  It replaces the current railway's station
    /// table while keeping the source railway and current ruler/window data;
    /// qETRC deliberately does not merge ruler or forbid datasets here.
    @discardableResult
    func joinActiveRailway(with sourceName: String, placingSourceBefore: Bool, reverseCurrent: Bool) -> Bool {
        guard document.railways.indices.contains(activeRailwayIndex),
              let source = document.railways.first(where: { $0.name == sourceName }),
              source.name != activeRailway.name else { return false }
        var current = document.railways[activeRailwayIndex]
        guard document.railways.filter({ $0.name == sourceName }).count == 1,
              document.railways.filter({ $0.name == current.name }).count == 1 else { status = "拼接线路名称有歧义"; return false }
        guard !current.stations.isEmpty, !source.stations.isEmpty else {
            status = "两条线路都至少需要一个车站才能拼接"
            return false
        }
        if reverseCurrent {
            guard !current.forbids.contains(where:{$0.unknownFourClockPayload != nil}) else{status="存在未知格式天窗，未反排";return false}
            current = reversedRailway(current)
        }
        let sourceLength = source.stations.last?.kilometer ?? 0
        let sourceCounterLength = source.stations.last?.counter ?? sourceLength
        let currentLength = current.stations.last?.kilometer ?? 0
        let currentCounterLength = current.stations.last?.counter ?? currentLength
        let stations: [Station]
        if placingSourceBefore {
            let existing = Set(current.stations.map(\.name))
            let prefix = source.stations.filter { !existing.contains($0.name) }
            let shiftedCurrent = current.stations.map { station -> Station in
                var station = station
                station.kilometer += sourceLength
                if let counter = station.counter { station.counter = counter + sourceCounterLength }
                return station
            }
            stations = prefix + shiftedCurrent
        } else {
            let sourceTail = source.stations.drop(while: { $0.name == current.stations.last?.name })
            let shiftedSource = sourceTail.map { station -> Station in
                var station = station
                station.kilometer += currentLength
                if let counter = station.counter { station.counter = counter + currentCounterLength }
                return station
            }
            stations = current.stations + shiftedSource
        }
        current.stations = stations
        session.performTransaction(.init("拼接线路")) { candidate in
            candidate.resolvePathReferences()
            candidate.railways[activeRailwayIndex] = current
            return .changed
        }
        status = "已将 \(source.name) 拼接到 \(current.name)\(placingSourceBefore ? "之前" : "之后")；标尺和天窗保持当前线路数据"
        return true
    }

    func removeActiveRailway() {
        guard document.railways.count > 1, document.railways.indices.contains(activeRailwayIndex) else { status = "至少保留一条线路"; return }
        let railway = activeRailway, name = railway.name
        guard document.railways.filter({ $0.name == name }).count == 1 else { status = "线路名称有歧义，未删除"; return }
        session.performTransaction(.init("删除线路")) { candidate in
            candidate.resolvePathReferences()
            for path in candidate.paths.indices {
                for segment in candidate.paths[path].segments.indices where candidate.paths[path].segments[segment].railwayReference.resolvedID(in: candidate.railways) == railway.id {
                    candidate.paths[path].segments[segment].railwayReference = .unresolved(name: name, reason: .missing)
                }
            }
            candidate.railways.remove(at: activeRailwayIndex)
            for index in candidate.pages.indices { candidate.pages[index].railwayNames.removeAll { $0 == name } }
            return .changed
        }
        selectedRailwayName = nil
        windowState.reconcileSelections(in: document)
        status = "已删除线路 \(name)"
    }

    @discardableResult
    func mergeRailways(_ railways: [Railway]) -> Int {
        let candidates = railways.filter { incoming in !document.railways.contains(where: { $0.name == incoming.name }) }
        guard !candidates.isEmpty else { return 0 }
        captureUndo(); document.railways.append(contentsOf: candidates)
        for index in document.pages.indices { document.pages[index].railwayNames.append(contentsOf: candidates.map(\.name)) }
        isDirty = true; status = "已导入 \(candidates.count) 条线路"
        return candidates.count
    }

    func importRailways() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let source = try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: url.deletingPathExtension().lastPathComponent)
                let count = self.mergeRailways(source.railways)
                self.status = count == 0 ? "没有可导入的新线路（同名线路已跳过）" : "已导入 \(count) 条线路"
            } catch { self.status = "线路导入失败：\(error.localizedDescription)" }
        }
    }

    @discardableResult
    func mergeTrains(_ trains: [Train]) -> Int {
        guard !trains.isEmpty else { return 0 }
        captureUndo()
        for train in trains {
            if let index = document.trains.firstIndex(where: { $0.number == train.number }) { document.trains[index] = train }
            else { document.trains.append(train) }
        }
        isDirty = true; status = "已导入 \(trains.count) 列车"
        return trains.count
    }

    func importTrainsFromDiagram() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json, .qETRCTimetable]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let data = try Data(contentsOf: url)
                let source = try url.pathExtension.lowercased() == "trc"
                    ? TRCExchange.decode(data, fallbackName: url.deletingPathExtension().lastPathComponent)
                    : QETRCFileDecoder.decode(data, fallbackName: url.deletingPathExtension().lastPathComponent)
                self.mergeTrains(source.trains)
            } catch { self.status = "列车导入失败：\(error.localizedDescription)" }
        }
    }

    func compareDiagram() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json, .qETRCTimetable]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let data = try Data(contentsOf: url)
                let reference = try url.pathExtension.lowercased() == "trc"
                    ? TRCExchange.decode(data, fallbackName: url.deletingPathExtension().lastPathComponent)
                    : QETRCFileDecoder.decode(data, fallbackName: url.deletingPathExtension().lastPathComponent)
                self.comparisonResults = DiagramComparison.compare(current: self.document, reference: reference)
                self.isComparisonPresented = true; self.status = "运行图对比完成：\(self.comparisonResults.count) 项差异"
            } catch { self.status = "运行图对比失败：\(error.localizedDescription)" }
        }
    }

    @discardableResult
    func removeStation(at stationIndex: Int) -> Bool {
        guard document.railways.indices.contains(activeRailwayIndex), document.railways[activeRailwayIndex].stations.indices.contains(stationIndex) else { return false }
        let railway = document.railways[activeRailwayIndex]
        guard document.railways.filter({ $0.name == railway.name }).count == 1 else { status = "线路名称有歧义，未删除车站"; return false }
        let name = railway.stations[stationIndex].name
        var dependencies: [String] = []
        if bindingResult.trains.values.contains(where: { result in
            (result.runs + result.isolatedStations).contains { $0.railwayID == railway.id && $0.stops.contains { $0.stationIndex == stationIndex } }
        }) { dependencies.append("列车时刻表") }
        if railway.rulers.contains(where: { $0.intervals.contains(where: { $0.from == name || $0.to == name }) }) { dependencies.append("标尺") }
        if railway.forbids.contains(where: { $0.from == name || $0.to == name }) { dependencies.append("天窗") }
        if document.paths.contains(where: { path in
            (path.startStation == name && path.segments.first?.railwayReference.resolvedID(in: document.railways) == railway.id) ||
                path.segments.contains(where: { $0.railwayReference.resolvedID(in: document.railways) == railway.id && $0.endStation == name })
        }) { dependencies.append("列车径路") }
        guard dependencies.isEmpty else {
            status = "车站 \(name) 仍被\(dependencies.joined(separator: "、"))引用，不能删除"
            return false
        }
        captureUndo()
        document.railways[activeRailwayIndex].stations.remove(at: stationIndex)
        isDirty = true; status = "已删除车站 \(name)"
        return true
    }

    /// Qt baseline edit changes this Railway only. Global station-name
    /// replacement is a separate command; do not rewrite train/path names here.
    func renameStation(at stationIndex: Int, to proposedName: String) {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].stations.indices.contains(stationIndex) else { return }
        let newName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldName = document.railways[activeRailwayIndex].stations[stationIndex].name
        guard document.railways.filter({ $0.name == activeRailway.name }).count == 1 else { status = "线路名称有歧义，未修改车站"; return }
        guard !newName.isEmpty, newName != oldName else { return }
        guard !document.railways[activeRailwayIndex].stations.contains(where: { $0.name == newName }) else {
            status = "当前线路已存在车站 \(newName)"
            return
        }
        session.performTransaction(.init("修改本线路站名")) { candidate in
        candidate.railways[activeRailwayIndex].stations[stationIndex].name = newName
        for rulerIndex in candidate.railways[activeRailwayIndex].rulers.indices {
            for intervalIndex in candidate.railways[activeRailwayIndex].rulers[rulerIndex].intervals.indices {
                if candidate.railways[activeRailwayIndex].rulers[rulerIndex].intervals[intervalIndex].from == oldName {
                    candidate.railways[activeRailwayIndex].rulers[rulerIndex].intervals[intervalIndex].from = newName
                }
                if candidate.railways[activeRailwayIndex].rulers[rulerIndex].intervals[intervalIndex].to == oldName {
                    candidate.railways[activeRailwayIndex].rulers[rulerIndex].intervals[intervalIndex].to = newName
                }
            }
        }
        for forbidIndex in candidate.railways[activeRailwayIndex].forbids.indices {
            if candidate.railways[activeRailwayIndex].forbids[forbidIndex].from == oldName { candidate.railways[activeRailwayIndex].forbids[forbidIndex].from = newName }
            if candidate.railways[activeRailwayIndex].forbids[forbidIndex].to == oldName { candidate.railways[activeRailwayIndex].forbids[forbidIndex].to = newName }
        }
            return .changed
        }
        status = "已修改本线路车站 \(oldName) → \(newName)，列车站名未作全局替换"
    }

    func moveStation(from stationIndex: Int, by offset: Int) {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        guard document.railways.filter({ $0.name == activeRailway.name }).count == 1 else { status = "线路名称有歧义，未调整车站"; return }
        let (destination, overflow) = stationIndex.addingReportingOverflow(offset)
        let railwayIndex = activeRailwayIndex
        let indices = document.railways[railwayIndex].stations.indices
        guard !overflow, indices.contains(stationIndex), indices.contains(destination), stationIndex != destination else { return }
        let committed = session.performTransaction(.init("调整线路车站顺序")) { candidate in
            let moved = candidate.railways[railwayIndex].stations.remove(at: stationIndex)
            candidate.railways[railwayIndex].stations.insert(moved, at: destination)
            return .changed
        }
        if committed { status = "已调整车站顺序" }
    }

    func addRuler() {
        captureUndo()
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        let stations = document.railways[activeRailwayIndex].stations
        let intervals = zip(stations, stations.dropFirst()).map { RulerInterval(from: $0.name, to: $1.name, runtime: 600, startAllowance: 0, stopAllowance: 0) }
        document.railways[activeRailwayIndex].rulers.append(Ruler(name: "新建标尺", intervals: intervals))
        isDirty = true; status = "已添加标尺"
    }

    func duplicateRuler(at rulerIndex: Int) {
        guard document.railways.indices.contains(activeRailwayIndex), document.railways[activeRailwayIndex].rulers.indices.contains(rulerIndex) else { return }
        captureUndo()
        let source = document.railways[activeRailwayIndex].rulers[rulerIndex]
        let names = Set(document.railways[activeRailwayIndex].rulers.map(\.name))
        var suffix = 1; var name = "\(source.name) 副本"
        while names.contains(name) { suffix += 1; name = "\(source.name) 副本 \(suffix)" }
        let copy = Ruler(name: name, intervals: source.intervals, different: source.different,
                         preservedPayload: source.preservedPayload)
        document.railways[activeRailwayIndex].rulers.insert(copy, at: rulerIndex + 1)
        isDirty = true; status = "已创建标尺副本 \(name)"
    }

    func removeRuler(at rulerIndex: Int) {
        guard document.railways.indices.contains(activeRailwayIndex), document.railways[activeRailwayIndex].rulers.indices.contains(rulerIndex) else { return }
        captureUndo()
        let name = document.railways[activeRailwayIndex].rulers.remove(at: rulerIndex).name
        isDirty = true; status = "已删除标尺 \(name)"
    }

    func updateRuler(at rulerIndex: Int, name proposedName: String? = nil, different: Bool? = nil) {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].rulers.indices.contains(rulerIndex) else { return }
        let old = document.railways[activeRailwayIndex].rulers[rulerIndex]
        let name = proposedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? old.name
        guard !name.isEmpty else { status = "标尺名称不能为空"; return }
        guard name == old.name || !document.railways[activeRailwayIndex].rulers.enumerated().contains(where: {
            $0.offset != rulerIndex && $0.element.name == name
        }) else { status = "标尺名称 \(name) 已存在"; return }
        let updatedDifferent = different ?? old.different
        guard name != old.name || updatedDifferent != old.different else { return }
        captureUndo()
        document.railways[activeRailwayIndex].rulers[rulerIndex].name = name
        document.railways[activeRailwayIndex].rulers[rulerIndex].different = updatedDifferent
        if name != old.name {
            let railwayID = document.railways[activeRailwayIndex].id
            if document.railways[activeRailwayIndex].ordinateRulerName == old.name {
                document.railways[activeRailwayIndex].ordinateRulerName = name
            }
            for pathIndex in document.paths.indices {
                for segmentIndex in document.paths[pathIndex].segments.indices
                    where document.paths[pathIndex].segments[segmentIndex].railwayReference.resolvedID(in: document.railways) == railwayID {
                    for pathRulerIndex in document.paths[pathIndex].rulers.indices
                        where document.paths[pathIndex].rulers[pathRulerIndex].rulerNames.indices.contains(segmentIndex)
                            && document.paths[pathIndex].rulers[pathRulerIndex].rulerNames[segmentIndex] == old.name {
                        document.paths[pathIndex].rulers[pathRulerIndex].rulerNames[segmentIndex] = name
                    }
                }
            }
        }
        isDirty = true; status = "已更新标尺 \(name)"
    }

    func updateRulerInterval(rulerIndex: Int, intervalIndex: Int, to updated: RulerInterval) {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].rulers.indices.contains(rulerIndex),
              document.railways[activeRailwayIndex].rulers[rulerIndex].intervals.indices.contains(intervalIndex),
              document.railways[activeRailwayIndex].rulers[rulerIndex].intervals[intervalIndex] != updated else { return }
        captureUndo()
        document.railways[activeRailwayIndex].rulers[rulerIndex].intervals[intervalIndex] = updated
        isDirty = true; status = "已更新标尺区间"
    }

    /// Merges interval data from another ruler following qETRC's RulerNode
    /// rule: zero means unset, and source values only overwrite populated
    /// target fields when `overwrite` is requested.
    @discardableResult
    func mergeRuler(targetIndex: Int, sourceIndex: Int, overwrite: Bool) -> Int {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].rulers.indices.contains(targetIndex),
              document.railways[activeRailwayIndex].rulers.indices.contains(sourceIndex),
              targetIndex != sourceIndex else { return 0 }
        let source = document.railways[activeRailwayIndex].rulers[sourceIndex]
        var merged = document.railways[activeRailwayIndex].rulers[targetIndex]
        var changed = 0
        for sourceInterval in source.intervals {
            if let index = merged.intervals.firstIndex(where: { $0.from == sourceInterval.from && $0.to == sourceInterval.to }) {
                var target = merged.intervals[index]
                let prior = target
                if target.runtime == 0 || (overwrite && sourceInterval.runtime != 0) { target.runtime = sourceInterval.runtime }
                if target.startAllowance == 0 || (overwrite && sourceInterval.startAllowance != 0) { target.startAllowance = sourceInterval.startAllowance }
                if target.stopAllowance == 0 || (overwrite && sourceInterval.stopAllowance != 0) { target.stopAllowance = sourceInterval.stopAllowance }
                if target != prior { changed += 1; merged.intervals[index] = target }
            } else {
                merged.intervals.append(sourceInterval)
                changed += 1
            }
        }
        guard changed > 0 else { status = "标尺没有可合并的数据"; return 0 }
        captureUndo()
        document.railways[activeRailwayIndex].rulers[targetIndex] = merged
        isDirty = true; status = "已从 \(source.name) 合并 \(changed) 个标尺区间"
        return changed
    }

    func addRulerInterval(at rulerIndex: Int) {
        guard document.railways.indices.contains(activeRailwayIndex), document.railways[activeRailwayIndex].rulers.indices.contains(rulerIndex) else { return }
        captureUndo()
        let stations = activeRailway.stations
        let interval = zip(stations, stations.dropFirst()).first { pair in
            !document.railways[activeRailwayIndex].rulers[rulerIndex].intervals.contains { $0.from == pair.0.name && $0.to == pair.1.name }
        }
        document.railways[activeRailwayIndex].rulers[rulerIndex].intervals.append(RulerInterval(from: interval?.0.name ?? "发站", to: interval?.1.name ?? "到站", runtime: 600, startAllowance: 0, stopAllowance: 0))
        isDirty = true; status = "已添加标尺区间"
    }

    func removeRulerInterval(rulerIndex: Int, intervalIndex: Int) {
        guard document.railways.indices.contains(activeRailwayIndex), document.railways[activeRailwayIndex].rulers.indices.contains(rulerIndex), document.railways[activeRailwayIndex].rulers[rulerIndex].intervals.indices.contains(intervalIndex) else { return }
        captureUndo(); document.railways[activeRailwayIndex].rulers[rulerIndex].intervals.remove(at: intervalIndex)
        isDirty = true; status = "已删除标尺区间"
    }

    func synthesizeRuler() {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        do {
            let ruler = try RulerSynthesis.synthesize(name: "综合标尺 \(activeRailway.rulers.count + 1)", railway: activeRailway, trains: document.trains, periodHours: document.options.periodHours,
                paths: document.paths, allRailways: document.railways, maxPassedStations: document.options.maxPassedStations, bindings: bindingResult)
            let index = activeRailwayIndex
            session.performTransaction(.init("综合标尺")) { document in document.railways[index].rulers.append(ruler); return .changed }
            status = "已从列车时刻综合标尺"
        } catch { status = "无法综合标尺，未修改文档：\(error.localizedDescription)" }
    }

    func addRulerFromSpeed(speedKPH: Double, startAllowance: Int, stopAllowance: Int) {
        guard activeRailway.stations.count >= 2 else { status = "至少需要两个车站才能生成标尺"; return }
        captureUndo()
        let ruler = RulerSynthesis.fromSpeed(name: "速度标尺 (activeRailway.rulers.count + 1)", railway: activeRailway, speedKPH: speedKPH, startAllowance: startAllowance, stopAllowance: stopAllowance)
        document.railways[activeRailwayIndex].rulers.append(ruler)
        isDirty = true; status = "已按 (Int(speedKPH)) km/h 生成标尺"
    }

    @discardableResult
    func commitForbidGap(railwayID:UUID,revision:DocumentRevision,leg:RailwayLeg,category:String,beforeID:String,afterID:String)->Bool {
        guard revision==session.revision,
              let i=document.railways.firstIndex(where:{$0.id==railwayID}),
              let gap=try? ForbidGapDraft.make(document:document,railway:document.railways[i],leg:leg,category:category,beforeID:beforeID,afterID:afterID) else{return false}
        guard session.performTransaction(.init("按两条运行线手动添加天窗"),{ candidate in
            guard let j=candidate.railways.firstIndex(where:{$0.id==railwayID}) else{return .unchanged}
            candidate.railways[j].forbids.append(gap.window)
            return .changed
        }) else{return false}
        status="已按两条运行线间空档添加天窗，尚未保存。"
        return true
    }

    func addForbid() {
        guard document.railways.indices.contains(activeRailwayIndex),
              let leg=(RailwayLeg.chain(activeRailway.stations,down:true)+RailwayLeg.chain(activeRailway.stations,down:false)).first else{return}
        captureUndo()
        let first=activeRailway.stations[leg.from].name,last=activeRailway.stations[leg.to].name
        document.railways[activeRailwayIndex].forbids.append(ForbidWindow(name: "综合维修", from: first, to: last, start: 60, end: 120))
        isDirty = true; status = "已添加天窗"
    }

    func updateForbidDisplaySettings(named name: String, different: Bool? = nil, downShow: Bool? = nil, upShow: Bool? = nil) {
        guard document.railways.indices.contains(activeRailwayIndex) else { return }
        let old = document.railways[activeRailwayIndex].forbidSettings[name] ?? ForbidDisplaySettings()
        var updated = old
        if let different { updated.different = different }
        if let downShow { updated.downShow = downShow }
        if let upShow { updated.upShow = upShow }
        guard updated != old else { return }
        captureUndo(); document.railways[activeRailwayIndex].forbidSettings[name] = updated
        isDirty = true; status = "已更新\(name)天窗显示设置"
    }

    /// Commits a complete maintenance-window value from the native editor so
    /// qETRC forbid data participates in dirty tracking and undo.
    func updateForbid(at forbidIndex: Int, to updatedForbid: ForbidWindow) {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].forbids.indices.contains(forbidIndex),
              document.railways[activeRailwayIndex].forbids[forbidIndex] != updatedForbid else { return }
        captureUndo()
        document.railways[activeRailwayIndex].forbids[forbidIndex] = updatedForbid
        isDirty = true; status = "已更新天窗 \(updatedForbid.name)"
    }

    func removeForbid(at forbidIndex: Int) {
        guard document.railways.indices.contains(activeRailwayIndex),
              document.railways[activeRailwayIndex].forbids.indices.contains(forbidIndex) else { return }
        captureUndo()
        document.railways[activeRailwayIndex].forbids.remove(at: forbidIndex)
        isDirty = true; status = "已删除天窗"
    }

    func addRouting() {
        captureUndo()
        document.routings.append(TrainRouting(name: "新建交路", model: "", owner: "", note: "", entries: []))
        isDirty = true; status = "已添加交路"
    }

    func updateRoutingMetadata(at index: Int, name: String? = nil, model: String? = nil, owner: String? = nil, note: String? = nil) {
        guard document.routings.indices.contains(index) else { return }
        captureUndo()
        if let name { document.routings[index].name = name }
        if let model { document.routings[index].model = model }
        if let owner { document.routings[index].owner = owner }
        if let note { document.routings[index].note = note }
        isDirty = true; status = "已更新交路"
    }

    func updateRoutingEntry(routingIndex: Int, entryIndex: Int, trainNumber: String? = nil,
                            link: Bool? = nil, startStation: String? = nil, endStation: String? = nil) {
        guard document.routings.indices.contains(routingIndex),
              document.routings[routingIndex].entries.indices.contains(entryIndex) else { return }
        let old = document.routings[routingIndex].entries[entryIndex]
        var updated = old
        if let trainNumber { updated.trainNumber = trainNumber }
        if let link { updated.link = link }
        if let startStation { updated.startStation = startStation }
        if let endStation { updated.endStation = endStation }
        guard updated != old else { return }
        captureUndo()
        document.routings[routingIndex].entries[entryIndex] = updated
        isDirty = true; status = "已更新交路车次 \(updated.trainNumber)"
    }

    func addVirtualRoutingEntry(to routingIndex: Int) {
        guard document.routings.indices.contains(routingIndex) else { return }
        captureUndo()
        document.routings[routingIndex].entries.append(RoutingEntry(trainNumber: "虚拟车次", link: true, virtual: true))
        isDirty = true; status = "已添加虚拟交路车次"
    }

    func removeRoutingEntry(routingIndex: Int, entryIndex: Int) {
        guard document.routings.indices.contains(routingIndex),
              document.routings[routingIndex].entries.indices.contains(entryIndex) else { return }
        captureUndo()
        document.routings[routingIndex].entries.remove(at: entryIndex)
        isDirty = true; status = "已删除交路车次"
    }

    func removeRouting(at index: Int) {
        guard document.routings.indices.contains(index) else { return }
        captureUndo(); document.routings.remove(at: index); isDirty = true; status = "已删除交路"
    }

    /// Appends or inserts another routing's ordered entries into the target and
    /// removes the source routing, matching qETRC's routing merge operation.
    @discardableResult
    func mergeRouting(targetIndex: Int, sourceIndex: Int, insertAt: Int? = nil) -> Bool {
        guard document.routings.indices.contains(targetIndex),
              document.routings.indices.contains(sourceIndex), targetIndex != sourceIndex else { return false }
        let source = document.routings[sourceIndex]
        let target = document.routings[targetIndex]
        captureUndo()
        var entries = target.entries
        let position = min(max(insertAt ?? entries.count, 0), entries.count)
        entries.insert(contentsOf: source.entries, at: position)
        document.routings[targetIndex].entries = entries
        document.routings.remove(at: sourceIndex)
        isDirty = true
        status = "已将交路 \(source.name) 合并至 \(target.name)"
        return true
    }

    func replaceRoutingEntries(at index: Int, text: String) {
        guard document.routings.indices.contains(index) else { return }
        let entries = RoutingTextParser.parse(text, knownTrainNumbers: Set(document.trains.map(\.number)))
        guard !entries.isEmpty else { status = "交路文本中没有可识别的车次"; return }
        captureUndo(); document.routings[index].entries = entries
        isDirty = true; status = "已解析 \(entries.count) 个交路车次"
    }

    func identifyRoutingEntries() {
        let known = Set(document.trains.map(\.number)); var changed = 0
        captureUndo()
        for routingIndex in document.routings.indices {
            for entryIndex in document.routings[routingIndex].entries.indices {
                let virtual = !known.contains(document.routings[routingIndex].entries[entryIndex].trainNumber)
                if document.routings[routingIndex].entries[entryIndex].virtual != virtual { document.routings[routingIndex].entries[entryIndex].virtual = virtual; changed += 1 }
            }
        }
        guard changed > 0 else { status = "交路车次识别结果无需更新"; return }
        isDirty = true; status = "已更新 \(changed) 个交路车次引用"
    }

    func addPath() {
        let names = Set(document.paths.map(\.name))
        var name = "新建径路"; var suffix = 2
        while names.contains(name) { name = "新建径路 \(suffix)"; suffix += 1 }
        session.performTransaction(.init("添加径路")) { candidate in
            candidate.paths.append(TrainPath(name: name, note: "", trainNumbers: [], valid: true))
            return .changed
        }
        status = "已添加列车径路"
    }

    func updatePathMetadata(at index: Int, name: String? = nil, startStation: String? = nil, valid: Bool? = nil) {
        guard document.paths.indices.contains(index) else { return }
        let old = document.paths[index]
        if let name, name != old.name {
            guard !name.isEmpty, !document.paths.enumerated().contains(where: { $0.offset != index && $0.element.name == name }) else { status = "径路名称为空或重复"; return }
        }
        guard name.map({ $0 != old.name }) == true || startStation.map({ $0 != old.startStation }) == true || valid.map({ $0 != old.valid }) == true else { return }
        session.performTransaction(.init("更新径路")) { candidate in
            if let name { candidate.paths[index].name = name }
            if let startStation { candidate.paths[index].startStation = startStation }
            if let valid { candidate.paths[index].valid = valid }
            return .changed
        }
        status = "已更新列车径路"
    }

    func updatePathSegment(pathIndex: Int, segmentIndex: Int, railwayName: String? = nil, endStation: String? = nil, mileage: Double? = nil) {
        guard document.paths.indices.contains(pathIndex), document.paths[pathIndex].segments.indices.contains(segmentIndex) else { return }
        if let railwayName, document.railways.filter({ $0.name == railwayName }).count > 1 { status = "线路引用有歧义，未修改区段"; return }
        let old = document.paths[pathIndex].segments[segmentIndex]
        guard railwayName.map({ $0 != old.railwayName }) == true || endStation.map({ $0 != old.endStation }) == true || mileage.map({ $0 != old.mileage }) == true else { return }
        guard mileage.map({ $0.isFinite && $0 >= 0 }) ?? true else { status = "里程无效"; return }
        session.performTransaction(.init("更新径路区段")) { candidate in
            if let railwayName { candidate.paths[pathIndex].segments[segmentIndex].railwayName = railwayName }
            if let endStation { candidate.paths[pathIndex].segments[segmentIndex].endStation = endStation }
            if let mileage { candidate.paths[pathIndex].segments[segmentIndex].mileage = mileage }
            candidate.paths[pathIndex].segments[segmentIndex].resolveRailway(in: candidate.railways)
            return .changed
        }
        status = "已更新径路区段"
    }

    func updatePathRuler(pathIndex: Int, rulerIndex: Int, name: String? = nil, segmentIndex: Int? = nil, rulerName: String? = nil) {
        guard document.paths.indices.contains(pathIndex), document.paths[pathIndex].rulers.indices.contains(rulerIndex) else { return }
        if let segmentIndex { guard document.paths[pathIndex].rulers[rulerIndex].rulerNames.indices.contains(segmentIndex) else { return } }
        let old = document.paths[pathIndex].rulers[rulerIndex]
        guard name.map({ $0 != old.name }) == true || (segmentIndex != nil && rulerName != nil && old.rulerNames[segmentIndex!] != rulerName!) else { return }
        session.performTransaction(.init("更新径路标尺")) { candidate in
            if let name { candidate.paths[pathIndex].rulers[rulerIndex].name = name }
            if let segmentIndex, let rulerName { candidate.paths[pathIndex].rulers[rulerIndex].rulerNames[segmentIndex] = rulerName }
            return .changed
        }
        status = "已更新径路标尺"
    }

    func removePath(at index: Int) {
        guard document.paths.indices.contains(index) else { return }
        session.performTransaction(.init("删除径路")) { candidate in candidate.paths.remove(at: index); return .changed }
        status = "已删除列车径路"
    }

    func duplicatePath(at index: Int) {
        guard document.paths.indices.contains(index) else { return }
        let source = document.paths[index]
        let names = Set(document.paths.map(\.name))
        var suffix = 1
        var name = "\(source.name) 副本"
        while names.contains(name) { suffix += 1; name = "\(source.name) 副本 \(suffix)" }
        let rulers = source.rulers.map { PathRuler(name: $0.name, rulerNames: $0.rulerNames) }
        var copy = TrainPath(name: name, note: source.note, startStation: source.startStation,
                             segments: source.segments.map { TrainPathSegment(railwayName: $0.railwayName, endStation: $0.endStation, direction: $0.direction, mileage: $0.mileage, preservedPayload: $0.preservedPayload, railwayReference: $0.railwayReference) },
                             rulers: rulers, trainNumbers: source.trainNumbers, valid: source.valid, preservedPayload: source.preservedPayload)
        copy.trainReferences = source.trainReferences
        let committed = session.performTransaction(.init("复制径路")) { candidate in
            candidate.resolvePathReferences()
            var next: [UUID: Int] = [:]
            for index in copy.trainReferences.indices {
                let reference = copy.trainReferences[index]
                if let id = reference.resolvedID(in: candidate.trains) {
                    guard let order = next[id] ?? candidate.nextPathAssignmentOrder(for: id) else { return .unchanged }
                    let (following, overflow) = order.addingReportingOverflow(1)
                    guard !overflow else { return .unchanged }
                    copy.trainReferences[index] = .resolved(trainID: id, originalName: reference.wireName, pathOrder: order)
                    next[id] = following
                }
            }
            candidate.paths.insert(copy, at: index + 1)
            candidate.resolvePathReferences()
            return .changed
        }
        guard committed else { status = "关联顺序超出可用范围，未复制径路"; return }
        status = "已创建径路副本 \(name)"
    }

    /// Creates the opposite-direction path following qETRC's reversal rule:
    /// walk segments backward, make each original start the new endpoint and
    /// invert direction.  A known one-way endpoint prevents the operation.
    @discardableResult
    func addReversePath(for index: Int) -> Bool {
        guard document.paths.indices.contains(index) else { return false }
        let source = document.paths[index]
        guard let last = source.segments.last else { status = "空径路不能创建反向径路"; return false }
        let originalStarts = source.segments.indices.map { segmentIndex in
            segmentIndex == 0 ? source.startStation : source.segments[segmentIndex - 1].endStation
        }
        for segmentIndex in source.segments.indices {
            let segment = source.segments[segmentIndex]
            guard let railwayID = segment.railwayReference.resolvedID(in: document.railways),
                  let railway = document.railways.first(where: { $0.id == railwayID }),
                  let start = railway.stations.first(where: { $0.name == originalStarts[segmentIndex] }),
                  let end = railway.stations.first(where: { $0.name == segment.endStation }) else {
                status = "径路含有不存在的线路或车站，无法创建反向径路"
                return false
            }
            guard (start.direction ?? 3) == 3, (end.direction ?? 3) == 3 else {
                status = "径路节点站 \(start.direction ?? 3)／\(end.direction ?? 3) 为单向站，无法创建反向径路"
                return false
            }
        }
        let names = Set(document.paths.map(\.name))
        var suffix = 1
        var name = "\(source.name) 反向"
        while names.contains(name) { suffix += 1; name = "\(source.name) 反向 \(suffix)" }
        let segments = source.segments.indices.reversed().map { segmentIndex in
            let segment = source.segments[segmentIndex]
            return TrainPathSegment(railwayName: segment.railwayName, endStation: originalStarts[segmentIndex], direction: segment.direction == 0 ? 1 : 0, mileage: segment.mileage, preservedPayload: segment.preservedPayload, railwayReference: segment.railwayReference)
        }
        let rulers = source.rulers.map { ruler in
            PathRuler(name: ruler.name, rulerNames: Array(ruler.rulerNames.reversed()))
        }
        let reverse = TrainPath(name: name, note: source.note, startStation: last.endStation,
                                segments: segments, rulers: rulers, trainNumbers: [], valid: source.valid,
                                preservedPayload: source.preservedPayload)
        session.performTransaction(.init("创建反向径路")) { candidate in candidate.paths.insert(reverse, at: index + 1); return .changed }
        status = "已创建反向径路 \(name)"
        return true
    }

    func toggleTrain(_ number: String, inRoutingAt index: Int) {
        guard document.routings.indices.contains(index) else { return }
        captureUndo()
        if let entry = document.routings[index].entries.firstIndex(where: { $0.trainNumber == number }) { document.routings[index].entries.remove(at: entry) }
        else { document.routings[index].entries.append(RoutingEntry(trainNumber: number, link: true, virtual: false)) }
        isDirty = true
    }

    func toggleTrain(_ number: String, inPathAt index: Int) {
        let matches = document.trains.filter { $0.number == number }
        guard matches.count == 1 else { status = "车次名称不存在或有歧义，未分配径路"; return }
        toggleTrain(id: matches[0].id, inPathAt: index)
    }

    func toggleTrain(id: Train.ID, inPathAt index: Int) {
        guard document.paths.indices.contains(index) else { return }
        guard let train = document.trains.first(where: { $0.id == id }), document.trains.filter({ $0.number == train.number }).count == 1 else { status = "车次引用有歧义，未分配径路"; return }
        session.performTransaction(.init("分配或取消径路")) { candidate in
            candidate.resolvePathReferences()
            if let position = candidate.paths[index].trainReferences.firstIndex(where: { $0.resolvedID(in: candidate.trains) == id }) {
                candidate.paths[index].trainReferences.remove(at: position)
            } else {
                guard let order = candidate.nextPathAssignmentOrder(for: id) else { return .unchanged }
                candidate.paths[index].trainReferences.append(.resolved(trainID: id, originalName: train.number, pathOrder: order))
            }
            return .changed
        }
    }

    func addPath(from route: NetworkRoute) {
        guard !route.railways.isEmpty, route.stations.count == route.railways.count + 1,
              route.railways.allSatisfy({ name in document.railways.filter { $0.name == name }.count == 1 }) else { status = "寻径结果的线路引用无效或有歧义"; return }
        var segments: [TrainPathSegment] = []
        var edgeStart = 0
        while edgeStart < route.railways.count {
            let railwayName = route.railways[edgeStart]
            var edgeEnd = edgeStart
            while edgeEnd + 1 < route.railways.count, route.railways[edgeEnd + 1] == railwayName { edgeEnd += 1 }
            let start = route.stations[edgeStart], end = route.stations[edgeEnd + 1]
            let railway = document.railways.first(where: { $0.name == railwayName })
            let startIndex = railway?.stations.firstIndex(where: { $0.name == start }) ?? 0
            let endIndex = railway?.stations.firstIndex(where: { $0.name == end }) ?? startIndex
            let mileage = railway.map { abs(($0.stations[safe: endIndex]?.kilometer ?? 0) - ($0.stations[safe: startIndex]?.kilometer ?? 0)) } ?? 0
            segments.append(TrainPathSegment(railwayName: railwayName, endStation: end, direction: endIndex >= startIndex ? 0 : 1, mileage: mileage))
            edgeStart = edgeEnd + 1
        }
        let base = "\(route.stations.first ?? "")–\(route.stations.last ?? "")"
        var name = base, suffix = 2
        while document.paths.contains(where: { $0.name == name }) { name = "\(base) \(suffix)"; suffix += 1 }
        session.performTransaction(.init("根据路网创建径路")) { candidate in
            candidate.paths.append(TrainPath(name: name, note: "\(route.stations.joined(separator: " → "))\n总里程：\(String(format: "%.1f", route.distance)) km", startStation: route.stations.first ?? "", segments: segments, trainNumbers: [], valid: !segments.isEmpty))
            candidate.resolvePathReferences()
            return .changed
        }
        status = "已根据路网创建径路"
    }

    func addTag(_ tag: String, to trainID: Train.ID) {
        let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, let index = document.trains.firstIndex(where: { $0.id == trainID }), !document.trains[index].tags.contains(normalized) else { return }
        captureUndo(); document.trains[index].tags.append(normalized); ensureTagDefinition(normalized)
        isDirty = true; status = "已添加标签 \(normalized)"
    }

    func removeTag(_ tag: String, from trainID: Train.ID) {
        guard let index = document.trains.firstIndex(where: { $0.id == trainID }) else { return }
        captureUndo(); document.trains[index].tags.removeAll { $0 == tag }; isDirty = true; status = "已删除标签 \(tag)"
    }

    private func ensureTagDefinition(_ name: String) {
        if !document.tagDefinitions.contains(where: { $0.name == name }) {
            document.tagDefinitions.append(TrainTagDefinition(name: name))
        }
    }

    func createTagDefinition(_ name: String) {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !trainTags.contains(normalized) else { return }
        captureUndo(); document.tagDefinitions.append(TrainTagDefinition(name: normalized))
        isDirty = true; status = "已创建标签 \(normalized)"
    }

    func renameTagDefinition(_ oldName: String, to newName: String) {
        let normalized = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized != oldName, !trainTags.contains(normalized),
              let index = document.tagDefinitions.firstIndex(where: { $0.name == oldName }) else { return }
        captureUndo(); document.tagDefinitions[index].name = normalized
        for trainIndex in document.trains.indices {
            document.trains[trainIndex].tags = document.trains[trainIndex].tags.map { $0 == oldName ? normalized : $0 }
        }
        if activeTags.remove(oldName) != nil { activeTags.insert(normalized) }
        isDirty = true; status = "已将标签 \(oldName) 更名为 \(normalized)"
    }

    func setTagNote(_ name: String, note: String) {
        guard let index = document.tagDefinitions.firstIndex(where: { $0.name == name }),
              document.tagDefinitions[index].note != note else { return }
        captureUndo(); document.tagDefinitions[index].note = note
        isDirty = true; status = "已更新标签 \(name) 的备注"
    }

    func deleteTagDefinition(_ name: String) {
        guard document.tagDefinitions.contains(where: { $0.name == name }) else { return }
        captureUndo(); document.tagDefinitions.removeAll { $0.name == name }
        for index in document.trains.indices { document.trains[index].tags.removeAll { $0 == name } }
        activeTags.remove(name)
        isDirty = true; status = "已删除标签 \(name)及其列车关联"
    }

    func save() {
        guard let sourceURL else { saveAs(); return }
        // Imported TRC is an exchange format, not a complete document checkpoint.
        guard sourceURL.pathExtension.lowercased() != "trc" else { saveAs(); return }
        do {
            if try session.isProtectedImportSource(sourceURL) { saveAs(); return }
        } catch { status = "保存失败：\(error.localizedDescription)"; return }
        write(to: sourceURL)
    }

    func saveAs() {
        let identity = session.documentID
        let complete: @MainActor (URL?) -> Void = { [weak self] url in
            guard let self, let url, self.session.documentID == identity else { return }
            self.write(to: url)
        }
        if let saveDestinationPicker {
            saveDestinationPicker("\(document.title).pyetgr", complete)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.qETRCDocument, .json]
        panel.nameFieldStringValue = "\(document.title).pyetgr"
        panel.begin { response in complete(response == .OK ? panel.url : nil) }
    }

    private func write(to url: URL) {
        let identity = session.documentID
        session.saveService.save(to: url) { [weak self] result in
            guard let self, self.session.documentID == identity else { return }
            switch result {
            case .success(let saved):
                guard saved.confirmation != .differentDocument && saved.confirmation != .superseded else { return }
                self.status = "已保存 \(url.lastPathComponent)" + (self.isDirty ? "（当前仍有未保存修改）" : "")
            case .failure(let error): self.status = "保存失败：\(error.localizedDescription)"
            }
        }
    }

    func undo() {
        guard session.undo() else { return }
        windowState.reconcileSelections(in: document)
        status = "已撤销"
    }

    func redo() {
        guard session.redo() else { return }
        windowState.reconcileSelections(in: document)
        status = "已重做"
    }

    // Unmigrated commands still capture eagerly and can record no-op entries.
    private func captureUndo() { session.captureLegacyUndo() }

    func toggleCategory(_ category: String) {
        if activeCategories.contains(category) { activeCategories.remove(category) } else { activeCategories.insert(category) }
    }

    func toggleTagFilter(_ tag: String) {
        if activeTags.contains(tag) { activeTags.remove(tag) } else { activeTags.insert(tag) }
    }

    func saveTrainFilter(_ filter: SavedTrainFilter, replacing oldName: String? = nil) {
        let normalized = filter.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty,
              !document.savedFilters.contains(where: { $0.name == normalized && $0.name != oldName }) else { return }
        captureUndo()
        var updated = filter
        updated.name = normalized
        if let oldName, let index = document.savedFilters.firstIndex(where: { $0.name == oldName }) {
            document.savedFilters[index] = updated
        } else {
            document.savedFilters.append(updated)
        }
        isDirty = true; status = "已保存列车筛选器 \(normalized)"
    }

    func deleteTrainFilter(_ name: String) {
        guard document.savedFilters.contains(where: { $0.name == name }) else { return }
        captureUndo(); document.savedFilters.removeAll { $0.name == name }
        isDirty = true; status = "已删除列车筛选器 \(name)"
    }

    func applyTrainFilter(_ filter: SavedTrainFilter) {
        let visibility = document.trains.map { filter.matches($0, in: document) }
        guard zip(document.trains, visibility).contains(where: { $0.0.visible != $0.1 }) else { return }
        captureUndo()
        for index in document.trains.indices { document.trains[index].visible = visibility[index] }
        isDirty = true; status = "已应用列车筛选器 \(filter.name)"
    }

    func importTimetableCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                var imported = self.document
                let count = try CSVExchange.importTimetable(self.readText(at: url), into: &imported)
                self.captureUndo()
                self.document = imported
                self.isDirty = true; self.status = "已导入 \(count) 列车时刻表"
            } catch { self.status = "CSV 导入失败：\(error.localizedDescription)" }
        }
    }

    func importTrainInfoCSV() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.commaSeparatedText, .plainText]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                var imported = self.document
                let count = try CSVExchange.importTrainInfo(self.readText(at: url), into: &imported)
                self.captureUndo()
                self.document = imported
                self.isDirty = true; self.status = "已导入 \(count) 条列车基本信息"
            } catch { self.status = "列车信息 CSV 导入失败：\(error.localizedDescription)" }
        }
    }

    func importTRF() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "trf") ?? .plainText]; panel.allowsMultipleSelection = true
        panel.begin { [weak self] response in
            guard response == .OK, let self else { return }
            do {
                let trains = try panel.urls.map { url in try TRFExchange.decode(Data(contentsOf: url), fallbackName: url.deletingPathExtension().lastPathComponent) }
                guard !trains.isEmpty else { return }
                self.session.performTransaction(.init("导入 TRF 时刻表")) { document in
                    for train in trains {
                        if let index = document.trains.firstIndex(where: { $0.number == train.number }) { document.trains[index] = train }
                        else { document.trains.append(train) }
                    }
                    return .changed
                }
                self.status = "已导入 \(trains.count) 个 TRF 列车"
            } catch { self.status = "TRF 导入失败，未修改文档：\(error.localizedDescription)" }
        }
    }

    func importStationCSV() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.commaSeparatedText, .plainText]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let count = try CSVExchange.importStations(self.readText(at: url), into: &self.document.railways[self.activeRailwayIndex])
                self.isDirty = true; self.status = "已导入 \(count) 个车站"
            } catch { self.status = "车站 CSV 导入失败：\(error.localizedDescription)" }
        }
    }

    func importRulerCSV() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.commaSeparatedText, .plainText]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let ruler = try CSVExchange.importRuler(self.readText(at: url), name: url.deletingPathExtension().lastPathComponent)
                self.document.railways[self.activeRailwayIndex].rulers.append(ruler); self.isDirty = true; self.status = "已导入标尺 \(ruler.name)"
            } catch { self.status = "标尺 CSV 导入失败：\(error.localizedDescription)" }
        }
    }

    func importForbidCSV() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.commaSeparatedText, .plainText]; panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let windows = try CSVExchange.importForbids(self.readText(at: url), name: "综合维修")
                self.document.railways[self.activeRailwayIndex].forbids.append(contentsOf: windows); self.isDirty = true; self.status = "已导入 \(windows.count) 条天窗"
            } catch { self.status = "天窗 CSV 导入失败：\(error.localizedDescription)" }
        }
    }

    func exportTimetableCSV() {
        do { export(try CSVExchange.timetableCSV(for: document.trains), name: "列车时刻表.csv") }
        catch { status = "时刻表导出失败：\(error.localizedDescription)" }
    }
    func exportTrainInfoCSV() { export(CSVExchange.trainInfoCSV(for: document.trains), name: "列车信息.csv") }
    func exportStationCSV() { export(CSVExchange.stationCSV(for: activeRailway), name: "\(activeRailway.name)-车站.csv") }
    func exportEventCSV() {
        do { export(try CSVExchange.eventCSV(for: document.trains, periodHours: document.options.periodHours), name: "列车事件表.csv") }
        catch { status = "事件表导出失败：\(error.localizedDescription)" }
    }
    func exportIntervalCountCSV() {
        export(CSVExchange.intervalCountCSV(for: activeRailway, trains: document.trains,
                                           paths: document.paths, allRailways: document.railways,
                                           maxPassedStations: document.options.maxPassedStations, bindings: bindingResult),
               name: "\(activeRailway.name)-断面对数表.csv")
    }
    func exportIntervalPairCountCSV(_ counts: [IntervalPairCount], centerStation: String, asSource: Bool) {
        export(CSVExchange.intervalPairCountCSV(counts, centerStation: centerStation, asSource: asSource),
               name: "\(activeRailway.name)-\(centerStation)-区间对数表.csv")
    }
    func exportRulerCSV() { guard let ruler = activeRailway.rulers.first else { status = "当前线路没有标尺"; return }; export(CSVExchange.rulerCSV(for: ruler), name: "\(ruler.name).csv") }
func exportForbidCSV() { guard !activeRailway.forbids.contains(where:{$0.fourClock != nil || $0.unknownFourClockPayload != nil}) else { status="CSV不能无损保存四时刻天窗，请保存运行图";return }; export(CSVExchange.forbidCSV(for: activeRailway.forbids), name: "\(activeRailway.name)-天窗.csv") }
    func exportDiagramPNG(scope: DiagramOutputScope = .fullPage) {
        let renderer=diagramRenderer(scope:scope,adaptiveTables:true)
        DiagramOutputEvents.record("export.prepare",session:session,detail:"PNG; scope=\(scope); scale=\(renderer.scale); viewport=\(String(describing:windowState.diagramViewport)); scene=\(renderer.makeScene().size); diagnostics=\(renderer.makeScene().diagnostics)")
        guard scope != .currentView || windowState.diagramViewport != nil else { status="无法导出：当前视口尚未完成布局";return }
        guard let data=DiagramExport.png(renderer:renderer,viewport:scope == .currentView ? windowState.diagramViewport : nil) else { status="无法导出：页面尺寸或几何无效";return }
        exportBinary(data,name:"\(activePage.name).png",type:.png,warnings:renderer.typography.substitutions)
    }
    func exportDiagramPDF(scope: DiagramOutputScope = .fullPage) {
        let renderer=diagramRenderer(scope:scope,adaptiveTables:true)
        DiagramOutputEvents.record("export.prepare",session:session,detail:"PDF; scope=\(scope); scale=\(renderer.scale); viewport=\(String(describing:windowState.diagramViewport)); scene=\(renderer.makeScene().size); diagnostics=\(renderer.makeScene().diagnostics)")
        guard scope != .currentView || windowState.diagramViewport != nil else { status="无法导出：当前视口尚未完成布局";return }
        guard let data=DiagramExport.pdf(renderer:renderer,viewport:scope == .currentView ? windowState.diagramViewport : nil) else { status="无法导出：页面尺寸或几何无效";return }
        exportBinary(data,name:"\(activePage.name).pdf",type:.pdf,warnings:renderer.typography.substitutions)
    }

    func exportTRC() {
        guard !activeRailway.forbids.contains(where:{$0.fourClock != nil || $0.unknownFourClockPayload != nil}) else {status="TRC不能无损保存四时刻天窗，请保存运行图";return}
        do { exportBinary(try TRCExchange.encode(document, railway: activeRailway), name: "\(document.title).trc", type: .qETRCTimetable) }
        catch { status = "TRC 导出失败：\(error.localizedDescription)" }
    }
    func exportActiveRailway() {
        do { exportBinary(try QETRCFileEncoder.encode(activeRailwayExportDocument()), name: "\(activeRailway.name).pyetgr", type: .json) }
        catch { status = "导出单线路运行图失败：\(error.localizedDescription)" }
    }

    /// A pure, testable export projection: retain the current page's complete
    /// presentation model while limiting the document to its active railway.
    func activeRailwayExportDocument() -> DiagramDocument {
        let stationNames = Set(activeRailway.stations.map(\.name))
        let trains = document.trains.filter { $0.stops.filter { stationNames.contains($0.station) }.count >= 2 }
        // Exporting a subset must not silently reset its Qt-compatible page
        // display configuration.  Start from the value model and narrow only
        // the railway membership.
        var page = activePage
        page.railwayNames = [activeRailway.name]
        return exportProjection(title: activeRailway.name, railways: [activeRailway], page: page, trains: trains)
    }
    func exportActivePage() {
        do { exportBinary(try QETRCFileEncoder.encode(activePageExportDocument()), name: "\(activePage.name).pyetgr", type: .json) }
        catch { status = "导出运行图页面失败：\(error.localizedDescription)" }
    }

    /// A pure export projection used by the save panel and regression tests.
    func activePageExportDocument() -> DiagramDocument {
        let railways = pageRailways
        let identifiers = Set(railways.map(\.id))
        let trains = document.trains.filter { train in
            bindingResult.trains[train.id]?.runs.contains(where: { identifiers.contains($0.railwayID) }) == true
        }
        var page = activePage
        page.railwayNames = railways.map(\.name)
        return exportProjection(title: activePage.name, railways: railways, page: page, trains: trains)
    }

    private func exportProjection(title: String, railways: [Railway], page: DiagramPage, trains: [Train]) -> DiagramDocument {
        var projection = document
        projection.title = title
        projection.railways = railways
        projection.pages = [page]
        projection.trains = trains
        let railwayIDs = Set(railways.map(\.id))
        let trainIDs = Set(trains.map(\.id))
        projection.paths = document.paths.compactMap { path in
            guard path.segments.allSatisfy({ $0.railwayReference.resolvedID(in: document.railways).map { railwayIDs.contains($0) } == true }) else { return nil }
            var copy = path
            copy.resolveReferences(in: document.trains)
            copy.trainReferences = copy.trainReferences.filter { reference in reference.resolvedID(in: document.trains).map { trainIDs.contains($0) } ?? true }
            return copy
        }
        return projection
    }

    func addPathSegment(to pathIndex: Int) {
        guard document.paths.indices.contains(pathIndex) else { return }
        guard document.railways.filter({ $0.name == activeRailway.name }).count == 1 else { status = "线路名称有歧义，未添加区段"; return }
        session.performTransaction(.init("添加径路区段")) { candidate in
        let railway = activeRailway
        let end = railway.stations.last?.name ?? ""
        candidate.paths[pathIndex].segments.append(TrainPathSegment(railwayName: railway.name, endStation: end, direction: 0, mileage: railway.stations.last?.kilometer ?? 0))
        for rulerIndex in candidate.paths[pathIndex].rulers.indices { candidate.paths[pathIndex].rulers[rulerIndex].rulerNames.append("") }
        candidate.resolvePathReferences()
            return .changed
        }
        status = "已添加径路区段"
    }

    func removePathSegment(pathIndex: Int, segmentIndex: Int) {
        guard document.paths.indices.contains(pathIndex), document.paths[pathIndex].segments.indices.contains(segmentIndex) else { return }
        session.performTransaction(.init("删除径路区段")) { candidate in
        candidate.paths[pathIndex].segments.remove(at: segmentIndex)
        for rulerIndex in candidate.paths[pathIndex].rulers.indices where candidate.paths[pathIndex].rulers[rulerIndex].rulerNames.indices.contains(segmentIndex) { candidate.paths[pathIndex].rulers[rulerIndex].rulerNames.remove(at: segmentIndex) }
            return .changed
        }
        status = "已删除径路区段"
    }

    func addPathRuler(to pathIndex: Int) {
        guard document.paths.indices.contains(pathIndex) else { return }
        session.performTransaction(.init("添加径路标尺")) { candidate in
        let path = candidate.paths[pathIndex]
        candidate.paths[pathIndex].rulers.append(PathRuler(name: "径路标尺 \(path.rulers.count + 1)", rulerNames: Array(repeating: "", count: path.segments.count)))
            return .changed
        }
        status = "已添加径路标尺"
    }

    func removePathRuler(pathIndex: Int, rulerIndex: Int) {
        guard document.paths.indices.contains(pathIndex), document.paths[pathIndex].rulers.indices.contains(rulerIndex) else { return }
        session.performTransaction(.init("删除径路标尺")) { candidate in
        candidate.paths[pathIndex].rulers.remove(at: rulerIndex)
            return .changed
        }
        status = "已删除径路标尺"
    }

    private func export(_ text: String, name: String) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.commaSeparatedText]; panel.nameFieldStringValue = name
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do { try self?.writeExport(Data(text.utf8), to: url) }
            catch { self?.status = "导出失败：\(error.localizedDescription)" }
        }
    }

    func exportDiagramData(_ data:Data,name:String,type:UTType) { exportBinary(data,name:name,type:type) }

    private func exportBinary(_ data: Data?, name: String, type: UTType,warnings:[String] = []) {
        guard let data else { status = "无法渲染运行图"; return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [type]; panel.nameFieldStringValue = name
        panel.begin { [weak self] response in
            guard let self else { return }
            guard response == .OK, let url = panel.url else {
                DiagramOutputEvents.record("export.cancel",session:session);return
            }
            DiagramOutputEvents.record("export.selected",session:session,url:url)
            do {
                try writeExport(data,to:url)
                if !warnings.isEmpty { status += "；字体替换："+warnings.joined(separator:"；") }
                DiagramOutputEvents.record("export.written",session:session,url:url,detail:"\(data.count) bytes; "+warnings.joined(separator:"；"))
            } catch {
                status="导出失败：\(error.localizedDescription)"
                DiagramOutputEvents.record("export.failed",session:session,url:url,detail:error.localizedDescription)
            }
        }
    }

    private func readText(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb18030) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    /// Shared export write boundary, including .pyetgr projections. Never enters
    /// the full save service or updates source URL/checkpoint/history.
    func writeExport(_ data: Data, to url: URL) throws {
        try session.validateWriteTarget(url)
        let permit = try session.fileRegistry.reserve(url, session: session, operation: .export, requestID: UUID())
        defer { session.fileRegistry.release(permit) }
        if let sourceURL, ["pyetgr", "json"].contains(sourceURL.pathExtension.lowercased()),
           url.standardizedFileURL.resolvingSymlinksInPath() == sourceURL.standardizedFileURL.resolvingSymlinksInPath() {
            throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteFileExists.rawValue,
                          userInfo: [NSLocalizedDescriptionKey: "导出不能覆盖当前完整运行图文件，请选择其他目标。"])
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try session.fileRegistry.validate(permit, session: session)
        try data.write(to: url, options: .atomic)
        status = "已导出 \(url.lastPathComponent)"
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
