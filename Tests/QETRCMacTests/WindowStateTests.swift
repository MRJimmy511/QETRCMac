import Foundation
import Observation
import SwiftUI
import Testing
import os
@testable import QETRCMac

@MainActor private func windowFixture() -> DiagramDocument {
    var document = DiagramDocument.preview
    document.railways.append(Railway(name: "第二线路", stations: []))
    document.pages.append(DiagramPage(name: "第二页面", railwayNames: ["第二线路"]))
    return document
}

@Test @MainActor func windowStateHasOneIndependentStorePerWorkspace() {
    let document = windowFixture()
    let first = DiagramWorkspace(document: document)
    let second = DiagramWorkspace(document: document)
    let store = first.windowState
    let owner = first.session
    #expect(store !== second.windowState)
    first.windowState.searchText = "first"
    first.windowState.scale = 3
    first.windowState.selectedTrainID = document.trains[0].id
    first.windowState.isInspectorVisible = false
    #expect(first.searchText == "first" && first.scale == 3)
    #expect(second.searchText.isEmpty && second.scale == 1)
    #expect(second.selectedTrainID == nil && second.isInspectorVisible)
    first.addTrain(); first.undo(); first.redo(); first.newDiagram()
    #expect(first.windowState === store && first.session === owner)
    #expect(second.document.trains.count == document.trains.count)
    #expect(!second.isDirty)
}

@Test @MainActor func windowStateEveryPanelFacadeForwardsBothWays() {
    let workspace = DiagramWorkspace(document: .preview)
    let pairs: [(ReferenceWritableKeyPath<DiagramWorkspace, Bool>, ReferenceWritableKeyPath<WindowState, Bool>)] = [
        (\.isImporting, \.isImporting),
        (\.isOpenConfirmationPresented, \.isOpenConfirmationPresented),
        (\.isInspectorVisible, \.isInspectorVisible),
        (\.isAnalysisPresented, \.isAnalysisPresented),
        (\.isRailwayEditorPresented, \.isRailwayEditorPresented),
        (\.isPageEditorPresented, \.isPageEditorPresented),
        (\.isRoutingEditorPresented, \.isRoutingEditorPresented),
        (\.isRouteFinderPresented, \.isRouteFinderPresented),
        (\.isComparisonPresented, \.isComparisonPresented),
        (\.isIntervalExchangePresented, \.isIntervalExchangePresented),
        (\.isTimetableAdjustPresented, \.isTimetableAdjustPresented),
        (\.isTypeRulesPresented, \.isTypeRulesPresented),
        (\.isTagEditorPresented, \.isTagEditorPresented),
        (\.isSavedFilterEditorPresented, \.isSavedFilterEditorPresented)
    ]
    let revision = workspace.session.revision
    for (facade, stored) in pairs {
        let initial = workspace[keyPath: facade]
        #expect(initial == (stored == \WindowState.isInspectorVisible))
        let binding = Bindable(workspace)[dynamicMember: facade]
        binding.wrappedValue = !initial
        #expect(workspace.windowState[keyPath: stored] == !initial)
        workspace.windowState[keyPath: stored] = initial
        #expect(binding.wrappedValue == initial)
    }
    #expect(workspace.session.revision == revision && !workspace.isDirty)
}

@Test @MainActor func windowStateObservationCrossesFacadeWithoutNotifyingDocument() {
    let workspace = DiagramWorkspace(document: .preview)
    let facadeChanges = OSAllocatedUnfairLock(initialState: 0)
    let storeChanges = OSAllocatedUnfairLock(initialState: 0)
    let documentChanges = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking { _ = workspace.searchText } onChange: {
        facadeChanges.withLock { $0 += 1 }
    }
    withObservationTracking { _ = workspace.windowState.activeTags } onChange: {
        storeChanges.withLock { $0 += 1 }
    }
    withObservationTracking { _ = workspace.document; _ = workspace.session.revision } onChange: {
        documentChanges.withLock { $0 += 1 }
    }
    workspace.windowState.searchText = "direct store"
    workspace.toggleTagFilter("through facade")
    #expect(facadeChanges.withLock { $0 } == 1)
    #expect(storeChanges.withLock { $0 } == 1)
    #expect(documentChanges.withLock { $0 } == 0)
}

@Test @MainActor func windowStateReconciliationHandlesMissingEntitiesAndEmptyDocuments() throws {
    var document = windowFixture()
    let state = WindowState()
    state.selectedTrainID = UUID()
    state.selectedPageID = UUID()
    state.selectedRailwayName = "不存在"
    let before = try QETRCFileEncoder.encode(document)
    state.reconcileSelections(in: document)
    #expect(state.selectedTrainID == nil && state.selectedRailwayName == nil)
    #expect(state.selectedPageID == document.pages.first?.id)
    #expect(try QETRCFileEncoder.encode(document) == before)
    state.selectedRailwayName = document.railways.first?.name
    state.reconcileSelections(in: document)
    #expect(state.selectedRailwayName == document.railways.first?.name)
    document.pages = []; document.railways = []; document.trains = []
    state.reconcileSelections(in: document)
    #expect(state.selectedPageID == nil && state.selectedRailwayName == nil)
    state.reconcileSelections(in: windowFixture())
    #expect(state.selectedPageID == nil && state.selectedTrainID == nil)
}

@Test @MainActor func windowStatePersistedVisibilityPageSettingsAndFiltersRemainDocumentData() throws {
    var document = windowFixture()
    document.trains[0].visible = false
    document.pages[0].hiddenCategories = ["持久隐藏"]
    document.pages[0].secondsPerPixel = 32
    document.savedFilters = [SavedTrainFilter(name: "持久筛选")]
    let workspace = DiagramWorkspace(document: document)
    let bytes = try QETRCFileEncoder.encode(workspace.document)
    workspace.windowState.activeCategories = ["临时分类"]
    workspace.windowState.activeTags = ["临时标签"]
    workspace.windowState.scale = 4
    workspace.windowState.status = "临时反馈"
    workspace.windowState.pendingOpenURL = URL(fileURLWithPath: "/not-opened/test.pyetgr")
    #expect(workspace.activeCategories == ["临时分类"] && workspace.activeTags == ["临时标签"])
    #expect(workspace.status == "临时反馈" && workspace.pendingOpenURL == workspace.windowState.pendingOpenURL)
    #expect(try QETRCFileEncoder.encode(workspace.document) == bytes)
    let reopened = try QETRCFileDecoder.decode(bytes, fallbackName: "roundtrip")
    #expect(!reopened.trains[0].visible)
    #expect(reopened.pages[0].hiddenCategories == ["持久隐藏"])
    #expect(reopened.pages[0].secondsPerPixel == 32)
    #expect(reopened.savedFilters.map(\.name) == ["持久筛选"])
}

@Test @MainActor func windowStateChangesPreserveDocumentRevisionCheckpointAndHistory() throws {
    let workspace = DiagramWorkspace(document: windowFixture())
    workspace.addTypeRule(); workspace.undo()
    let owner = workspace.session
    let identity = owner.documentID
    let revision = owner.revision
    let checkpoint = owner.savedStateID
    let bytes = try QETRCFileEncoder.encode(workspace.document)
    workspace.selectedTrainID = workspace.document.trains.last?.id
    workspace.selectedPageID = workspace.document.pages.last?.id
    workspace.selectedRailwayName = "第二线路"
    workspace.scale = 1.75
    workspace.searchText = "G"
    workspace.toggleCategory("高速")
    workspace.toggleTagFilter("临时")
    workspace.isInspectorVisible = false
    workspace.isAnalysisPresented = true
    workspace.isRailwayEditorPresented = true
    workspace.isPageEditorPresented = true
    workspace.isRoutingEditorPresented = true
    workspace.isRouteFinderPresented = true
    let oldBatchRequest = workspace.windowState.batchInspectorFocusRequest
    workspace.windowState.batchInspectorFocusRequest = UUID()
    #expect(workspace.windowState.batchInspectorFocusRequest != oldBatchRequest)
    workspace.isComparisonPresented = true
    workspace.isIntervalExchangePresented = true
    workspace.isTimetableAdjustPresented = true
    workspace.isTypeRulesPresented = true
    workspace.isTagEditorPresented = true
    workspace.isSavedFilterEditorPresented = true
    workspace.isImporting = true
    workspace.pendingOpenURL = URL(fileURLWithPath: "/not-opened/window.pyetgr")
    workspace.isOpenConfirmationPresented = true
    workspace.status = "窗口反馈"
    #expect(workspace.session === owner && owner.documentID == identity)
    #expect(owner.revision == revision && owner.savedStateID == checkpoint)
    #expect(!workspace.isDirty && !owner.canUndo && owner.canRedo)
    #expect(try QETRCFileEncoder.encode(workspace.document) == bytes)
}

@Test @MainActor func windowStateUndoRedoPreservesValidSelectionsAndFilters() {
    let workspace = DiagramWorkspace(document: windowFixture())
    let train = workspace.document.trains[0].id
    let page = workspace.document.pages[1].id
    workspace.selectedTrainID = train
    workspace.selectedPageID = page
    workspace.selectedRailwayName = "第二线路"
    workspace.searchText = "保留搜索"; workspace.scale = 2
    workspace.updateTrainPresentation(id: train, number: "S2D")
    workspace.undo()
    #expect(workspace.selectedTrainID == train && workspace.selectedPageID == page)
    #expect(workspace.selectedRailwayName == "第二线路")
    #expect(workspace.searchText == "保留搜索" && workspace.scale == 2)
    #expect(!workspace.isDirty)
    workspace.redo()
    #expect(workspace.selectedTrainID == train && workspace.selectedPageID == page)
    #expect(workspace.selectedRailwayName == "第二线路" && workspace.isDirty)
}

@Test @MainActor func windowStateUndoAddedEntitiesClearsOnlyInvalidSelections() {
    let workspace = DiagramWorkspace(document: windowFixture())
    let train = workspace.document.trains[0].id
    workspace.selectedTrainID = train
    workspace.addPage()
    let addedPage = workspace.selectedPageID
    workspace.undo()
    #expect(workspace.selectedTrainID == train)
    #expect(workspace.selectedPageID == workspace.document.pages.first?.id)
    workspace.redo()
    // A valid current selection must not jump back to the newly restored page.
    #expect(workspace.selectedPageID != addedPage)
    workspace.addTrain()
    let addedTrain = workspace.selectedTrainID
    workspace.undo()
    #expect(workspace.selectedTrainID == nil)
    workspace.redo()
    #expect(workspace.document.trains.contains { $0.id == addedTrain })
    #expect(workspace.selectedTrainID == nil)
}

@Test @MainActor func windowStateDeletePageReconcilesRailwayWithoutChangingOtherUIState() {
    let workspace = DiagramWorkspace(document: windowFixture())
    workspace.selectedPageID = workspace.document.pages[1].id
    workspace.selectedRailwayName = "第二线路"
    workspace.selectedTrainID = workspace.document.trains[0].id
    let train = workspace.selectedTrainID
    workspace.searchText = "保留"; workspace.isInspectorVisible = false
    workspace.removeActivePage()
    #expect(workspace.selectedPageID == workspace.document.pages.first?.id)
    #expect(workspace.selectedRailwayName == nil || workspace.selectedRailwayName == workspace.activeRailway.name)
    #expect(workspace.selectedTrainID == train)
    #expect(workspace.searchText == "保留" && !workspace.isInspectorVisible)
}

@Test @MainActor func windowStateDeletionAndUndoPreserveRemainingValidSelection() {
    let workspace = DiagramWorkspace(document: windowFixture())
    workspace.selectedTrainID = workspace.document.trains.last?.id
    workspace.removeSelectedTrain()
    let remaining = workspace.selectedTrainID
    #expect(workspace.selectedTrain != nil)
    workspace.undo()
    #expect(workspace.selectedTrainID == remaining)
    workspace.redo()
    #expect(workspace.selectedTrainID == remaining)
    workspace.selectedPageID = workspace.document.pages.last?.id
    workspace.selectedRailwayName = "第二线路"
    workspace.removeActiveRailway()
    #expect(workspace.selectedRailwayName == nil)
    #expect(workspace.selectedPageID == workspace.document.pages.last?.id)
}

@Test @MainActor func windowStateFacadeBindingsAndNestedObservationRemainLive() {
    let workspace = DiagramWorkspace(document: .preview)
    let notifications = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking { _ = workspace.searchText; _ = workspace.filteredTrains } onChange: {
        notifications.withLock { $0 += 1 }
    }
    let bindings = Bindable(workspace)
    bindings.searchText.wrappedValue = "G8601"
    bindings.scale.wrappedValue = 1.5
    bindings.activeTags.wrappedValue.insert("临时")
    #expect(notifications.withLock { $0 } == 1)
    #expect(workspace.searchText == "G8601" && workspace.scale == 1.5)
    #expect(workspace.activeTags.contains("临时"))
    #expect(!workspace.isDirty)
}

@Test @MainActor func windowStateOpenNewPreserveOriginalResetRules() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-window-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("opened.pyetgr")
    try QETRCFileEncoder.encode(windowFixture()).write(to: url)
    let workspace = DiagramWorkspace(document: .preview)
    let owner = workspace.session
    workspace.searchText = "keep"; workspace.scale = 2; workspace.isInspectorVisible = false
    workspace.activeCategories = ["暂存"]
    workspace.open(url)
    #expect(workspace.selectedTrainID == workspace.document.trains.first?.id)
    #expect(workspace.selectedPageID == workspace.document.pages.first?.id)
    #expect(workspace.selectedRailwayName == workspace.document.pages.first?.railwayNames.first)
    workspace.newDiagram()
    #expect(workspace.selectedTrainID == nil)
    #expect(workspace.selectedPageID == workspace.document.pages.first?.id)
    #expect(workspace.selectedRailwayName == workspace.document.pages.first?.railwayNames.first)
    #expect(workspace.session === owner && !workspace.isDirty)
    // Existing open/new reset selections, not zoom/search/panels/temporary filters.
    #expect(workspace.searchText == "keep" && workspace.scale == 2 && !workspace.isInspectorVisible)
    #expect(workspace.activeCategories == ["暂存"])
}

@Test @MainActor func windowStateSaveAndExportRemainIndependentOfTemporaryFilters() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-window-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = DiagramWorkspace(document: .preview)
    workspace.addTypeRule()
    let bytes = try QETRCFileEncoder.encode(workspace.document)
    let trc = try TRCExchange.encode(workspace.document, railway: workspace.activeRailway)
    workspace.searchText = "无结果"; workspace.activeCategories = ["临时"]
    workspace.scale = 2; workspace.isInspectorVisible = false
    workspace.sourceURL = directory.appendingPathComponent("full.pyetgr")
    workspace.save()
    #expect(try Data(contentsOf: #require(workspace.sourceURL)) == bytes)
    #expect(!workspace.isDirty && workspace.session.canUndo)
    let revision = workspace.session.revision
    try workspace.writeExport(trc, to: directory.appendingPathComponent("projection.trc"))
    #expect(try Data(contentsOf: directory.appendingPathComponent("projection.trc")) == trc)
    #expect(workspace.session.revision == revision && !workspace.isDirty)
}


@Test @MainActor func sidebarNavigationSwitchesPagesAndActualLinesWithoutEditingDocument() throws {
    var document=windowFixture()
    let original=document.railways[0],other=document.railways[1]
    let third=Railway(name:"第三线路",stations:[])
    document.railways.append(third)
    document.pages[0].railwayNames=[original.name,other.name]
    document.pages[1].railwayNames=[other.name,third.name]
    document.pages.append(.init(name:"第三页面",railwayNames:[third.name]))
    document.pages.append(.init(name:"无效页面",railwayNames:["未绑定线路"]))
    let workspace=DiagramWorkspace(document:document)
    let revision=workspace.session.revision,bytes=try QETRCFileEncoder.encode(workspace.document)
    workspace.selectNavigationRailway(other.id)
    #expect(workspace.activeRailway.id==other.id)
    workspace.selectNavigationRailway(third.id)
    #expect(workspace.activeRailway.id==other.id)
    workspace.selectNavigationPage(document.pages[1].id)
    #expect(workspace.activeRailway.id==other.id && workspace.activePage.id==document.pages[1].id)
    workspace.selectNavigationRailway(third.id)
    #expect(workspace.activeRailway.id==third.id)
    workspace.selectNavigationPage(document.pages[0].id)
    #expect(workspace.selectedRailwayName==original.name && workspace.activeRailway.id==original.id)
    workspace.selectNavigationPage(document.pages[2].id)
    #expect(workspace.selectedRailwayName==third.name && workspace.activeRailway.id==third.id)
    workspace.selectNavigationPage(document.pages[3].id)
    #expect(workspace.pageRailways.isEmpty && workspace.selectedRailwayName==nil)
    workspace.selectNavigationPage(UUID())
    #expect(workspace.activePage.id==document.pages[3].id)
    #expect(workspace.session.revision==revision && !workspace.isDirty)
    #expect(try QETRCFileEncoder.encode(workspace.document)==bytes)
}


@Test @MainActor func dedicatedForbidEditorMenuStateIsWindowLocal() throws {
    let document=windowFixture()
    let first=DiagramWorkspace(document:document),second=DiagramWorkspace(document:document)
    first.selectNavigationPage(document.pages[1].id)
    let revision=first.session.revision,bytes=try QETRCFileEncoder.encode(first.document)
    first.windowState.isForbidEditorPresented=true
    #expect(first.activeRailway.name=="第二线路")
    #expect(first.windowState.isForbidEditorPresented && !second.windowState.isForbidEditorPresented)
    #expect(!first.isRailwayEditorPresented)
    first.windowState.isForbidEditorPresented=false
    #expect(first.session.revision==revision && !first.isDirty)
    #expect(try QETRCFileEncoder.encode(first.document)==bytes)
}
