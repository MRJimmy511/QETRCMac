import Foundation

extension SpeedRulerFit {
    struct Reference {
        let direct: Profile
        let profile: Profile
        let varying: Set<Int>
        let allowance: Allowance
    }

    /// Difference stop patterns *within* each leg, eliminating its unknown
    /// intercept. Pool repeated contrasts, not the raw runtimes across legs.
    /// Codes 1/2/3/4 measure start, stop, sum and (stop - start).
    static func jointReference(_ rows: [Series], policy p: RulerCalibration) -> Reference {
        var legs = [Int:[Int:[Int]]]()
        for data in rows {
            for (i,o) in data {
                let key = (o.start ? 1 : 0) + (o.stop ? 2 : 0)
                legs[i,default:[:]][key,default:[]].append(o.seconds)
            }
        }
        var contrasts = [Int:[Int]]()
        var profile = Profile()
        for (i,patterns) in legs {
            let y = patterns.compactMapValues { directReference($0,cutoff:p.cutoff) }
            profile[i] = y[0]
            // A leg gets at most one vote per contrast, even with four patterns.
            func difference(_ a: Int, _ b: Int) -> Int? {
                guard let lhs = y[a], let rhs = y[b] else { return nil }
                return lhs - rhs
            }
            let groups = [[difference(1,0),difference(3,2)], [difference(2,0),difference(3,1)],
                          [difference(3,0)], [difference(2,1)]]
            for (index,group) in groups.enumerated() {
                if let d = directReference(group.compactMap { $0 },cutoff:p.cutoff) {
                    contrasts[index+1,default:[]].append(d)
                }
            }
        }

        // Robust centres of the independent equations form the normal
        // equations for a two-column fit. One collinear contrast has rank one
        // and identifies neither component unless it is an axis itself.
        var moments = SmartRulerFit.Moments()
        for (code,x,z) in [(1,1.0,0.0),(2,0.0,1.0),(3,1.0,1.0),(4,-1.0,1.0)] {
            guard let values = contrasts[code], values.count >= p.independentChanges else { continue }
            let centre = median(values)
            let usable = values.filter { abs($0-centre) <= p.cutoff }
            guard usable.count >= p.independentChanges, usable.count*2 > values.count,
                  let y = directReference(usable,cutoff:p.cutoff) else { continue }
            let w = Double(usable.count)
            moments.xx += w*x*x
            moments.xz += w*x*z
            moments.zz += w*z*z
            moments.xy += w*x*Double(y)
            moments.zy += w*z*Double(y)
        }
        func discrete(_ v: Double) -> Int? {
            guard let n = p.quantize(v), abs(Double(n)-v) <= Double(p.cutoff) else { return nil }
            return n
        }
        let pair: Allowance
        if let start = p.fixedStart {
            let stop = p.fixedStop ?? (moments.zz > 0 ? discrete((moments.zy - moments.xz*Double(start))/moments.zz) : nil)
            pair = Allowance(start:start,stop:stop)
        } else if let stop = p.fixedStop {
            let start = moments.xx > 0 ? discrete((moments.xy - moments.xz*Double(stop))/moments.xx) : nil
            pair = Allowance(start:start,stop:stop)
        } else if let fit = moments.solve() {
            pair = Allowance(start:discrete(fit.x),stop:discrete(fit.y))
        } else {
            pair = Allowance(start:moments.zz == 0 && moments.xx > 0 ? discrete(moments.xy/moments.xx) : nil,
                             stop:moments.xx == 0 && moments.zz > 0 ? discrete(moments.zy/moments.zz) : nil)
        }
        let direct = profile
        var varying = Set<Int>()
        if pair.known {
            var corrected = [Int:[Int]]()
            for row in rows {
                for (i,o) in row where legs[i]?[0] == nil {
                    if let y = pair.pure(o) { corrected[i,default:[]].append(y) }
                }
            }
            for (i,ys) in corrected where ys.count >= p.minimumSupport {
                guard let centre = directReference(ys,cutoff:p.cutoff),
                      ys.filter({ abs($0-centre) <= p.cutoff }).count >= p.minimumSupport else { continue }
                profile[i] = centre
                if (legs[i]?.count ?? 0) > 1 { varying.insert(i) }
            }
        }
        return Reference(direct:direct,profile:profile,varying:varying,allowance:pair)
    }

    /// A service-specific correction requires repeated support. In particular
    /// one anomalous stop cannot alter the predictions of the entire service.
    static func adjusted(_ estimate: Estimate, typical: Allowance, policy p: RulerCalibration) -> Allowance {
        func component(_ value: Int?, _ evidence: [Int], _ base: Int?) -> Int? {
            guard let value else { return base }
            guard p.manualGrid == nil else { return value }
            let votes = evidence.filter { y in
                abs(y-value) <= p.cutoff && (base.map { abs(y-value) < abs(y-$0) } ?? true)
            }
            return votes.count >= p.independentChanges && votes.count*2 > evidence.count ? value : base
        }
        return .init(start:p.fixedStart ?? component(estimate.pair.start,estimate.startEvidence,typical.start),
                     stop:p.fixedStop ?? component(estimate.pair.stop,estimate.stopEvidence,typical.stop))
    }
}
