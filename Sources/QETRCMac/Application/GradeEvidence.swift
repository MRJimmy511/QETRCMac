import Foundation

/// Review hints only. A time ratio cannot establish a vehicle or speed class.
struct GradeEvidence: Identifiable {
    let trainID: UUID
    let down: Bool
    let number: String
    let edges: Int
    let ratio: Double
    var slower: Bool { ratio > 1 }
    var id: String { trainID.uuidString + (down ? "D" : "U") }

    static func candidates(_ rows: [SmartRulerDraft.Row]) -> [Self] {
        struct Key: Hashable { let id: UUID; let down: Bool; let grade: String }
        struct Edge: Hashable { let from: String; let to: String }
        var ratios = [Key: [Edge: Double]]()
        var numbers = [UUID: String]()
        for row in rows where row.valid && row.include {
            let t = row.interval
            for sample in row.observations {
                guard let id = sample.trainID else { continue }
                let corrected = sample.seconds - (sample.start ? t.startAllowance : 0) - (sample.stop ? t.stopAllowance : 0)
                guard corrected > 0 else { continue }
                let key = Key(id:id, down:row.down, grade:row.grade)
                ratios[key, default: [:]][Edge(from:t.from,to:t.to)] = Double(corrected) / Double(t.runtime)
                numbers[id] = sample.number
            }
        }
        func median(_ v: [Double]) -> Double { (v[(v.count-1)/2] + v[v.count/2]) / 2 }
        var result = [Self]()
        for (key, values) in ratios where values.count >= 4 {
            let v = values.values.sorted()
            // Removing one extreme gives the two bounds for all leave-one-out medians.
            guard median(Array(v.dropLast())) > 1.10 || median(Array(v.dropFirst())) < 0.90 else { continue }
            result.append(Self(trainID:key.id, down:key.down, number:numbers[key.id] ?? "", edges:v.count, ratio:median(v)))
        }
        return result.sorted { abs($0.ratio - 1) > abs($1.ratio - 1) }
    }
}
