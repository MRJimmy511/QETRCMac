import AppKit

/// Read-only times for the information panel. The ordinate ruler remains
/// independently responsible for the plot's vertical coordinates.
struct SidebarRuler: Identifiable {
    let id: UUID
    let title: String
    let name: String
    let seconds: [RailwayLeg: Int]
    struct Additions: Equatable { let start, stop: Int }
    var additions: [RailwayLeg:Additions] = [:]


    private struct Candidate {
        let fitted: Bool
        var down: Int?
        var up: Int?
    }

    // SmartRuler writes a pair of directional rulers per grade. A repeated
    // generation's "(2)" suffix is part of the identity, not part of direction.
    private static func candidates(_ rulers: [Ruler]) -> [Candidate] {
        var result: [Candidate] = []
        var pairs: [String: Int] = [:]
        for (i, ruler) in rulers.enumerated() {
            let fitted = ruler.name.hasPrefix("推定 · ") || ruler.name.hasPrefix("拟合 · ")
            guard fitted, let split = ruler.name.range(of: " · (上行|下行)(?=($| \\([0-9]+\\)$))", options: .regularExpression) else {
                result.append(.init(fitted: fitted, down: i, up: i))
                continue
            }
            let key = ruler.name.replacingCharacters(in: split, with: "")
            let down = ruler.name[split].hasSuffix("下行")
            if let j = pairs[key], (down ? result[j].down : result[j].up) == nil {
                if down { result[j].down = i } else { result[j].up = i }
            } else {
                pairs[key] = result.count
                result.append(.init(fitted: true, down: down ? i : nil, up: down ? nil : i))
            }
        }
        return result
    }

    static func stored(on railway: Railway) -> [SidebarRuler] {
        guard !railway.rulers.isEmpty else { return [] }
        let legs = RailwayLeg.chain(railway.stations, down: true) + RailwayLeg.chain(railway.stations, down: false)
        var result: [SidebarRuler] = []
        // Bucket by source to avoid scanning the full ruler for every leg.
        // Keep node order, opposite-direction fallback and fielded names.
        var sources: [String: Int] = [:]
        let nodes = railway.rulers.map { ruler in
            Dictionary(grouping: ruler.intervals) { node in
                if let cached = sources[node.from] { return cached }
                let index = TrainRailwayBinding.stationIndex(named: node.from, on: railway) ?? -1
                sources[node.from] = index
                return index
            }
        }
        for candidate in candidates(railway.rulers) {
            var times: [RailwayLeg: Int] = [:]
            var additions: [RailwayLeg:Additions] = [:]
            for leg in legs {
                guard let index = leg.isDown ? candidate.down : candidate.up else { continue }
                var ruler = railway.rulers[index]
                ruler.intervals = nodes[index][leg.from] ?? []
                if !leg.isDown && !ruler.different { ruler.intervals += nodes[index][leg.to] ?? [] }
                guard let node = AlgorithmRulerLookup.node(in: ruler, railway: railway, from: leg.from, to: leg.to),
                      node.runtime > 0, node.runtime <= Int32.max else { continue }
                times[leg] = node.runtime
                additions[leg] = .init(start:node.startAllowance,stop:node.stopAllowance)
            }
            guard !times.isEmpty, let index = candidate.down ?? candidate.up else { continue }
            let source = railway.rulers[index]
            let name = candidate.fitted ? source.name
                .replacingOccurrences(of: "^(推定|拟合) · ", with: "", options: .regularExpression)
                .replacingOccurrences(of: " · (上行|下行)(?=($| \\([0-9]+\\)$))", with: "", options: .regularExpression) : source.name
            result.append(.init(id: source.id, title: candidate.fitted ? "拟合标尺" : "排图标尺", name: name, seconds: times, additions:additions))
        }
        return result
    }

    static func ranked(_ values: [Self]) -> [Self] {
        values.sorted {
            if $0.seconds.count != $1.seconds.count { return $0.seconds.count > $1.seconds.count }
            return $0.seconds.values.reduce(0,+) < $1.seconds.values.reduce(0,+)
        }
    }
}

extension DiagramRenderer {
    var sidebarOptions: [UUID: [SidebarRuler]] {
        layoutMemo.value("sidebar-options") {
            var result: [UUID: [SidebarRuler]] = [:]
            for rail in railways {
                let stored = SidebarRuler.stored(on: rail)
                let options = studies[rail.id]?.rulers ?? stored
                if !options.isEmpty { result[rail.id] = SidebarRuler.ranked(options) }
            }
            return result
        }
    }

    var sidebarRulers: [UUID: SidebarRuler] {
        layoutMemo.value("sidebar-rulers") {
            var result: [UUID: SidebarRuler] = [:]
            for (id,options) in sidebarOptions {
                result[id] = options.first { $0.id == selectedRulers[id] } ?? options.first
            }
            return result
        }
    }

    private var tableRowGap: CGFloat {
        layoutMemo.value("table-row-gap") {
            ceil(max(DiagramTypography.measure("站",font:typography.station).height,
                     DiagramTypography.measure("0",font:DiagramAuxiliaryColumns.numericFont(typography.station)).height)) + 2
        }
    }

    func minimumTableSpan(_ rail: Railway) -> CGFloat {
        layoutMemo.value("table-span-\(rail.id)") {
            let count = rail.stations.filter(isStationDisplayed).count
            let extra = max(0, CGFloat(margins.firstRowAppend) - tableRowGap / 2)
            return max(0, CGFloat(count - 1) * tableRowGap - 2 * extra)
        }
    }

    struct StationLabelPosition {
        var y: CGFloat
    }

    /// Separate crowded labels, never the actual station coordinates. Both
    /// direction columns and their dividers use the same label positions.
    func stationLabels(_ rail: Railway) -> [Int: StationLabelPosition] {
        layoutMemo.value("station-labels-\(rail.id)") {
            guard let coordinates = stationCoordinates[rail.id], let bounds = railwayYRange(for: rail) else { return [:] }
            let rows = rail.stations.indices.compactMap { i -> (index: Int, y: CGFloat)? in
                guard isStationDisplayed(rail.stations[i]), let y = coordinates[i], y.isFinite else { return nil }
                return (i, y)
            }.sorted { ($0.y, $0.index) < ($1.y, $1.index) }
            let gap = tableRowGap
            var result: [Int: StationLabelPosition] = [:]
            // Pool overlapping rows around their original centre.
            var blocks: [(first: Int, count: Int, centre: CGFloat)] = []
            for (i,row) in rows.enumerated() {
                var block = (first: i, count: 1, centre: row.y - CGFloat(i) * gap)
                while let last = blocks.last, last.centre > block.centre {
                    blocks.removeLast()
                    let count = block.count + last.count
                    block = (last.first, count, (block.centre * CGFloat(block.count) + last.centre * CGFloat(last.count)) / CGFloat(count))
                }
                blocks.append(block)
            }
            let extra = max(0, CGFloat(margins.firstRowAppend) - gap / 2)
            let lower = bounds.lowerBound - extra
            let upper = max(bounds.upperBound,bounds.lowerBound + minimumTableSpan(rail)) + extra - CGFloat(rows.count - 1) * gap
            for block in blocks {
                let base = max(lower, min(upper, block.centre))
                for i in block.first..<(block.first + block.count) {
                    let j = rows[i].index
                    result[j] = .init(y: base + CGFloat(i) * gap)
                }
            }
            return result
        }
    }
}
