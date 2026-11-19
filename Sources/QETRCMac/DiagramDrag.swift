import Foundation
import AppKit

/// Pure gesture interpretation, shared by Canvas and regression tests. The
/// document operation remains in the existing revision-checked transaction.
enum DiagramDragModifiers {
    static func selection(point:DiagramScene.Point.Kind,flags:NSEvent.ModifierFlags)
        -> (point:DiagramScene.Point.Kind,scope:DiagramDragIntent.Scope) {
        var kind=point
        if kind == .pass {
            // Qt6.7.3's default Cocoa mapping swaps Command/Control. qETRC
            // reads Qt::ControlModifier, which is physical Command on macOS.
            if flags.contains(.command) && (!flags.contains(.shift) || flags.contains(.option)) {kind = .arrival}
            else if flags.contains(.option) {kind = .departure}
        }
        let scope:DiagramDragIntent.Scope=flags.contains(.shift)
            ? (flags.contains(.command) ? .backward : .forward) : .point
        return (kind,scope)
    }
}

struct DiagramDragIdentity: Equatable {
    let documentID: UUID
    let revision: DocumentRevision
}

struct DiagramDragIntent {
    enum Scope { case point, forward, backward, wholeTrain }
    let identity: DiagramDragIdentity
    let trainID: UUID
    let index: Int
    let point: DiagramScene.Point.Kind
    let scope: Scope
    let seconds: Int64
}

@MainActor extension DiagramWorkspace {
    var diagramDragIdentity: DiagramDragIdentity { .init(documentID:session.documentID,revision:session.revision) }

    /// Frozen TrainItem::doDrag + doDragSingle. All candidates are validated
    /// first, then committed as one existing snapshot transaction.
    func applyDiagramDrag(_ intent: DiagramDragIntent) {
        guard intent.identity == diagramDragIdentity, intent.seconds != 0,
              let ti=document.trains.firstIndex(where: { $0.id == intent.trainID }),
              document.trains[ti].stops.indices.contains(intent.index),
              TrainTimeCalculations.periodSeconds(document.options.periodHours) != nil else { return }
        let period=document.options.periodHours
        var candidate=document.trains[ti]
        for index in candidate.stops.indices {
            let atPoint=index == intent.index
            let earlier=index < intent.index, later=index > intent.index
            let whole=intent.scope == .wholeTrain
            let shiftArrival=whole || (intent.scope == .backward && earlier) || (intent.scope == .forward && later)
                || (atPoint && (intent.point != .departure || intent.scope == .backward))
            let shiftDeparture=whole || (intent.scope == .backward && earlier) || (intent.scope == .forward && later)
                || (atPoint && (intent.point != .arrival || intent.scope == .forward))
            if shiftArrival {
                guard let clock=candidate.stops[index].arrivalTime.clock,clock.isValid(periodHours:period),
                      let value=clock.shifted(bySeconds:intent.seconds,periodHours:period) else {
                    status="拖动未提交：到达时刻未知或无效";return
                }
                if value != clock { candidate.stops[index].arrivalTime = .init(value) }
            }
            if shiftDeparture {
                guard let clock=candidate.stops[index].departureTime.clock,clock.isValid(periodHours:period),
                      let value=clock.shifted(bySeconds:intent.seconds,periodHours:period) else {
                    status="拖动未提交：出发时刻未知或无效";return
                }
                if value != clock { candidate.stops[index].departureTime = .init(value) }
            }
        }
        guard candidate.stops != document.trains[ti].stops else { return }
        let committed=session.performTransaction(.init("拖动运行图时刻")) { document in
            document.trains[ti]=candidate;return .changed
        }
        if committed { selectedTrainID=intent.trainID;status="已调整 \(intent.seconds) 秒" }
    }
}
