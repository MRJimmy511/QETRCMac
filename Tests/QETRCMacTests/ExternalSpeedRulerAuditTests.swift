import Foundation
import Testing
@testable import QETRCMac

/// Opt-in native import/fit audit; no external input is bundled or modified.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_EXTERNAL_TRC"] != nil))
func auditExternalTRCSpeedRuler() throws {
    let env = ProcessInfo.processInfo.environment
    let url = URL(fileURLWithPath: try #require(env["QETRC_EXTERNAL_TRC"]))
    let data = try Data(contentsOf: url)
    let document = try TRCExchange.decode(data,fallbackName:"外部审计")
    let session = DocumentSession(document:document)
    let rail = document.railway
    let selected = Set(document.trains.map(\.id))
    let study = SpeedRulerStudy.prepare(session:session,railwayID:rail.id,selected:selected)
    print("EXTERNAL_TRCAUDIT stations=\(rail.stations.count) trains=\(selected.count) fitted=\(study.rulers.count)")
    for ruler in study.rulers {
        for down in [true,false] {
            let edges = RailwayLeg.chain(rail.stations,down:down)
            let covered = edges.filter { ruler.seconds[$0] != nil }
            if covered.isEmpty { continue }
            print("PROFILE \(ruler.name) \(down ? "下" : "上") coverage=\(covered.count)/\(edges.count) allowance=\(study.paintAllowances[ruler.id]?[down]?.description ?? "—")")
            for edge in edges where ruler.seconds[edge] == nil {
                print("  缺段 \(rail.stations[edge.from].name)→\(rail.stations[edge.to].name)")
            }
            if let station=env["QETRC_AUDIT_STATION"] {
                for edge in edges where rail.stations[edge.from].name == station || rail.stations[edge.to].name == station {
                    let value = ruler.seconds[edge].map(String.init) ?? "—"
                    print("  \(rail.stations[edge.from].name)→\(rail.stations[edge.to].name) \(value)秒")
                }
            }
        }
    }
    let bases = Set(document.railways.flatMap { $0.stations.map { $0.name.components(separatedBy:"::")[0] } })
    let graph = session.bindingResult
    if let station=env["QETRC_AUDIT_STATION"] {
        for down in [true,false] {
            let eligible = Set(RailwayLeg.chain(rail.stations,down:down).filter {
                rail.stations[$0.from].name == station || rail.stations[$0.to].name == station
            })
            var observations = [RailwayLeg:(accept:Int,reject:Int)]()
            for train in document.trains {
                guard let binding = graph.trains[train.id] else { continue }
                for run in binding.runs where run.railwayID == rail.id && run.direction == (down ? 0:1) {
                    for (a,b) in zip(run.stops,run.stops.dropFirst()) {
                        let edge = RailwayLeg(from:a.stationIndex,to:b.stationIndex)
                        guard eligible.contains(edge) else { continue }
                        let ok = SmartRulerDraft.measuredAdjacent(train,a,b,binding:binding,knownStationBases:bases,period:document.options.periodHours) &&
                            train.stops[a.timetableIndex].note != "推定" && train.stops[b.timetableIndex].note != "推定" &&
                            SmartRulerDraft.observation(train,a,b,run,document.options.periodHours) != nil
                        if ok { observations[edge, default:(0,0)].accept += 1 }
                        else { observations[edge, default:(0,0)].reject += 1 }
                    }
                }
            }
            for edge in eligible.sorted(by:{$0.from<$1.from}) {
                let row=observations[edge] ?? (0,0)
                print("OBS \(rail.stations[edge.from].name)→\(rail.stations[edge.to].name) accept=\(row.accept) reject=\(row.reject)")
            }
        }
    }
    #expect(!study.rulers.isEmpty)
    #expect(!session.isDirty)
    #expect(try Data(contentsOf:url) == data)
}
