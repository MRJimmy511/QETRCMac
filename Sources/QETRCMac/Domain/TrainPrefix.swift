import Foundation

/// 2026 train-number guide. Apply to explicit type edits, never to file decoding.
/// A train's type is independent of its canonical number and path references.
enum TrainPrefix: String, CaseIterable {
    case X, G, T, K, D, C, S, Z, N, V, Y, B, DH, DJ
    case numeric = "无字头"

    var passenger: TrainPassenger {
        switch self {
        case .B, .DH, .DJ, .numeric: .freight
        default: .passenger
        }
    }

    var title: String {
        switch self {
        case .X: "新高速动车组（超 350 km/h，预留）"
        case .G: "350 km/h 动车组"
        case .T: "300 km/h 动车组"
        case .K: "200–250 km/h 动车组"
        case .D: "动力集中动车组"
        case .C: "城际旅客列车"
        case .S: "市郊（域）旅客列车"
        case .Z: "160 km/h 普速旅客列车"
        case .N: "140 km/h 普速旅客列车"
        case .V: "120 km/h 普速旅客列车"
        case .Y: "普速旅游列车"
        case .B: "货运班列"
        case .DH: "动车组快运列车"
        case .DJ: "动车组检测、确认列车"
        case .numeric: "普通货物或路用列车"
        }
    }

    var label: String { "\(rawValue) · \(title)" }
    var propertyTitle: String {
        switch self {
        case .DJ: "路用（非客运）"
        case .numeric: "非客运"
        default: passenger.title
        }
    }

    static func letters(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return value.uppercased()
    }

    static func newTrainType(for number: String) -> Self? {
        let value = number.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = value.prefix { $0.isASCII && $0.isLetter }
        guard let digit = value.dropFirst(prefix.count).first, digit.isASCII, digit.isNumber else { return nil }
        if prefix.isEmpty {
            let parts = value.split(separator: "/", omittingEmptySubsequences: false)
            return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } } ? .numeric : nil
        }
        return Self(rawValue: prefix.uppercased())
    }

    // A historical number alone cannot identify the edition of the numbering rules.
    static func suggestion(for number: String) -> Self? {
        guard let code = newTrainType(for: number), ![.X, .DJ, .numeric].contains(code) else { return nil }
        return code
    }
}

extension Train {
    /// Keep historical Qt classifications for named types and explicit overrides.
    var prefixPassenger: Bool? {
        guard let code = TrainPrefix(rawValue: category), passengerMode == code.passenger else { return nil }
        return code.passenger == .passenger
    }

    // Old automatic types still use the document's rules. Explicit letter types
    // (including custom codes and historical freight X) retain the saved flag.
    var letterPassengerOverride: Bool? {
        if let prefixPassenger { return prefixPassenger }
        guard TrainPrefix.letters(category) != nil || category == TrainPrefix.numeric.rawValue else { return nil }
        switch passengerMode {
        case .passenger: return true
        case .freight: return false
        default: return nil
        }
    }

    /// Retain the original category in old diagrams, even for T/K where
    /// the same number has a different meaning under the new convention.
    var legacyTypeLabel: String {
        guard let code = TrainPrefix.suggestion(for: number) else { return category }
        switch (code, category) {
        case (.G, "高速"), (.D, "动车"), (.D, "动车组"), (.C, "城际"), (.S, "市郊"),
             (.K, "快速"), (.T, "特快"), (.Z, "直达特快"), (.Z, "直达"),
             (.V, "普快"), (.V, "普客"), (.V, "快速"), (.Y, "旅游"), (.B, "班列"):
            return "\(code.rawValue) · \(category)"
        default: return category
        }
    }

    mutating func applyCategory(_ value: String) {
        category = value
        if let code = TrainPrefix(rawValue: value) { passenger = code.passenger.rawValue }
    }
}
