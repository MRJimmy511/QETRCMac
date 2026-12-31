import Foundation

/// Planning/diagnostic thresholds, not certified signal-system limits.
struct RailwayHeadwayRules: Equatable {
    let trackingSeconds:Int64
    let stationClearanceSeconds:Int64
    static let highDensityMetro=Self(trackingSeconds:90,stationClearanceSeconds:30)
    static let legacyDiagnostic=Self(trackingSeconds:180,stationClearanceSeconds:120)
    var valid:Bool { (1...3600).contains(trackingSeconds) && (1...3600).contains(stationClearanceSeconds) && stationClearanceSeconds <= trackingSeconds }

    func minimum(_ first:GreedyEventAxis.Event,_ last:GreedyEventAxis.Event,single:Bool)->Int64? {
        guard first.direction==last.direction else{return single ? stationClearanceSeconds:nil}
        // Common arrival-side or departure-side events represent tracking;
        // different sides represent station clearance. A pass uses both sides.
        return first.position & last.position != 0 ? trackingSeconds:stationClearanceSeconds
    }
}
extension Railway {
    var headwayRules:RailwayHeadwayRules? {
        get {
            guard let raw=preservedPayload["qetrcmac_headway_rules"] as? [String:Any],
                  let tracking=(raw["tracking_seconds"] as? NSNumber)?.int64Value,
                  let clearance=(raw["station_clearance_seconds"] as? NSNumber)?.int64Value else{return nil}
            let rule=RailwayHeadwayRules(trackingSeconds:tracking,stationClearanceSeconds:clearance)
            return rule.valid ? rule:nil
        }
        set {
            if let rule=newValue,rule.valid {
                preservedPayload["qetrcmac_headway_rules"]=["tracking_seconds":rule.trackingSeconds,"station_clearance_seconds":rule.stationClearanceSeconds]
            } else {preservedPayload.removeValue(forKey:"qetrcmac_headway_rules")}
        }
    }
}

extension DiagramAnalysis {
    /// When the current railway has a configured rule, compare station events
    /// with the same rule as the greedy engine. Keep track direction separate.
    /// A direction's departure/through headway is also the entry headway of
    /// its next interval. Opposing double-track events do not conflict.
    static func configuredHeadwayConflicts(in document:DiagramDocument,railway:Railway,focusing trainID:UUID?=nil,bindings:DocumentBindingResult?=nil)->[Conflict]? {
        let rule=railway.headwayRules ?? .legacyDiagnostic
        guard let axis=GreedyEventAxis.build(document:document,railway:railway,excluding:nil,defaultGap:rule.trackingSeconds,constraints:[:],headwayRules:rule,bindings:bindings) else{return nil}
        return configuredHeadwayConflicts(axis:axis,railway:railway,focusing:trainID)
    }

    static func configuredHeadwayConflicts(axis:GreedyEventAxis,railway:Railway,focusing trainID:UUID?=nil)->[Conflict] {
        let rule=railway.headwayRules ?? .legacyDiagnostic
        var result:[Conflict]=[]
        let bound=max(rule.trackingSeconds,rule.stationClearanceSeconds)
        for i in railway.stations.indices {
            let events=axis.events[i] ?? []
            guard events.count>1 else{continue}
            // Same-direction warnings always apply; opposing movements on
            // separate tracks must not be confused with tracking.
            let name=railway.stations[i].name
            for j in events.indices {
                let first=events[j]
                for off in 1..<events.count {
                    let k=(j+off)%events.count,last=events[k]
                    let difference=axis.gap(first.time,last.time)
                    if difference>=bound {break}
                    if k<j && difference==0 {continue}
                    guard first.line != last.line, first.direction==last.direction,
                          let a=axis.lineTrains[first.line],let b=axis.lineTrains[last.line],a.id != b.id,
                          let requested=rule.minimum(first,last,single:false) else{continue}
                    if let trainID,a.id != trainID && b.id != trainID {continue}
                    let tracking=first.position & last.position != 0
                    let diagnosticLimit=requested
                    guard difference<diagnosticLimit else{continue}
                    result.append(Conflict(kind:tracking ? .interval:.station,location:name,firstTrain:a.name,secondTrain:b.name,
                                           gapSeconds:difference,requiredGapSeconds:diagnosticLimit,firstTrainID:a.id,secondTrainID:b.id))
                }
            }
        }
        return result.sorted{$0.gapSeconds<$1.gapSeconds}
    }
}
