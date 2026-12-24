import Foundation
import CoreGraphics

/// Derived results owned by one immutable renderer input. Recursive locking
/// allows scene -> ordinate dependencies, and keeps concurrent export reads safe.
final class DiagramLayoutMemo: @unchecked Sendable {
    private let lock=NSRecursiveLock()
    private var values:[String:Any]=[:]
    private var counts:[String:Int]=[:]
    func value<T>(_ key:String,build:()->T) -> T {
        lock.lock();defer { lock.unlock() }
        if let result=values[key] as? T { return result }
        let result=build();values[key]=result;counts[key,default:0]+=1
        return result
    }
    var entryCount:Int {lock.lock();defer{lock.unlock()};return values.count}
    func buildCount(_ key:String) -> Int { lock.lock();defer {lock.unlock()};return counts[key,default:0] }
}

struct DiagramLayoutIdentity: Equatable {
    let sessionID:UUID
    let documentID:UUID
    let revision:DocumentRevision
    let pageID:UUID
    let trainIDs:[UUID]
    let selectedTrainID:UUID?
    var additionalSelectedTrainIDs: Set<UUID> = []
    var axisX:CGFloat=1
    var axisY:CGFloat=1
    var collapsed=false
    var studies: [UUID:UUID] = [:]
    var sidebarChoices: [UUID:UUID] = [:]
}

/// A window retains exactly one input revision. No document or undo state is
/// stored; a replacement releases the old derived graph rather than accumulating revisions.
@MainActor final class DiagramWindowSceneStore {
    private var identity:DiagramLayoutIdentity?
    private var memo=DiagramLayoutMemo()
    func cache(for key:DiagramLayoutIdentity) -> DiagramLayoutMemo {
        if identity != key { identity=key;memo=DiagramLayoutMemo() }
        return memo
    }
}

/// Conservative uniform buckets. Huge rectangles use the overflow list;
/// neither insertion nor query can iterate unbounded coordinate ranges.
struct DiagramSpatialIndex {
    private let cell:CGFloat=128
    private var buckets:[Int64:Set<UUID>]=[:]
    private var overflow=Set<UUID>()
    init(rectangles:[(UUID,CGRect)]) {
        for (id,rect) in rectangles {
            guard let keys=keys(rect) else {overflow.insert(id);continue}
            for key in keys { buckets[key,default:[]].insert(id) }
        }
    }
    func candidates(in rect:CGRect) -> Set<UUID> {
        guard let keys=keys(rect) else { return buckets.values.reduce(overflow) {$0.union($1)} }
        return keys.reduce(overflow) { $0.union(buckets[$1] ?? []) }
    }
    private func keys(_ rect:CGRect) -> [Int64]? {
        guard !rect.isNull,[rect.minX,rect.minY,rect.maxX,rect.maxY].allSatisfy({$0.isFinite && abs($0)<1_000_000}) else{return nil}
        let x0=Int(floor(rect.minX/cell)),x1=Int(floor(rect.maxX/cell))
        let y0=Int(floor(rect.minY/cell)),y1=Int(floor(rect.maxY/cell))
        guard x1>=x0,y1>=y0,(x1-x0+1)*(y1-y0+1)<=4096 else{return nil}
        return (x0...x1).flatMap { x in (y0...y1).map { y in (Int64(x)<<32) ^ Int64(UInt32(bitPattern:Int32(y))) } }
    }
}

extension DiagramScene.Stroke {
    var bounds:CGRect { CGRect(x:min(from.x,to.x),y:min(from.y,to.y),width:abs(to.x-from.x),height:abs(to.y-from.y)).insetBy(dx:-0.001,dy:-0.001) }
}

extension DiagramRenderer {
    func hitCandidates(in rect:CGRect) -> Set<UUID> {
        let scene=makeScene()
        let index:DiagramSpatialIndex=layoutMemo.value("spatial") {
            var rectangles=scene.strokes.map {($0.trainID,$0.bounds)}
            rectangles += scene.points.map {($0.trainID,CGRect(x:$0.position.x-3,y:$0.position.y-3,width:6,height:6))}
            let annotation=annotations(in:scene)
            for label in annotation.labels {
                rectangles.append((label.trainID,label.frame))
                for leader in label.leaders {
                    for (a,b) in zip(leader,leader.dropFirst()) {
                        rectangles.append((label.trainID,CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y)).insetBy(dx:-1,dy:-1)))
                    }
                }
            }
            for connection in connectionGeometry(in:scene,annotations:annotation) {
                for line in connection.polylines {for (a,b) in zip(line,line.dropFirst()) {
                    rectangles.append((connection.trainID,CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y)).insetBy(dx:-1,dy:-1)))
                }}
            }
            return DiagramSpatialIndex(rectangles:rectangles)
        }
        let clearance=layoutMemo.value("hit-clearance") {
            max(8,trains.map {max(effectiveLineWidth(for:$0),0)*CGFloat(validWidth)/2+3}.max() ?? 8)
        }
        return index.candidates(in:rect.insetBy(dx:-clearance,dy:-clearance))
    }
}
