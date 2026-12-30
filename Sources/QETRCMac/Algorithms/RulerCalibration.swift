import Foundation

/// Thresholds are in seconds, except for counts and the relative validation gain.
/// A custom list overrides the standard on the interval it specifies.
struct RulerCalibration {
    static let initial = [5,10,15,20,25,30,45,60,75,90]
    static let standard = initial + Array(stride(from:120,through:300,by:30))
    static let editorDefault = standard.map(String.init).joined(separator:",")
    var candidates = standard
    var tolerance = 30
    var cutoff = 60
    var maximumClasses = 5
    var folds = 5
    var relativeGain = 0.05
    var minimumGain = 1.0
    var minimumSupport = 2
    var minimumCommon = 3
    var independentChanges = 2
    var blockSize = 4
    var manualGrid: AllowanceGrid?
    var fixedStart: Int?
    var fixedStop: Int?

    var fixedPair: SpeedRulerFit.Allowance { .init(start:fixedStart,stop:fixedStop) }

    static func parse(_ text: String) -> [Int]? {
        let fields = text.split { ",，、;；".contains($0) || $0.isWhitespace }
        let values = fields.compactMap { Int($0) }
        guard !values.isEmpty, values.count == fields.count,
              values.allSatisfy({ $0 > 0 && $0 <= Int32.max }) else { return nil }
        return Set(values).sorted()
    }

    func quantize(_ estimate: Double) -> Int? {
        guard estimate.isFinite, estimate > 0, estimate <= Double(Int32.max) else { return nil }
        if let manualGrid {
            let value = manualGrid.seconds(estimate)
            return value > 0 ? value : nil
        }
        guard let first = candidates.first, let last = candidates.last, estimate >= Double(first)/2 else { return nil }
        if estimate > Double(last), candidates == Self.standard {
            let value = Int((estimate / 30).rounded()) * 30
            return value <= Int32.max ? value : nil
        }
        return candidates.min { a,b in
            let delta = abs(Double(a)-estimate) - abs(Double(b)-estimate)
            return abs(delta) < 1e-7 ? a > b : delta < 0
        }
    }
}

extension SpeedRulerFit {
    /// Repeated exact through observations take priority over occasional margins.
    static func typical(_ values: [Int]) -> Int {
        let frequencies = Dictionary(grouping:values,by:{ $0 }).mapValues(\.count)
        let peak = frequencies.values.max() ?? 0
        let modes = frequencies.filter { $0.value == peak }.keys
        if peak >= 2, modes.count == 1, let mode = modes.first { return mode }
        return median(values)
    }

    // Two separated, equally supported modes supply no central reference.
    // In particular do not manufacture an allowance from their midpoint.
    static func directReference(_ times: [Int], cutoff: Int) -> Int? {
        guard !times.isEmpty else { return nil }
        if times.count.isMultiple(of: 2) {
            let sorted = times.sorted(), i = times.count / 2
            if sorted[i]-sorted[i-1] > cutoff { return nil }
        }
        return typical(times)
    }

    /// Rank after differencing against actual throughs on the same directed leg.
    /// Zero is diagnostic only. A single column [1,1] cannot identify either term.
    struct Estimate {
        var pair: Allowance
        var startEvidence: [Int]
        var stopEvidence: [Int]
        var boundary: Bool
    }

    static func estimatePair(_ data: Series, controls: Profile, policy: RulerCalibration) -> Estimate {
        var contrasts = [Int:[Int]]()
        for (i,s) in data {
            guard let base = controls[i], s.start || s.stop else { continue }
            let code = (s.start ? 1 : 0) + (s.stop ? 2 : 0)
            contrasts[code,default:[]].append(s.seconds-base)
        }
        for (code,values) in contrasts {
            let centre = median(values)
            let usable = values.filter { abs($0-centre) <= policy.cutoff }
            contrasts[code] = usable.isEmpty ? nil : usable
        }
        let y = contrasts.mapValues(median)
        var start = policy.fixedStart ?? y[1], stop = policy.fixedStop ?? y[2]
        if let total = y[3] {
            if let a = start, (policy.fixedStart != nil || policy.quantize(Double(a)) != nil), stop == nil { stop = total-a }
            else if let b = stop, (policy.fixedStop != nil || policy.quantize(Double(b)) != nil), start == nil { start = total-b }
            // When both direct contrasts exist the joint observation is a
            // residual check, not a reason to change two direct estimates.
        }
        func fitted(_ v: Int?) -> Int? {
            guard let v, let value = policy.quantize(Double(v)), abs(value-v) <= policy.cutoff else { return nil }
            return value
        }
        let a = policy.fixedStart ?? fitted(start), b = policy.fixedStop ?? fitted(stop)
        func support(_ key: Int, subtract other: Int?) -> [Int] {
            var values = contrasts[key] ?? []
            if let other { values += (contrasts[3] ?? []).map { $0-other } }
            return values
        }
        return Estimate(pair:.init(start:a,stop:b),
                        startEvidence:support(1,subtract:b),stopEvidence:support(2,subtract:a),
                        boundary:[policy.fixedStart == nil ? start : nil,policy.fixedStop == nil ? stop : nil].contains { value in value.map { $0 <= 0 } ?? false })
    }
}
