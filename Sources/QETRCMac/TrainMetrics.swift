import Foundation

struct TrainIntervalMetric: Identifiable, Hashable {
    var id: String { "\(from)→\(to)" }
    var from: String
    var to: String
    var runtimeSeconds: Int64
    var runtime: Int { Int(runtimeSeconds / 60) }
    var distance: Double?
    var speed: Double? { guard let distance, runtimeSeconds > 0 else { return nil }; return distance / Double(runtimeSeconds) * 3_600 }
}

enum TrainMetrics {
    static func intervals(for train: Train, railways: [Railway], periodHours: Int = 24,
                          paths: [TrainPath] = [], maxPassedStations: Int = 3,
                          bindings: DocumentBindingResult? = nil) -> [TrainIntervalMetric] {
        let stops = DiagramAnalysis.normalised(train.stops, periodHours: periodHours)
        guard stops.count == train.stops.count else { return [] }
        let graph = bindings ?? DiagramAnalysis.bindingGraph(trains: [train], paths: paths, railways: railways, maximum: maxPassedStations)
        return zip(stops.indices, stops.indices.dropFirst()).map { firstIndex, lastIndex in
            let from = stops[firstIndex], to = stops[lastIndex]
            let candidates = (graph.trains[train.id]?.runs ?? []).compactMap { run -> Double? in
                guard let first = run.stops.first(where: { $0.timetableIndex == firstIndex }),
                      let last = run.stops.first(where: { $0.timetableIndex == lastIndex }),
                      let railway = railways.first(where: { $0.id == run.railwayID }),
                      railway.stations.indices.contains(first.stationIndex), railway.stations.indices.contains(last.stationIndex) else { return nil }
                let firstStation = railway.stations[first.stationIndex], lastStation = railway.stations[last.stationIndex]
                if run.direction == 1, let first = firstStation.counter, let last = lastStation.counter { return abs(last - first) }
                return abs(lastStation.kilometer - firstStation.kilometer)
            }
            // Multiple bindings can describe genuinely different legs. Do not
            // pick the first railway (even if two candidate distances coincide).
            let distance = candidates.count == 1 ? candidates[0] : nil
            return TrainIntervalMetric(from: from.station, to: to.station, runtimeSeconds: max(0, to.arrivalSeconds - from.departureSeconds), distance: distance)
        }
    }
}
