import Foundation

struct RoutingMileageRow: Identifiable, Hashable {
    let id = UUID()
    var train: String
    var distance: Double?
    var cumulative: Double?
}

enum RoutingMetrics {
    static func mileageRows(for routing: TrainRouting, trains: [Train], railways: [Railway]) -> [RoutingMileageRow] {
        var total = 0.0
        return routing.entries.map { entry in
            guard let train = trains.first(where: { $0.number == entry.trainNumber }), let distance = mileage(of: train, railways: railways) else {
                return RoutingMileageRow(train: entry.trainNumber, distance: nil, cumulative: nil)
            }
            total += distance
            return RoutingMileageRow(train: entry.trainNumber, distance: distance, cumulative: total)
        }
    }

    static func mileage(of train: Train, railways: [Railway]) -> Double? {
        guard train.stops.count > 1 else { return nil }
        var total = 0.0; var found = false
        for pair in zip(train.stops, train.stops.dropFirst()) {
            if let railway = railways.first(where: { rail in rail.stations.contains(where: { $0.name == pair.0.station }) && rail.stations.contains(where: { $0.name == pair.1.station }) }),
               let start = railway.stations.first(where: { $0.name == pair.0.station })?.kilometer,
               let end = railway.stations.first(where: { $0.name == pair.1.station })?.kilometer {
                total += abs(end - start); found = true
            }
        }
        return found ? total : nil
    }
}
