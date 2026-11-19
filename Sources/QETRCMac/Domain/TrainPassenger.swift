import Foundation

/// Matches upstream TrainPassenger::False / Auto / True, not a three-way
/// freight/passenger/mixed classification.
enum TrainPassenger: Int, CaseIterable, Sendable {
    case freight = 0
    case automatic = 1
    case passenger = 2

    var title: String {
        switch self {
        case .freight: return "货运"
        case .automatic: return "自动（按列车类型）"
        case .passenger: return "客运"
        }
    }
}
