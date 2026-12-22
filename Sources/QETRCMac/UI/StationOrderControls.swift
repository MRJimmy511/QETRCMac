import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An index is meaningful only in the document revision and list that supplied it.
struct StationOrderPosition: Codable, Equatable, Sendable {
    enum ListKind: String, Codable, Sendable { case timetable, railway }

    let sessionID: UUID
    let documentID: UUID
    let generation: UInt64
    let ownerID: UUID
    let list: ListKind
    let index: Int

    static let contentType = UTType(exportedAs: "org.qetrc.station-order", conformingTo: .data)

    @MainActor
    init(workspace: DiagramWorkspace, ownerID: UUID, list: ListKind, index: Int) {
        sessionID = workspace.session.registryID
        documentID = workspace.session.documentID
        generation = workspace.session.generation
        self.ownerID = ownerID
        self.list = list
        self.index = index
    }

    func matchesList(_ other: Self) -> Bool {
        sessionID == other.sessionID && documentID == other.documentID &&
            generation == other.generation && ownerID == other.ownerID && list == other.list
    }

    func insertionIndex(relativeTo row: Self, after: Bool) -> Int? {
        guard matchesList(row), index != row.index, index >= 0, row.index >= 0 else { return nil }
        let (slot, overflow) = row.index.addingReportingOverflow(after ? 1 : 0)
        guard !overflow else { return nil }
        let destination = slot - (index < slot ? 1 : 0)
        return destination == index ? nil : destination
    }

    @MainActor
    func move(to destination: Self, in workspace: DiagramWorkspace) -> Bool {
        let current = Self(workspace: workspace, ownerID: destination.ownerID,
                           list: destination.list, index: destination.index)
        let (offset, overflow) = destination.index.subtractingReportingOverflow(index)
        guard matchesList(destination), destination == current, !overflow, offset != 0 else { return false }
        switch list {
        case .timetable:
            guard workspace.selectedTrainID == ownerID else { return false }
            workspace.moveStop(in: ownerID, from: index, by: offset)
        case .railway:
            guard workspace.activeRailway.id == ownerID else { return false }
            workspace.moveStation(from: index, by: offset)
        }
        return workspace.session.generation != generation
    }
}

struct StationOrderHandle: View {
    let name: String
    let position: StationOrderPosition
    let canMoveUp: Bool
    let canMoveDown: Bool
    var railwayStation: Station? = nil
    let moveByOne: @MainActor (Int) -> Void

    var body: some View {
        if canMoveUp || canMoveDown {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
                .help("拖动调整站序")
                .accessibilityLabel("调整\(name)的顺序")
                .accessibilityAction(named: Text("向上移动")) {
                    if canMoveUp { moveByOne(-1) }
                }
                .accessibilityAction(named: Text("向下移动")) {
                    if canMoveDown { moveByOne(1) }
                }
                .onDrag({
                    let provider = NSItemProvider()
                    if let data = try? JSONEncoder().encode(position) {
                        provider.registerDataRepresentation(forTypeIdentifier: StationOrderPosition.contentType.identifier,
                                                            visibility: .ownProcess) { completion in
                            completion(data, nil)
                            return nil
                        }
                    }
                    return provider
                }) {
                    if let railwayStation {
                        RailwayStationDragPreview(station: railwayStation)
                    } else {
                        Label(name, systemImage: "line.3.horizontal")
                            .padding(8)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
        }
    }
}

private struct RailwayStationDragPreview: View {
    let station: Station

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(station.name, systemImage: "line.3.horizontal").font(.headline)
            Text("里程 \(station.kilometer.formatted()) km · 等级 \(station.level ?? 4)")
            Text("上行里程 \(station.counter.map { $0.formatted() + " km" } ?? "同正向里程")")
            Text("股道 \(station.tracks.isEmpty ? "未设置" : station.tracks.joined(separator: "、"))")
            Text("方向 \(["不通过", "下行", "上行", "上下行"][min(3, max(0, station.direction ?? 3))]) · 客运 \((station.passenger ?? true) ? "是" : "否") · 货运 \((station.freight ?? true) ? "是" : "否")")
            Text("显示 \((station.visible ?? true) ? "是" : "否") · 前一区间正线数 \(station.previousTrackCount.map(String.init) ?? "未设置")")
        }
        .font(.caption)
        .fixedSize(horizontal: true, vertical: true)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct StationOrderDropTarget: ViewModifier {
    let position: StationOrderPosition
    let workspace: DiagramWorkspace
    let autoscroll: StationOrderAutoscroll
    @State private var edge: VerticalEdge?
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .background(StationOrderScrollAttachment(autoscroll: autoscroll).allowsHitTesting(false))
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            .overlay(alignment: edge == .bottom ? .bottom : .top) {
                if edge != nil {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(height: 3)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [StationOrderPosition.contentType],
                    delegate: StationOrderDrop(position: position, workspace: workspace, height: height, edge: $edge, autoscroll: autoscroll))
    }
}

private struct StationOrderDrop: DropDelegate {
    let position: StationOrderPosition
    let workspace: DiagramWorkspace
    let height: CGFloat
    @Binding var edge: VerticalEdge?
    let autoscroll: StationOrderAutoscroll

    func dropUpdated(info: DropInfo) -> DropProposal? {
        edge = info.location.y >= height / 2 ? .bottom : .top
        Task { @MainActor in autoscroll.start() }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { edge = nil }

    func performDrop(info: DropInfo) -> Bool {
        Task { @MainActor in autoscroll.stop() }
        let after = info.location.y >= height / 2
        edge = nil
        guard let provider = info.itemProviders(for: [StationOrderPosition.contentType]).first else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: StationOrderPosition.contentType.identifier) { data, _ in
            guard let data, let source = try? JSONDecoder().decode(StationOrderPosition.self, from: data),
                  let index = source.insertionIndex(relativeTo: position, after: after) else { return }
            Task { @MainActor in
                let destination = StationOrderPosition(workspace: workspace, ownerID: position.ownerID,
                                                       list: position.list, index: index)
                _ = source.move(to: destination, in: workspace)
            }
        }
        return true
    }
}


/// Native list drag updates can stop while the pointer rests at an edge.
/// Keep the attached clip view moving until the pointer leaves the edge or the mouse is released.
@MainActor
final class StationOrderAutoscroll {
    weak var scrollView: NSScrollView?
    private var loop: Task<Void, Never>?

    nonisolated static func step(pointer: CGFloat, within range: ClosedRange<CGFloat>) -> CGFloat {
        guard range.contains(pointer) else { return 0 }
        let band = min(36, (range.upperBound - range.lowerBound) / 3)
        guard band > 0 else { return 0 }
        let fromTop = pointer - range.lowerBound
        let fromBottom = range.upperBound - pointer
        if fromTop < band { return -max(1, (band - fromTop) / 3) }
        if fromBottom < band { return max(1, (band - fromBottom) / 3) }
        return 0
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard self?.scrollAtPointer() == true else { break }
                try? await Task.sleep(for: .milliseconds(26))
            }
            if !Task.isCancelled { self?.loop = nil }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    private func scrollAtPointer() -> Bool {
        guard NSEvent.pressedMouseButtons & 1 != 0,
              let scrollView, let window = scrollView.window, window.isKeyWindow else { return false }
        let clip = scrollView.contentView
        let point = clip.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        guard clip.bounds.contains(point) else { return false }
        let y = clip.isFlipped ? point.y : clip.bounds.maxY - (point.y - clip.bounds.minY)
        let delta = Self.step(pointer: y, within: clip.bounds.minY...clip.bounds.maxY)
        guard delta != 0 else { return false }
        let direction: CGFloat = clip.isFlipped ? 1 : -1
        let origin = clip.bounds.origin
        let target = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: direction * delta)).origin
        guard abs(target.y - origin.y) > 0.1 else { return false }
        clip.scroll(to: target)
        scrollView.reflectScrolledClipView(clip)
        return true
    }
}

private struct StationOrderScrollAttachment: NSViewRepresentable {
    let autoscroll: StationOrderAutoscroll

    final class Attachment: NSView {
        weak var autoscroll: StationOrderAutoscroll?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let scroll = enclosingScrollView { autoscroll?.scrollView = scroll }
        }
    }

    func makeNSView(context: Context) -> Attachment {
        let view = Attachment()
        view.autoscroll = autoscroll
        return view
    }

    func updateNSView(_ view: Attachment, context: Context) {
        if let scroll = view.enclosingScrollView { autoscroll.scrollView = scroll }
    }
}
