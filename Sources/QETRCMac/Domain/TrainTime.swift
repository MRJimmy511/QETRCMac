import Foundation

/// A recorded qETRC train clock. The sole authoritative payload is an integer
/// number of seconds; unknown is distinct from real midnight (zero).
struct TrainTimeValue: Hashable, Codable, Sendable {
    private let rawSeconds: Int64?
    static let unknown = TrainTimeValue(rawSeconds: nil)

    private init(rawSeconds: Int64?) { self.rawSeconds = rawSeconds }

    /// qETRC TrainTime uses a signed 32-bit integer. Negative results belong to
    /// intervals or expanded calculations, never to a recorded clock.
    init?(secondsSinceStart: Int64) {
        guard (0...Int64(Int32.max)).contains(secondsSinceStart) else { return nil }
        self.init(rawSeconds: secondsSinceStart)
    }

    /// Component construction deliberately allows minute/second carry, as the
    /// frozen TrainTime::setHMS does. UI validation is a separate concern.
    init?(hours: Int64, minutes: Int64, seconds: Int64 = 0) {
        guard hours >= 0, minutes >= 0, seconds >= 0 else { return nil }
        let (hourPart, hourOverflow) = hours.multipliedReportingOverflow(by: 3_600)
        let (minutePart, minuteOverflow) = minutes.multipliedReportingOverflow(by: 60)
        guard !hourOverflow, !minuteOverflow else { return nil }
        let (sum, sumOverflow) = hourPart.addingReportingOverflow(minutePart)
        guard !sumOverflow else { return nil }
        let (total, totalOverflow) = sum.addingReportingOverflow(seconds)
        guard !totalOverflow else { return nil }
        self.init(secondsSinceStart: total)
    }

    var secondsSinceStart: Int64? { rawSeconds }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .unknown; return }
        let seconds = try container.decode(Int64.self)
        guard let time = Self(secondsSinceStart: seconds) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid train clock seconds")
        }
        self = time
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if let seconds = rawSeconds { try container.encode(seconds) }
        else { try container.encodeNil() }
    }

    func isValid(periodHours: Int) -> Bool {
        guard let seconds = secondsSinceStart, let period = Self.periodSeconds(periodHours) else { return false }
        return seconds < period
    }

    /// TrainTime::secsTo: the signed difference, without cycle correction.
    func signedDifference(to other: Self) -> TrainTimeDuration? {
        guard let from = secondsSinceStart, let to = other.secondsSinceStart else { return nil }
        return .init(seconds: to - from)
    }

    /// qeutil::secsTo: add exactly one cycle if the signed difference is negative.
    /// This deliberately does not require both clocks to be inside the cycle;
    /// call forwardWithinPeriod for a business calculation with that requirement.
    func forwardDifferenceOnce(to other: Self, periodHours: Int) -> TrainTimeDuration? {
        guard let period = Self.periodSeconds(periodHours), let raw = signedDifference(to: other) else { return nil }
        guard raw.seconds < 0 else { return raw }
        let (result, overflow) = raw.seconds.addingReportingOverflow(period)
        return overflow ? nil : .init(seconds: result)
    }

    func forwardWithinPeriod(to other: Self, periodHours: Int) -> TrainTimeDuration? {
        guard isValid(periodHours: periodHours), other.isValid(periodHours: periodHours) else { return nil }
        return forwardDifferenceOnce(to: other, periodHours: periodHours)
    }

    /// qeutil::secsToStrict: signed difference plus an explicit number of cycles.
    func strictDifference(to other: Self, additionalPeriods: Int64, periodHours: Int) -> TrainTimeDuration? {
        guard let period = Self.periodSeconds(periodHours), let raw = signedDifference(to: other) else { return nil }
        let (extra, productOverflow) = additionalPeriods.multipliedReportingOverflow(by: period)
        guard !productOverflow else { return nil }
        let (result, sumOverflow) = raw.seconds.addingReportingOverflow(extra)
        return sumOverflow ? nil : .init(seconds: result)
    }

    /// TrainTime::addSecs + refineHour. Input is never silently wrapped on read.
    func shifted(bySeconds offset: Int64, periodHours: Int) -> Self? {
        guard let seconds = secondsSinceStart, let period = Self.periodSeconds(periodHours) else { return nil }
        let (sum, overflow) = seconds.addingReportingOverflow(offset)
        guard !overflow else { return nil }
        let remainder = sum % period
        let wrapped = remainder >= 0 ? remainder : remainder + period
        return Self(secondsSinceStart: wrapped)
    }

    /// TrainTime::addSecsUnrefined. A negative or beyond-cycle result is an
    /// expanded value, not an accidentally valid recorded clock.
    func shiftedUnrefined(bySeconds offset: Int64) -> ExpandedTrainTime? {
        guard let seconds = secondsSinceStart else { return nil }
        let (sum, overflow) = seconds.addingReportingOverflow(offset)
        return overflow ? nil : .init(seconds: sum)
    }

    private static func periodSeconds(_ hours: Int) -> Int64? {
        guard hours > 0, let safeHours = Int64(exactly: hours) else { return nil }
        let (period, overflow) = safeHours.multipliedReportingOverflow(by: 3_600)
        return overflow ? nil : period
    }
}

/// Signed elapsed time or offset. Its value is never normalized into a clock.
struct TrainTimeDuration: Hashable, Sendable {
    let seconds: Int64
}

/// A derived axis coordinate. It may be negative or exceed one diagram cycle.
struct ExpandedTrainTime: Hashable, Sendable {
    let seconds: Int64
}
