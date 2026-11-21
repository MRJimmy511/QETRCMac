import Foundation
import CoreGraphics

/// Immutable, derived visible geometry. No document, history, or binding owns
/// mutable state here. Every stroke is also the hit-test primitive.
struct DiagramScene {
    let identity=UUID()
    private let memo=DiagramLayoutMemo()
    struct Stroke: Equatable {
        enum Kind { case running, dwell }
        let trainID: UUID
        let runIndex: Int
        let fromIndex: Int
        let toIndex: Int
        let kind: Kind
        let from: CGPoint
        let to: CGPoint
    }
    struct Point: Equatable {
        enum Kind { case arrival, departure, pass }
        let trainID: UUID
        let runIndex: Int
        let index: Int
        let kind: Kind
        let position: CGPoint
    }
    struct Boundary: Equatable {
        let trainID: UUID
        let runIndex: Int
        let isLeft: Bool
        let position: CGPoint
    }
    let size: CGSize
    let plotRange: ClosedRange<CGFloat>
    let strokes: [Stroke]
    let points: [Point]
    let boundaries: [Boundary]
    let diagnostics: [String]

    /// Array storage estimate only; dictionary, CGPath and allocator overhead
    /// are measured separately with process Instruments/RSS.
    var geometryStorageEstimate:Int {strokes.count*MemoryLayout<Stroke>.stride+points.count*MemoryLayout<Point>.stride+boundaries.count*MemoryLayout<Boundary>.stride}

    /// Frozen QEMultiLinePath::lineTo intentionally starts a new subpath for
    /// each subsequent leg, even at shared endpoints. Retain those Moves;
    /// merging adjacent legs would change Qt's dash phase and square caps.
    func trainPath(trainID:UUID,runIndex:Int) -> CGPath {
        memo.value("path-\(trainID)-\(runIndex)") {
            let path=CGMutablePath()
            for stroke in strokesByTrain[trainID] ?? [] where stroke.runIndex == runIndex {
                path.move(to:stroke.from);path.addLine(to:stroke.to)
            }
            return path.copy()!
        }
    }
    var strokesByTrain:[UUID:[Stroke]] {memo.value("strokes") {Dictionary(grouping:strokes,by:\.trainID)}}
    var pointsByTrain:[UUID:[Point]] {memo.value("points") {Dictionary(grouping:points,by:\.trainID)}}

    /// Clip one forward-time leg (including its wrapped copy) to the page.
    /// Equivalent geometric intersections to frozen TrainItem getIn/OutGraph.
    static func clippedLeg(from a: CGPoint, to b: CGPoint, left: CGFloat,
                           width: CGFloat, periodWidth: CGFloat) -> [(CGPoint, CGPoint)] {
        guard [a.x,a.y,b.x,b.y,left,width,periodWidth].allSatisfy(\.isFinite),
              width >= 0, periodWidth > 0 else { return [] }
        var end = b
        if end.x < a.x { end.x += periodWidth }
        var result: [(CGPoint,CGPoint)] = []
        // Values are page-relative and within one clock period. At most one
        // wrapped copy is required; there is no unbounded period expansion.
        for shift in [CGFloat.zero, -periodWidth] {
            let startX = a.x + shift, endX = end.x + shift
            guard endX >= left, startX <= left + width else { continue }
            let lo = max(startX,left), hi = min(endX,left+width)
            guard lo <= hi else { continue }
            if endX == startX {
                if a.y != end.y { result.append((.init(x:lo,y:a.y),.init(x:hi,y:end.y))) }
            } else {
                let dy = end.y-a.y, dx = endX-startX
                let p = CGPoint(x:lo,y:a.y+(lo-startX)/dx*dy)
                let q = CGPoint(x:hi,y:a.y+(hi-startX)/dx*dy)
                if p != q { result.append((p,q)) }
            }
        }
        return result
    }
}
