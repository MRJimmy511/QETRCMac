import Foundation

/// Derived view of frozen Railway::addRuler/findGeneralInterval/copyDownToUp.
/// Does not rewrite JSON nodes: later entries overwrite the same directed node;
/// old `different=false` unconditionally copies down data to symmetric up nodes.
/// An asymmetric up interval keeps its own data, exactly as inverseInterval().
enum AlgorithmRulerLookup {
    static func node(in ruler: Ruler, railway: Railway, from: Int, to: Int) -> RulerInterval? {
        guard railway.stations.indices.contains(from), railway.stations.indices.contains(to), from != to else { return nil }
        let direction = from < to ? 1 : 2
        func adjacent(_ a: Int, _ b: Int, mask: Int) -> Bool {
            guard (railway.stations[a].direction ?? 3) & mask != 0,
                  (railway.stations[b].direction ?? 3) & mask != 0 else { return false }
            return !railway.stations.indices.contains(where: { $0 > min(a, b) && $0 < max(a, b) && (railway.stations[$0].direction ?? 3) & mask != 0 })
        }
        guard adjacent(from, to, mask: direction) else { return nil }
        let copyDown = !ruler.different && from > to && adjacent(to, from, mask: 1)
        let a = copyDown ? to : from, b = copyDown ? from : to
        func name(_ literal: String) -> (String, String) {
            let parts = literal.components(separatedBy: "::")
            return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
        }
        return ruler.intervals.last(where: { node in
            guard let source = TrainRailwayBinding.stationIndex(named: node.from, on: railway) else { return false }
            var neighbors: [Int] = []
            if (railway.stations[source].direction ?? 3) & 1 != 0,
               let down = railway.stations.indices.first(where: { $0 > source && (railway.stations[$0].direction ?? 3) & 1 != 0 }) { neighbors.append(down) }
            if (railway.stations[source].direction ?? 3) & 2 != 0,
               let up = railway.stations.indices.last(where: { $0 < source && (railway.stations[$0].direction ?? 3) & 2 != 0 }) { neighbors.append(up) }
            // findGeneralInterval checks only the source's directed neighbors:
            // exact down/up first, then equalOrContains down/up. A distant exact
            // destination does not steal a fielded alias of a bare neighbor.
            let target = name(node.to)
            let resolved = neighbors.first(where: { name(railway.stations[$0].name) == target }) ?? neighbors.first(where: {
                let neighbor = name(railway.stations[$0].name)
                return neighbor.0 == target.0 && (neighbor.1 == target.1 || neighbor.1.isEmpty)
            })
            return source == a && resolved == b
        })
    }
}
