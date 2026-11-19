import Foundation

struct TimetableDifference: Identifiable, Hashable {
    enum Kind: String, Hashable { case added = "新增"; case removed = "缺失"; case changed = "变更" }
    let id = UUID()
    var train: String
    var kind: Kind
    var detail: String
}

enum DiagramComparison {
    /// Compares train identity and timetable content without relying on unstable
    /// UI identifiers, so it also works with files created by Windows qETRC.
    static func compare(current: DiagramDocument, reference: DiagramDocument) -> [TimetableDifference] {
        let currentByNumber = Dictionary(uniqueKeysWithValues: current.trains.map { ($0.number, $0) })
        let referenceByNumber = Dictionary(uniqueKeysWithValues: reference.trains.map { ($0.number, $0) })
        let currentNumbers = Set(currentByNumber.keys), referenceNumbers = Set(referenceByNumber.keys)
        var result: [TimetableDifference] = []
        for number in currentNumbers.subtracting(referenceNumbers).sorted() {
            result.append(TimetableDifference(train: number, kind: .added, detail: "仅存在于当前运行图。"))
        }
        for number in referenceNumbers.subtracting(currentNumbers).sorted() {
            result.append(TimetableDifference(train: number, kind: .removed, detail: "仅存在于对照运行图。"))
        }
        for number in currentNumbers.intersection(referenceNumbers).sorted() {
            guard let lhs = currentByNumber[number], let rhs = referenceByNumber[number] else { continue }
            if lhs.category != rhs.category || lhs.origin != rhs.origin || lhs.destination != rhs.destination {
                result.append(TimetableDifference(train: number, kind: .changed, detail: "类型或始发终到不同：当前 \(lhs.category) · \(lhs.origin)→\(lhs.destination)，对照 \(rhs.category) · \(rhs.origin)→\(rhs.destination)。"))
            }
            let maxCount = max(lhs.stops.count, rhs.stops.count)
            for index in 0..<maxCount {
                guard lhs.stops.indices.contains(index), rhs.stops.indices.contains(index) else {
                    result.append(TimetableDifference(train: number, kind: .changed, detail: "经停站数量不同：当前 \(lhs.stops.count) 站，对照 \(rhs.stops.count) 站。")); break
                }
                let left = lhs.stops[index], right = rhs.stops[index]
                if left != right {
                    result.append(TimetableDifference(train: number, kind: .changed, detail: "第 \(index + 1) 站不同：当前 \(left.station) \(left.arrivalTime.description)/\(left.departureTime.description)，对照 \(right.station) \(right.arrivalTime.description)/\(right.departureTime.description)。"))
                }
            }
        }
        return result
    }

    private static func clock(_ value: Int) -> String { String(format: "%02d:%02d", value / 60, value % 60) }
}
