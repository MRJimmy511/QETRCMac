import Foundation

/// Frozen GreedyPainter's event-driven strategy, implemented with a heap-backed continuation stack. Mutable state here
/// is calculation scratch space only; callers commit a complete candidate in
/// one existing document transaction.
final class GreedyPaintEngine {
    struct StationConfig {
        var stopSeconds: Int64 = 0
        var fixed = false
        var track = ""
        var adjustSeconds: Int64 = 0
    }
    struct Request {
        var railway: Railway
        var ruler: Ruler
        var direction: Int
        var start: Int
        var end: Int
        var anchor: Int
        var anchorTime: TrainTimeValue
        var localStarting = false
        var localTerminal = false
        var anchorAsArrival = false
        var stations: [Int: StationConfig] = [:]
        // Official CR gap-group UI default, not correlationRange's 180s floor.
        var gapSeconds: Int64 = 360
        var gapConstraints: [Int: Int64] = [:]
        var headwayRules: RailwayHeadwayRules? = nil
        var maxBackoffs = 3
        var maxIterations: Int? = nil
        var useForbids = true
        // Keep the frozen Qt probe path reproducible; production automatic
        // planning opts into the normalized fixed-resource policy.
        var normalizedForbids = false
    }
    enum Status { case complete, partial, noSpace, unsafeInput }
    struct Output {
        var status: Status
        var stops: [TimetableStop]
        var backoffs: Int
        var iterations: Int
    }
    private enum Report { case ok, noSpace, requireStop, fixed(Int64) }
    private struct Row { var station: Int; var stop: TimetableStop }
    private enum Failure: Error { case backoff, invalid }
    private struct LoopState: Hashable {
        var time: Int64; var delay: Int64; var tryStop: Bool; var backoffs: Int
    }
    private let request: Request
    private let axis: GreedyEventAxis
    private let sequence: [Int]
    private let normalizedWindows:ForbidPolicy.Index?
    private var rows: [Row] = []
    private var backoffs = 0, iterations = 0
    private var hours: Int

    init?(document: DiagramDocument, request: Request, excluding trainID: UUID? = nil) {
        guard request.direction == 0 || request.direction == 1,
              request.anchorTime.isValid(periodHours: document.options.periodHours),
              request.maxBackoffs >= 0, request.maxIterations.map({ $0 > 0 }) ?? true, request.gapSeconds >= 0,
              request.gapConstraints.values.allSatisfy({ $0 >= 0 && $0 <= Int64(Int32.max / 5) }),
              request.gapSeconds <= Int64(Int32.max / 5),
              let axis = GreedyEventAxis.build(document: document, railway: request.railway, excluding: trainID,
                                               defaultGap: request.gapSeconds, constraints: request.gapConstraints, headwayRules: request.headwayRules) else { return nil }
        let mask = request.direction == 0 ? 1 : 2
        let stations = request.railway.stations.indices.filter { (request.railway.stations[$0].direction ?? 3) & mask != 0 }
        let sequence = request.direction == 0 ? stations : stations.reversed()
        guard let start = sequence.firstIndex(of: request.start), let anchor = sequence.firstIndex(of: request.anchor),
              let end = sequence.firstIndex(of: request.end), start <= anchor, anchor <= end,
              sequence.count <= 1_000,
              request.stations.allSatisfy({ request.railway.stations.indices.contains($0.key) && $0.value.stopSeconds >= 0 && $0.value.stopSeconds < axis.period && $0.value.adjustSeconds > -axis.period && $0.value.adjustSeconds < axis.period }),
              request.ruler.intervals.allSatisfy({ $0.runtime >= 0 && Int64($0.runtime) < axis.period && $0.startAllowance >= 0 && Int64($0.startAllowance) < axis.period && $0.stopAllowance >= 0 && Int64($0.stopAllowance) < axis.period && Int64($0.runtime) + Int64($0.startAllowance) + Int64($0.stopAllowance) < axis.period }),
              request.railway.forbids.allSatisfy({ $0.start >= 0 && $0.end >= 0 && Int64($0.start) < axis.period / 60 && Int64($0.end) < axis.period / 60 }) else { return nil }
        let windows=request.normalizedForbids && request.useForbids ? ForbidPolicy.index(on:request.railway,period:axis.period):nil
        if request.normalizedForbids && request.useForbids && windows==nil {return nil}
        self.normalizedWindows=windows
        self.request = request; self.axis = axis; self.sequence = sequence; hours = document.options.periodHours
    }

    func paint() -> Output {
        let r = request, anchorTime = r.anchorTime.secondsSinceStart!
        let config = r.stations[r.anchor] ?? .init()
        let arrival = r.anchorAsArrival ? anchorTime : axis.shifted(anchorTime, -config.stopSeconds)
        let departure = r.anchorAsArrival ? axis.shifted(anchorTime, config.stopSeconds) : anchorTime
        var stopped = arrival != departure
        var forward: Report = .noSpace, backward: Report = .noSpace
        do {
            for _ in 0..<2 {
                let business = stopped || (r.anchor == r.start && r.localStarting) || (r.anchor == r.end && r.localTerminal)
                rows = [try row(station: r.anchor, arrival: arrival, departure: departure, business: business)]
                forward = try calculate(r.anchor, time: anchorTime, stopped: (r.anchor == r.start && r.localStarting) || stopped, forward: true)
                stopped = stopped || rows.first(where: { $0.station == r.anchor })?.stop.hasStop == true
                backward = try calculate(r.anchor, time: arrival, stopped: (r.anchor == r.end && r.localTerminal) || stopped, forward: false)
                if case .requireStop = backward, !stopped { stopped = true }
                else { break }
            }
            guard case .ok = forward, case .ok = backward, !rows.isEmpty else { return output(.noSpace) }
            if r.localStarting, rows.first?.station == r.start {
                rows[0].stop.arrivalTime = rows[0].stop.departureTime; rows[0].stop.business = true
            }
            if r.localTerminal, rows.last?.station == r.end {
                rows[rows.count - 1].stop.departureTime = rows.last!.stop.arrivalTime; rows[rows.count - 1].stop.business = true
            }
            // Official painter returns OK for a missing ruler node. Report the
            // actual partial result explicitly; never turn it into a full save.
            return output(rows.first?.station == r.start && rows.last?.station == r.end ? .complete : .partial)
        } catch Failure.backoff { return output(.noSpace) }
        catch { return output(.unsafeInput) }
    }
    private func output(_ status: Status) -> Output { .init(status: status, stops: rows.map(\.stop), backoffs: backoffs, iterations: iterations) }
    private func row(station: Int, arrival: Int64, departure: Int64, business: Bool = false) throws -> Row {
        guard let a = TrainTimeValue(secondsSinceStart: arrival), let d = TrainTimeValue(secondsSinceStart: departure) else { throw Failure.invalid }
        return .init(station: station, stop: .init(station: request.railway.stations[station].name, arrivalTime: .init(a), departureTime: .init(d), business: business, track: request.stations[station]?.track ?? ""))
    }
    private func pop(_ station: Int, forward: Bool) { if station != request.anchor && !rows.isEmpty { if forward { rows.removeLast() } else { rows.removeFirst() } } }
    private func append(_ station: Int, time: Int64, forward: Bool) throws {
        let row = try row(station: station, arrival: time, departure: time)
        if forward { rows.append(row) } else { rows.insert(row, at: 0) }
    }
    private func setTime(_ time: Int64, forward: Bool) throws {
        guard !rows.isEmpty, let clock = TrainTimeValue(secondsSinceStart: time) else { throw Failure.invalid }
        if forward { rows[rows.count - 1].stop.departureTime = .init(clock) }
        else { rows[0].stop.arrivalTime = .init(clock) }
    }
    private func node(_ from: Int, _ to: Int) -> RulerInterval? {
        AlgorithmRulerLookup.node(in: request.ruler, railway: request.railway, from: from, to: to)
    }
    private func single(_ from: Int, _ to: Int) -> Bool {
        let a = min(from, to), b = max(from, to), opposite = request.direction == 0 ? 2 : 1
        return (request.railway.stations[a].direction ?? 3) == 3 && (request.railway.stations[b].direction ?? 3) == 3 &&
            !request.railway.stations.indices.contains(where: { $0 > a && $0 < b && (request.railway.stations[$0].direction ?? 3) & opposite != 0 }) &&
            request.railway.stations[b].prevSingle == true
    }
    /// Literal frozen qeutil::timeRangeIntersectedExcl, including its known
    /// period_hours (not seconds) adjustment. A separate safety audit below
    /// refuses unsafe cross-cycle candidates; it is not an equivalence claim.
    private func officialIntersection(_ a: Int64, _ b: Int64, _ c: Int64, _ d: Int64) -> Bool {
        var a = a, b = b, c = c, d = d
        let first = b < a, second = d < c
        if first { b += Int64(hours) }; if second { d += Int64(hours) }
        let result = max(a, c) < min(b, d)
        if result || first == second { return result }
        if first { c += axis.period; d += axis.period } else { a += axis.period; b += axis.period }
        return max(a, c) < min(b, d)
    }
    private enum ResumePhase { case afterPass, afterStop }
    private struct CalculationFrame {
        let station: Int
        let initial: Int64
        let stopped: Bool
        var started = false
        var time: Int64 = 0
        var delay: Int64 = 0
        var tryStop = false
        var visited = Set<LoopState>()
        var resume: ResumePhase? = nil
    }
    private enum CalculationStep { case done(Report), descend(CalculationFrame) }

    // Each frame retains exactly the local variables the original recursion
    // retained. Success propagates immediately; pass/stop failure resumes
    // the corresponding caller continuation. No per-station call-stack growth.
    private func calculate(_ station: Int, time initial: Int64, stopped: Bool, forward: Bool) throws -> Report {
        let sign:Int64=forward ? 1:-1
        var stack=[CalculationFrame(station:station,initial:initial,stopped:stopped)]
        var returned:Report?
        while true {
            if Task.isCancelled {throw Failure.invalid}
            if let result=returned {
                if case .ok=result {return .ok}
                guard var parent=stack.popLast(),let phase=parent.resume else{return result}
                parent.resume=nil
                switch phase {
                case .afterPass:
                    parent.tryStop=true
                    stack.append(parent);returned=nil
                case .afterStop:
                    if case .fixed(let hint)=result {
                        if (request.stations[parent.station] ?? .init()).fixed {
                            pop(parent.station,forward:forward)
                        } else {
                            parent.delay+=hint
                            parent.time=axis.shifted(parent.time,sign*hint)
                            parent.tryStop=false
                            stack.append(parent);returned=nil
                        }
                    } else {pop(parent.station,forward:forward)}
                }
                continue
            }
            guard var current=stack.popLast() else {throw Failure.invalid}
            switch try step(&current,forward:forward) {
            case .done(let report):returned=report
            case .descend(let child):
                stack.append(current);stack.append(child)
            }
        }
    }

    private func step(_ frame:inout CalculationFrame,forward:Bool) throws -> CalculationStep {
        let station=frame.station,initial=frame.initial,stopped=frame.stopped
        let r=request,sign:Int64=forward ? 1:-1
        let config=r.stations[station] ?? .init()
        let currentIndex=forward ? rows.count-1:0
        guard rows.indices.contains(currentIndex),let position=sequence.firstIndex(of:station) else {throw Failure.invalid}
        var time=frame.started ? frame.time:initial
        if !frame.started,stopped && (station != r.anchor || (forward && r.anchorAsArrival)) && config.stopSeconds != 0 {
            time=axis.shifted(time,sign*config.stopSeconds);rows[currentIndex].stop.business=true
        }
        let nextPosition = position + (forward ? 1 : -1)
        if !sequence.indices.contains(nextPosition) || station == (forward ? r.end : r.start) {
            try setTime(time, forward: forward); return .done(.ok)
        }
        let next = sequence[nextPosition], nc = r.stations[next] ?? .init()
        let from = forward ? station : next, to = forward ? next : station
        guard let node = node(from, to), node.runtime != 0 || node.startAllowance != 0 || node.stopAllowance != 0 else { return .done(.ok) }
        let isSingle = single(from, to), former = r.direction == 0 ? 1 : 2, latter = r.direction == 0 ? 2 : 1
        let nextStop = nc.stopSeconds != 0 || (next == (forward ? r.end : r.start) && (forward ? r.localTerminal : r.localStarting))
        let currentAllowance = Int64(forward ? node.startAllowance : node.stopAllowance)
        let nextAllowance = Int64(forward ? node.stopAllowance : node.startAllowance)
        var delay=frame.started ? frame.delay:(forward ? axis.gap(initial,time):axis.gap(time,initial))
        var tryStop=frame.tryStop
        var visited=frame.visited
        frame.started=true
        func event(_ clock: Int64, _ position: Int, _ attachment: Bool) -> GreedyEventAxis.Event { .init(line: -1, time: clock, direction: r.direction, position: position, append: attachment) }
        func advance(_ target: Int64) {
            delay += forward ? axis.gap(time, target) : axis.gap(target, time); time = target
        }
        func fixed(_ target: Int64) -> Report {
            pop(station, forward: forward)
            return .fixed(forward ? axis.gap(time, target) : axis.gap(target, time))
        }
        while true {
            if Task.isCancelled {throw Failure.invalid}
            guard visited.insert(.init(time: time, delay: delay, tryStop: tryStop, backoffs: backoffs)).inserted else { throw Failure.invalid }
            if let cap = r.maxIterations, iterations >= cap { throw Failure.backoff }
            iterations += 1
            if delay >= axis.period {
                pop(station, forward: forward); backoffs += 1
                if backoffs > r.maxBackoffs { throw Failure.backoff }; return .done(.noSpace)
            }
            let current = event(time, forward ? latter : former, stopped)
            if let conflict = axis.conflict(station: station, event: current, single: isSingle) {
                if !stopped && (!forward || station != r.anchor) { pop(station, forward: forward); return .done(.requireStop) }
                let toward = forward ? axis.before(time, conflict.time) : axis.before(conflict.time, time)
                let limit = forward ? axis.minimum(conflict, current, single: isSingle) : axis.minimum(current, conflict, single: isSingle)
                guard let limit else { throw Failure.invalid }
                let trial = toward ? conflict.time : axis.shifted(conflict.time, sign * limit)
                if config.fixed { return .done(fixed(trial)) }; advance(trial); tryStop = false; continue
            }
            var seconds = Int64(node.runtime) + ((stopped || delay != 0) ? currentAllowance : 0) + ((nextStop || tryStop) ? nextAllowance : 0)
            seconds += forward ? nc.adjustSeconds : config.adjustSeconds
            guard seconds >= 0 && seconds < axis.period else { throw Failure.invalid }
            var nextTime = axis.shifted(time, sign * seconds)
            var hasForbid = false
            if let windows=normalizedWindows {
                for window in windows.windows(from:from,to:to) {
                    guard let movement=window.matchingShift(departure:forward ? time:nextTime,arrival:forward ? nextTime:time,period:axis.period,forward:forward) else{continue}
                    if abs(movement)>=axis.period {throw Failure.backoff}
                    if !stopped && (!forward || station != r.anchor) { pop(station, forward: forward); return .done(.requireStop) }
                    let trial=axis.shifted(time,movement)
                    if config.fixed {return .done(fixed(trial))}
                    advance(trial);tryStop=false;hasForbid=true;break
                }
            } else if r.useForbids {
                for window in r.railway.forbids where window.from == r.railway.stations[from].name && window.to == r.railway.stations[to].name {
                    let begin = Int64(window.start) * 60, end = Int64(window.end) * 60
                    if officialIntersection(begin, end, forward ? time : nextTime, forward ? nextTime : time) {
                        if !stopped && (!forward || station != r.anchor) { pop(station, forward: forward); return .done(.requireStop) }
                        let trial = forward ? end : begin
                        if config.fixed { return .done(fixed(trial)) }; advance(trial); tryStop = false; hasForbid = true; break
                    }
                }
            }
            if hasForbid { continue }
            let conflict = axis.interval(from: from, to: to, direction: r.direction, start: forward ? time : nextTime,
                seconds: seconds, single: isSingle, backward: !forward)
            switch conflict {
            case .none: break
            default:
                if !stopped && (!forward || station != r.anchor) { pop(station, forward: forward); return .done(.requireStop) }
                let trial: Int64
                switch conflict {
                case .left(let other): trial = axis.shifted(other.time, -sign * seconds)
                case .right(let other): trial = other.time
                case .cover: trial = axis.shifted(time, sign)
                case .none: throw Failure.invalid
                }
                if config.fixed { return .done(fixed(trial)) }; advance(trial); tryStop = false; continue
            }
            try setTime(time, forward: forward)
            nextTime = axis.shifted(time, sign * seconds)
            var nextEvent = event(nextTime, forward ? former : latter, false)
            let passConflict = axis.conflict(station: next, event: nextEvent, single: isSingle)
            if !tryStop && !nextStop && passConflict == nil {
                try append(next, time: nextTime, forward: forward)
                frame.time=time;frame.delay=delay;frame.tryStop=tryStop;frame.visited=visited;frame.resume = .afterPass
                return .descend(CalculationFrame(station:next,initial:nextTime,stopped:false))
            }
            if !tryStop { tryStop = true; continue }
            nextEvent.append = true; tryStop = false
            if let conflict = axis.conflict(station: next, event: nextEvent, single: isSingle) {
                if !stopped && station != r.anchor { pop(station, forward: forward); return .done(.requireStop) }
                seconds -= nextAllowance
                let toward = forward ? axis.before(nextTime, conflict.time) : axis.before(conflict.time, nextTime)
                let limit = forward ? axis.minimum(conflict, nextEvent, single: isSingle) : axis.minimum(nextEvent, conflict, single: isSingle)
                guard let limit else { throw Failure.invalid }
                let nextTrial = toward ? conflict.time : axis.shifted(conflict.time, sign * limit)
                let trial = axis.shifted(nextTrial, -sign * seconds)
                if config.fixed { return .done(fixed(trial)) }; advance(trial)
            } else {
                try append(next, time: nextTime, forward: forward)
                frame.time=time;frame.delay=delay;frame.tryStop=tryStop;frame.visited=visited;frame.resume = .afterStop
                return .descend(CalculationFrame(station:next,initial:nextTime,stopped:true))
            }
        }
    }
}
