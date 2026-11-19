import Foundation

enum RoutingTextParser {
    /// Parses the common `G1 → G2, D3` notation used in dispatch worksheets.
    /// Unknown train names remain in the routing as virtual entries, matching
    /// qETRC's data model instead of silently discarding them.
    static func parse(_ text: String, knownTrainNumbers: Set<String>) -> [RoutingEntry] {
        let normalized = text
            .replacingOccurrences(of: "→", with: " ")
            .replacingOccurrences(of: "->", with: " ")
            .replacingOccurrences(of: "，", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: ";", with: " ")
        let names = normalized.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
        return names.enumerated().map { offset, name in
            RoutingEntry(trainNumber: name, link: offset + 1 < names.count, virtual: !knownTrainNumbers.contains(name))
        }
    }
}
