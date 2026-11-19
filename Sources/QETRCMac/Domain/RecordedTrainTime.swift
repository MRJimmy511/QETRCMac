import Foundation

/// A single clock plus import provenance. Invalid input is not an unknown clock.
/// Provenance is carried by the station snapshot, never looked up by row index.
struct RecordedTrainTime: Hashable, Codable, Sendable {
    enum Status: String, Codable { case known, unknown, invalid }
    enum Original: Hashable, Codable, Sendable {
        case missing
        case json(Data)
    }

    private let storage: TrainTimeValue
    let status: Status
    private let original: Original?
    var clock: TrainTimeValue? { status == .known ? storage : nil }
    var seconds: Int64? { clock?.secondsSinceStart }
    var isInvalid: Bool { status == .invalid }
    var hasNonstandardOriginal: Bool { status == .known && original != nil }

    init(_ value: TrainTimeValue) {
        storage = value
        status = value.secondsSinceStart == nil ? .unknown : .known
        original = nil
    }

    private init(status: Status, original: Original) {
        storage = .unknown
        self.status = status
        self.original = original
    }

    private init(clock: TrainTimeValue, original: Original) {
        storage = clock; status = .known; self.original = original
    }

    static func imported(_ value: Any?) -> Self {
        guard let value else { return .init(status: .unknown, original: .missing) }
        let bytes = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        let raw = Original.json(bytes ?? Data("null".utf8))
        if value is NSNull { return .init(status: .unknown, original: raw) }
        guard let text = value as? String else { return .init(status: .invalid, original: raw) }
        if text.isEmpty { return .init(status: .unknown, original: raw) }
        if case .value(let clock) = QETRCTimeCompatibility.parseASCII(text) {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            let conventional = (parts.count == 2 || parts.count == 3)
                && parts.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }
                && parts.dropFirst().allSatisfy { $0.count == 2 && (Int($0) ?? 60) < 60 }
            return conventional ? .init(clock) : .init(clock: clock, original: raw)
        }
        return .init(status: .invalid, original: raw)
    }

    /// nil means the original member was absent, not that it should become null.
    func jsonValue() -> Any? {
        if let original {
            switch original {
            case .missing: return nil
            case .json(let data): return try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            }
        }
        return displayText
    }

    var displayText: String {
        guard let seconds else { return "" }
        return String(format: "%02lld:%02lld:%02lld", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }
    var description: String {
        switch status { case .known: displayText; case .unknown: "未知"; case .invalid: "非法（原文保留）" }
    }

    /// Changing a completed clock clears only that clock's original field.
    func replacingClock(_ value: TrainTimeValue) -> Self {
        if clock == value { return self }
        return .init(value)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let clock = try container.decode(TrainTimeValue.self, forKey: .storage)
        let status = try container.decode(Status.self, forKey: .status)
        let original = try container.decodeIfPresent(Original.self, forKey: .original)
        guard (status == .known) == (clock.secondsSinceStart != nil),
              status != .invalid || original != nil else {
            throw DecodingError.dataCorruptedError(forKey: .status, in: container, debugDescription: "Inconsistent recorded clock")
        }
        if let original {
            let parsed: RecordedTrainTime
            switch original {
            case .missing: parsed = .imported(nil)
            case .json(let data):
                let json = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
                parsed = .imported(json)
            }
            guard parsed.status == status, parsed.storage == clock else {
                throw DecodingError.dataCorruptedError(forKey: .original, in: container, debugDescription: "Provenance disagrees with recorded clock")
            }
        }
        self.storage = clock; self.status = status; self.original = original
    }
}
