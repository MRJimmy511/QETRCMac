import Foundation

/// Whole-document diagnostics. A conflict is counted per train pair and open
/// railway interval, independently of screen clipping, search and visibility.
struct RunningLineReport: Sendable {
    enum Kind: String, Sendable {
        case same = "同向交叉", opposite = "对向交叉", unknown = "对向交叉（待核）"
    }
    struct Detail: Identifiable, Sendable {
        let id: Int
        let kind: Kind
        let railway, from, to: String
        let firstID, secondID: UUID
        let first, second: String
        let seconds: Int64
        let interpolated: Bool
        let isOverlap: Bool
    }
    struct BufferDetail:Identifiable,Sendable {
        let id:Int
        let railway,from,to:String
        let firstID,secondID:UUID
        let first,second:String
        let gapSeconds:Double
        let firstLeft,firstRight,secondLeft,secondRight:Double
        let clearanceSeconds:Int64
        let trackingSeconds:Int64
        var opposing:Bool = false
        var alarm:Bool {gapSeconds < Double(clearanceSeconds)}
    }
    var bufferViolations=0,bufferAlarms=0
    var bufferDetails=[BufferDetail]()
    var validPeriod = true
    var sameDirection = 0, opposing = 0, coincident = 0, uncertain = 0
    var skipped = 0, unbound = 0, evaluated = 0
    var count: Int { sameDirection + opposing }
    var details = [Detail]()
    var pending = [Detail]()
    static let detailLimit = 2000
}

extension DiagramAnalysis {
    static func runningLineConflicts(in document: DiagramDocument, bindings: DocumentBindingResult? = nil,focusing trainID:UUID?=nil) -> RunningLineReport {
        RunningLineInput(document, bindings: bindings ?? TrainRailwayBinding.bind(document: document)).analyze(focusing:trainID)
    }
}

/// Capture value projections only. Neither a Session nor a drawing view is
/// accessed by the worker. Indices are valid only inside this revision.
struct RunningLineInput: Sendable {
    private struct Line: Sendable {
        let name: String
        let names: [String]
        let tracks: [Int?]
        let directions: [Int]
        let y: [Double?]
        let clearance:Int64
        let tracking:Int64
    }
    private struct Service: Sendable {
        let id: UUID
        let name: String
        let stops: [TimetableStop]
        let runs: [BoundTrainRun]
    }
    private struct Edge: Hashable {
        let railway: Int
        let left, right: Int
    }
    private struct Movement: Hashable {
        let train: Int
        let down: Bool
        // Times at the two spatial ends in railway order, including for up trains.
        let left, right: Double
        let estimated: Bool
        var begin: Double { min(left,right) }
        var end: Double { max(left,right) }
        func advanced(_ offset: Double) -> Self {
            .init(train:train,down:down,left:left+offset,right:right+offset,estimated:estimated)
        }
    }
    private let hours: Int
    private let lines: [Line]
    private let lineIndices: [UUID:Int]
    private let services: [Service]

    init(_ document: DiagramDocument, bindings: DocumentBindingResult) {
        hours = document.options.periodHours
        lines = document.railways.map { rail in
            Line(name:rail.name, names:rail.stations.map(\.name), tracks:rail.stations.map(\.previousTrackCount),
                 directions:rail.stations.map { $0.direction ?? 3 },
                 y:DiagramOrdinateGeometry.layout(on:rail).coefficients,
                 clearance:(rail.headwayRules ?? .legacyDiagnostic).stationClearanceSeconds,
                 tracking:(rail.headwayRules ?? .legacyDiagnostic).trackingSeconds)
        }
        lineIndices = Dictionary(document.railways.enumerated().map { ($1.id,$0) }, uniquingKeysWith: { a,_ in a })
        let names = Dictionary(grouping:document.trains,by:\.number)
        services = document.trains.enumerated().map { index,train in
            let label = names[train.number]?.count == 1 ? train.number : "\(train.number) [\(index+1)]"
            let binding = bindings.trains[train.id]
            return Service(id:train.id,name:label,stops:train.stops,
                           runs:binding?.mode == .ambiguous ? [] : binding?.runs ?? [])
        }
    }

    func analyze(focusing trainID:UUID?=nil,focusingIDs:Set<UUID>?=nil) -> RunningLineReport {
        var report = RunningLineReport()
        guard let period = TrainTimeCalculations.periodSeconds(hours), period <= (1 << 53) else {
            report.validPeriod = false
            return report
        }
        var sections = [Edge:Set<Movement>]()
        for (index,train) in services.enumerated() {
            if Task.isCancelled { return report }
            if train.runs.isEmpty && train.stops.count > 1 { report.unbound += 1 }
            for run in train.runs {
                guard let railway = lineIndices[run.railwayID], run.direction == 0 || run.direction == 1 else {
                    report.skipped += 1
                    continue
                }
                let line = lines[railway], down = run.direction == 0
                for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                    let i = a.stationIndex, j = b.stationIndex
                    guard line.names.indices.contains(i), line.names.indices.contains(j),
                          down ? i < j : i > j,
                          train.stops.indices.contains(a.timetableIndex), train.stops.indices.contains(b.timetableIndex),
                          let dep = train.stops[a.timetableIndex].departureTime.clock,
                          let arr = train.stops[b.timetableIndex].arrivalTime.clock,
                          let t = dep.secondsSinceStart,
                          let dt = dep.forwardWithinPeriod(to:arr,periodHours:hours)?.seconds else {
                        report.skipped += 1
                        continue
                    }
                    // Split an express segment at intermediate station ordinates
                    // just as the rendered straight leg passes them. No invented stops.
                    let lo = min(i,j), hi = max(i,j), mask = down ? 1 : 2
                    let start = Double(t), duration = Double(dt)
                    var prev = lo
                    var atPrev = down ? start : start+duration
                    for k in (lo+1)...hi where k == hi || line.directions[k] & mask != 0 {
                        let next: Double
                        if k == hi {
                            next = down ? start+duration : start
                        } else {
                            guard let y0 = line.y[i], let y1 = line.y[j], let y = line.y[k],
                                  y0 != y1, y.isFinite, y0.isFinite, y1.isFinite else {
                                report.skipped += 1
                                break
                            }
                            let fraction = (y-y0)/(y1-y0)
                            guard fraction > 0 && fraction < 1 else { report.skipped += 1; break }
                            next = start + fraction*duration
                        }
                        guard down ? next >= atPrev : next <= atPrev else { report.skipped += 1; break }
                        let offset = min(atPrev,next) >= Double(period) ? Double(period) : 0
                        let edge = Edge(railway:railway,left:prev,right:k)
                        sections[edge, default: []].insert(Movement(train:index,down:down,left:atPrev-offset,
                            right:next-offset,estimated:prev != lo || k != hi))
                        prev = k
                        atPrev = next
                    }
                }
            }
        }
        for key in sections.keys.sorted(by: { ($0.railway,$0.left,$0.right) < ($1.railway,$1.left,$1.right) }) {
            if Task.isCancelled { return report }
            guard let set = sections[key] else { continue }
            report.evaluated += set.count
            if set.count < 2 { continue }
            // Sweep only simultaneous occupations. A second pass of early
            // movements catches midnight without duplicating ordinary pairs.
            let p = Double(period)
            var moves = set.sorted { ($0.begin,$0.train,$0.end,$0.down ? 0 : 1) < ($1.begin,$1.train,$1.end,$1.down ? 0 : 1) }
            let gap=Double(max(lines[key.railway].tracking,lines[key.railway].clearance))
            let last = moves.map(\.end).max() ?? 0
            if last+gap >= p {
                let early = moves.prefix { $0.begin <= last+gap-p }.map { $0.advanced(p) }
                moves.append(contentsOf:early)
            }
            var active = [Movement]()
            for current in moves {
                if Task.isCancelled { return report }
                active.removeAll { $0.end + gap < current.begin }
                for previous in active where previous.train != current.train {
                    if let trainID,services[previous.train].id != trainID && services[current.train].id != trainID {continue}
                    if let focusingIDs, !focusingIDs.contains(services[previous.train].id) && !focusingIDs.contains(services[current.train].id) {continue}
                    compare(previous,current,edge:key,period:period,report:&report)
                }
                if current.begin < p { active.append(current) }
            }
        }
        return report
    }

    private func compare(_ a: Movement, _ b: Movement, edge: Edge, period: Int64,
                         report: inout RunningLineReport) {
        let line = lines[edge.railway]
        let opposite = a.down != b.down
        // As in RailInterval::isSingleRail only symmetric directional intervals
        // can share a track. Both directions have the same edge key here.
        let tracks = line.tracks[edge.right]
        if let tracks, tracks >= 3 || (tracks == 2 && opposite) { return }
        let u = a.left-b.left, v = a.right-b.right
        let epsilon = 1e-7
        // At a common ordinate the horizontal separation of two straight
        // runs is affine. Its minimum is at an endpoint, unless the sign
        // changes (intersection), in which case it is zero. Midnight copies
        // are generated by the sweep. Separate dual-track opposing traffic
        // has already been excluded above.
        if !opposite || tracks == 1 {
            let closest = (u == 0 || v == 0 || (u<0) != (v<0)) ? 0:min(abs(u),abs(v))
            let required=opposite ? line.clearance:line.tracking
            if closest < Double(required)-epsilon {
                report.bufferViolations += 1
                if closest < Double(line.clearance)-epsilon {report.bufferAlarms += 1}
                if report.bufferDetails.count<RunningLineReport.detailLimit {
                    let first=services[a.train],second=services[b.train]
                    report.bufferDetails.append(.init(id:report.bufferViolations,railway:line.name,from:line.names[edge.left],to:line.names[edge.right],firstID:first.id,secondID:second.id,first:first.name,second:second.name,gapSeconds:closest,firstLeft:a.left,firstRight:a.right,secondLeft:b.left,secondRight:b.right,clearanceSeconds:line.clearance,trackingSeconds:required,opposing:opposite))
                }
            }
        }
        let overlap = abs(u) <= epsilon && abs(v) <= epsilon
        guard overlap || (u < -epsilon && v > epsilon) || (u > epsilon && v < -epsilon) else { return }
        let kind: RunningLineReport.Kind
        if opposite && tracks == nil {
            kind = .unknown; report.uncertain += 1
        } else if opposite {
            kind = .opposite; report.opposing += 1
        } else {
            kind = .same; report.sameDirection += 1
        }
        let pending = kind == .unknown
        if overlap && !pending { report.coincident += 1 }
        guard (pending ? report.pending.count : report.details.count) < RunningLineReport.detailLimit else { return }
        let fraction = overlap ? 0.5 : u/(u-v)
        let time = a.left + fraction*(a.right-a.left)
        let first = services[a.train], second = services[b.train]
        let item = RunningLineReport.Detail(id:report.count+report.uncertain,kind:kind,railway:line.name,
            from:line.names[edge.left],to:line.names[edge.right],firstID:first.id,secondID:second.id,
            first:first.name,second:second.name,seconds:Int64(time.rounded()) % period,
            interpolated:a.estimated || b.estimated, isOverlap: overlap)
        if pending { report.pending.append(item) } else { report.details.append(item) }
    }
}
