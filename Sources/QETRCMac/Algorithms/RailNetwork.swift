import Foundation

struct NetworkRoute: Hashable {
    var stations: [String]
    var distance: Double
    var railways: [String]
}

enum RailNetwork {
    static func shortestRoute(from start: String, to end: String, railways: [Railway]) -> NetworkRoute? {
        guard start != end else { return NetworkRoute(stations: [start], distance: 0, railways: []) }
        var adjacency: [String: [(station: String, distance: Double, railway: String)]] = [:]
        for railway in railways {
            for pair in zip(railway.stations, railway.stations.dropFirst()) {
                let distance = max(0.001, abs(pair.1.kilometer - pair.0.kilometer))
                adjacency[pair.0.name, default: []].append((pair.1.name, distance, railway.name))
                adjacency[pair.1.name, default: []].append((pair.0.name, distance, railway.name))
            }
        }
        var distance: [String: Double] = [start: 0]
        var predecessor: [String: (station: String, railway: String)] = [:]
        var queue = Set(adjacency.keys); queue.insert(start); queue.insert(end)
        while let current = queue.min(by: { (distance[$0] ?? .infinity) < (distance[$1] ?? .infinity) }), distance[current] != nil {
            queue.remove(current)
            if current == end { break }
            for edge in adjacency[current] ?? [] {
                let candidate = (distance[current] ?? .infinity) + edge.distance
                if candidate < (distance[edge.station] ?? .infinity) {
                    distance[edge.station] = candidate
                    predecessor[edge.station] = (current, edge.railway)
                }
            }
        }
        guard let total = distance[end] else { return nil }
        var stations = [end]
        var usedRailways: [String] = []
        var cursor = end
        while cursor != start, let previous = predecessor[cursor] {
            stations.append(previous.station); usedRailways.append(previous.railway); cursor = previous.station
        }
        guard cursor == start else { return nil }
        return NetworkRoute(stations: stations.reversed(), distance: total, railways: usedRailways.reversed())
    }
}
