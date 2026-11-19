import Foundation

enum QETRCTimeCompatibility {
    /// Completed UI input deliberately does not use Qt's permissive file parser.
    static func parseEditor(_ text: String, periodHours: Int) -> TrainTimeValue? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              parts[1].count == 2, parts.count == 2 || parts[2].count == 2,
              let hours = Int64(parts[0]), let minutes = Int64(parts[1]), minutes < 60,
              let seconds = parts.count == 3 ? Int64(parts[2]) : 0, seconds < 60,
              let clock = TrainTimeValue(hours: hours, minutes: minutes, seconds: seconds),
              clock.isValid(periodHours: periodHours) else { return nil }
        return clock
    }

    enum ParseResult: Equatable {
        case value(TrainTimeValue)
        case null
        case invalid

        var value: TrainTimeValue? {
            guard case .value(let time) = self else { return nil }
            return time
        }
    }

    /// ASCII subset of frozen TrainTime::fromString / qeutil::parseTrainTime.
    /// Unicode-digit equivalence is deliberately unresolved; reporting invalid
    /// prevents unsupported input from silently becoming midnight.
    static func parseASCII(_ text: String) -> ParseResult {
        var parts: [Int64] = [0, 0, 0]
        var section = 0
        for byte in text.utf8 {
            if byte == 58 { // ':'
                section += 1
                if section == 3 { break }
            } else if (48...57).contains(byte) {
                let (scaled, overflow) = parts[section].multipliedReportingOverflow(by: 10)
                guard !overflow else { return .invalid }
                let (value, digitOverflow) = scaled.addingReportingOverflow(Int64(byte - 48))
                guard !digitOverflow else { return .invalid }
                parts[section] = value
            } else if byte >= 128 {
                return .invalid
            }
        }
        guard section == 1 || section == 2 else { return .null }
        guard let time = TrainTimeValue(hours: parts[0], minutes: parts[1], seconds: parts[2]) else { return .invalid }
        return .value(time)
    }

    static func formatHMS(_ time: TrainTimeValue) -> String {
        guard let seconds = time.secondsSinceStart else { return "" }
        return String(format: "%lld:%02lld:%02lld", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }
}
