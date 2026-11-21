import Foundation
import Observation

/// Per-window interaction state. Never encoded or recorded in document history.
/// Owns no document, saved revision, application preference, or derived business cache.
@MainActor @Observable
final class WindowState {
    var selectedTrainID: Train.ID?
    var selectedPageID: DiagramPage.ID?
    var selectedRailwayName: String?
    var searchText: String = ""
    var activeCategories: Set<String> = []
    var activeTags: Set<String> = []
    var isCanvasFocused=false
    var inspectorFocusRequest=UUID()
    var viewportRequest:DiagramViewportRequest?
    var axisScaleX: CGFloat = 1
    var axisScaleY: CGFloat = 1
    var sideTablesCollapsed = false
    var scale: CGFloat = 1
    var diagramViewport: CGRect? = nil
    var isImporting: Bool = false
    var isOpenConfirmationPresented: Bool = false
    var pendingOpenURL: URL?
    var isInspectorVisible: Bool = true
    var isAnalysisPresented: Bool = false
    var isRailwayEditorPresented: Bool = false
    var isPageEditorPresented: Bool = false
    var isRoutingEditorPresented: Bool = false
    var isRouteFinderPresented: Bool = false
    var isBatchOperationsPresented: Bool = false
    var isComparisonPresented: Bool = false
    var isIntervalExchangePresented: Bool = false
    var isTimetableAdjustPresented: Bool = false
    var isTypeRulesPresented: Bool = false
    var isTagEditorPresented: Bool = false
    var isSavedFilterEditorPresented: Bool = false
    var status: String = "就绪"

    /// Reconcile identities against a borrowed value snapshot, not a stored copy.
    /// Nil selections stay nil; valid selections are not restored from undo history.
    func reconcileSelections(in document: DiagramDocument) {
        if let selectedTrainID, !document.trains.contains(where: { $0.id == selectedTrainID }) {
            self.selectedTrainID = nil
        }
        if let selectedPageID, !document.pages.contains(where: { $0.id == selectedPageID }) {
            self.selectedPageID = document.pages.first?.id
        }
        if let selectedRailwayName {
            let page = document.pages.first(where: { $0.id == selectedPageID }) ?? document.pages.first
            let exists = document.railways.contains(where: { $0.name == selectedRailwayName })
            let included = page?.railwayNames.contains(selectedRailwayName) ?? true
            if !exists || !included { self.selectedRailwayName = nil }
        }
    }
}
