import Foundation
import Observation

enum NewTrainMode: Hashable { case blank, template }

/// Per-window interaction state. Never encoded or recorded in document history.
/// Owns no document, saved revision, application preference, or derived business cache.
@MainActor @Observable
final class WindowState {
    var selectedTrainID: Train.ID? {
        didSet { additionalSelectedTrainIDs.removeAll() }
    }
    private var additionalSelectedTrainIDs: Set<Train.ID> = []
    var selectedTrainIDs: Set<Train.ID> {
        guard let selectedTrainID else { return [] }
        return additionalSelectedTrainIDs.union([selectedTrainID])
    }

    func selectTrains(_ ids: [Train.ID], primary: Train.ID?) {
        selectedTrainID = primary.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
        if let selectedTrainID {
            additionalSelectedTrainIDs = Set(ids).subtracting([selectedTrainID])
        }
    }
    var selectedPageID: DiagramPage.ID?
    var selectedRailwayName: String?
    var searchText: String = ""
    var activeCategories: Set<String> = []
    var activeTags: Set<String> = []
    var isCanvasFocused=false
    // A repeat click on the same train must reveal it again after manual scrolling.
    var trainRevealRequest = UUID()
    var inspectorFocusRequest=UUID()
    var viewportRequest:DiagramViewportRequest?
    var axisScaleX: CGFloat = 1
    var axisScaleY: CGFloat = 1
    var sideTablesCollapsed = false
    var sidebarStudies: [UUID: SpeedRulerStudy] = [:]
    // The latest successful preview is discoverable without changing the
    // currently selected ruler in the drawing.
    var rulerCatalogStudies: [UUID: SpeedRulerStudy] = [:]
    func currentRulerStudy(railwayID: UUID, documentID: UUID, revision: DocumentRevision) -> SpeedRulerStudy? {
        [rulerCatalogStudies[railwayID],sidebarStudies[railwayID]].compactMap { $0 }.first {
            $0.documentID == documentID && $0.revision == revision
        }
    }
    var sidebarChoices: [UUID: UUID] = [:]
    var scale: CGFloat = 1
    var diagramViewport: CGRect? = nil
    var isImporting: Bool = false
    var isOpenConfirmationPresented: Bool = false
    var pendingOpenURL: URL?
    var isInspectorVisible: Bool = true
    var isAnalysisPresented: Bool = false
    var isRailwayEditorPresented: Bool = false
    var isForbidEditorPresented: Bool = false
    var isPageEditorPresented: Bool = false
    var isRoutingEditorPresented: Bool = false
    var isRouteFinderPresented: Bool = false
    var batchInspectorFocusRequest = UUID()
    var isComparisonPresented: Bool = false
    var isIntervalExchangePresented: Bool = false
    var isTimetableAdjustPresented: Bool = false
    var isTypeRulesPresented: Bool = false
    var isTrainPrefixGuidePresented = false
    var isRulerInterpolationPresented = false
    var isRulerPaintPresented = false
    var isRulerCatalogPresented = false
    var isSmartRulerPresented = false
    var isTagEditorPresented: Bool = false
    var isSavedFilterEditorPresented: Bool = false
    var status: String = "就绪"

    /// Reconcile identities against a borrowed value snapshot, not a stored copy.
    /// Nil selections stay nil; valid selections are not restored from undo history.
    func reconcileSelections(in document: DiagramDocument) {
        let selected = selectedTrainIDs
        let valid = document.trains.map(\.id).filter { selected.contains($0) }
        if valid.count != selected.count {
            selectTrains(valid, primary: selectedTrainID)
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
