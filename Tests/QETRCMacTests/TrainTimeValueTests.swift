import Foundation
import Testing
@testable import QETRCMac

@Test func s3TrainTimeUnknownAndExtendedHours() throws {
    #expect(TrainTimeValue.unknown.secondsSinceStart == nil)
    let midnight = try #require(TrainTimeValue(secondsSinceStart: 0))
    #expect(midnight != .unknown)
    #expect(midnight.isValid(periodHours: 24))
    let extended = try #require(TrainTimeValue(secondsSinceStart: 90_000))
    #expect(!extended.isValid(periodHours: 24))
    #expect(extended.isValid(periodHours: 48))
    #expect(try #require(TrainTimeValue(hours: 47, minutes: 59, seconds: 50)).secondsSinceStart == 172_790)
}

@Test func s3TrainTimeDistinctDifferencesAndShifts() throws {
    let before = try #require(TrainTimeValue(hours: 23, minutes: 59, seconds: 50))
    let after = try #require(TrainTimeValue(hours: 0, minutes: 0, seconds: 10))
    #expect(before.signedDifference(to: after)?.seconds == -86_380)
    #expect(before.forwardDifferenceOnce(to: after, periodHours: 24)?.seconds == 20)
    #expect(before.strictDifference(to: after, additionalPeriods: 1, periodHours: 24)?.seconds == 20)
    #expect(before.strictDifference(to: after, additionalPeriods: 0, periodHours: 24)?.seconds == -86_380)
    let midnightTen = try #require(TrainTimeValue(secondsSinceStart: 10))
    #expect(midnightTen.shifted(bySeconds: -20, periodHours: 24)?.secondsSinceStart == 86_390)
    #expect(midnightTen.shiftedUnrefined(bySeconds: -20)?.seconds == -10)
    #expect(midnightTen.signedDifference(to: midnightTen)?.seconds == 0)
    #expect(midnightTen.forwardDifferenceOnce(to: midnightTen, periodHours: 24)?.seconds == 0)
    #expect(midnightTen.strictDifference(to: midnightTen, additionalPeriods: 2, periodHours: 36)?.seconds == 259_200)
}

@Test func s3TrainTimeRejectsUnknownZeroPeriodAndOverflow() throws {
    let zero = try #require(TrainTimeValue(secondsSinceStart: 0))
    #expect(TrainTimeValue.unknown.signedDifference(to: zero) == nil)
    #expect(TrainTimeValue.unknown.shifted(bySeconds: 1, periodHours: 24) == nil)
    #expect(zero.shifted(bySeconds: 1, periodHours: 0) == nil)
    #expect(zero.forwardDifferenceOnce(to: zero, periodHours: 0) == nil)
    #expect(zero.strictDifference(to: zero, additionalPeriods: Int64.max, periodHours: 24) == nil)
    #expect(zero.shiftedUnrefined(bySeconds: Int64.max)?.seconds == Int64.max)
    let one = try #require(TrainTimeValue(secondsSinceStart: 1))
    #expect(one.shiftedUnrefined(bySeconds: Int64.max) == nil)
    #expect(TrainTimeValue(secondsSinceStart: -1) == nil)
    #expect(TrainTimeValue(secondsSinceStart: Int64(Int32.max) + 1) == nil)
}

@Test func s3TrainTimeCodableCannotBypassClockInvariant() throws {
    #expect(try JSONDecoder().decode(TrainTimeValue.self, from: Data("null".utf8)) == .unknown)
    #expect(try JSONDecoder().decode(TrainTimeValue.self, from: Data("0".utf8)) != .unknown)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(TrainTimeValue.self, from: Data("-2".utf8))
    }
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(TrainTimeValue.self, from: Data("2147483648".utf8))
    }
}

@Test func s3TrainTimeClockRolesStaySeparate() throws {
    let start = try #require(TrainTimeValue(hours: 47, minutes: 59, seconds: 50))
    let end = try #require(TrainTimeValue(secondsSinceStart: 10))
    #expect(start.signedDifference(to: end)?.seconds == -172_780)
    #expect(start.forwardDifferenceOnce(to: end, periodHours: 48)?.seconds == 20)
    #expect(start.shiftedUnrefined(bySeconds: 20)?.seconds == 172_810)
    #expect(start.shifted(bySeconds: 20, periodHours: 48)?.secondsSinceStart == 10)
    #expect(start.forwardDifferenceOnce(to: end, periodHours: 0) == nil)
    let outside = try #require(TrainTimeValue(secondsSinceStart: 90_000))
    #expect(outside.forwardDifferenceOnce(to: end, periodHours: 24)?.seconds == -3_590)
    #expect(outside.forwardWithinPeriod(to: end, periodHours: 24) == nil)
}

@Test(arguments: [
    ("08:00", 28_800, "8:00:00"),
    ("08:00:60", 28_860, "8:01:00"),
    ("08:60:00", 32_400, "9:00:00"),
    ("08::30", 28_830, "8:00:30"),
    ("08:00:xx", 28_800, "8:00:00"),
    ("25:00:00", 90_000, "25:00:00")
]) func s3QtASCIIParsingMatchesFrozenSource(_ text: String, _ seconds: Int64, _ formatted: String) throws {
    let parsed = try #require(QETRCTimeCompatibility.parseASCII(text).value)
    #expect(parsed.secondsSinceStart == seconds)
    #expect(QETRCTimeCompatibility.formatHMS(parsed) == formatted)
}

@Test(arguments: ["", "0800", "08:00:00:1"]) func s3QtASCIIParsingRetainsNull(_ text: String) {
    #expect(QETRCTimeCompatibility.parseASCII(text) == .null)
    #expect(QETRCTimeCompatibility.formatHMS(.unknown) == "")
}

@Test func s3QtASCIIParsingReportsUnsafeOverflow() {
    #expect(QETRCTimeCompatibility.parseASCII("999999999999999999999999:00") == .invalid)
    #expect(QETRCTimeCompatibility.parseASCII("2147483648:00") == .invalid)
    #expect(QETRCTimeCompatibility.parseASCII("00:00:59") == .value(TrainTimeValue(secondsSinceStart: 59)!))
}

// Expectations below follow contract O1/O2/O3 (defined Qt arithmetic) and its
// checked-arithmetic policy P. Unsafe C++ overflow/zero-modulo paths are NOT run.
@Test func s3BoundaryRejectsNonpositiveAndOverflowingPeriods() throws {
    let zero = try #require(TrainTimeValue(secondsSinceStart: 0))
    for hours in [-1, 0, Int.max] {
        #expect(!zero.isValid(periodHours: hours))
        #expect(zero.forwardDifferenceOnce(to: zero, periodHours: hours) == nil)
        #expect(zero.forwardWithinPeriod(to: zero, periodHours: hours) == nil)
        #expect(zero.strictDifference(to: zero, additionalPeriods: 1, periodHours: hours) == nil)
        #expect(zero.shifted(bySeconds: 0, periodHours: hours) == nil)
    }
    // Non-period mathematics remains valid even when the document period is invalid.
    #expect(zero.signedDifference(to: zero)?.seconds == 0)
    #expect(zero.shiftedUnrefined(bySeconds: -1)?.seconds == -1)
}

@Test func s3BoundaryClockUpperLimitAndHMSIntermediateOverflow() throws {
    let limit = try #require(TrainTimeValue(secondsSinceStart: 2_147_483_647))
    #expect(QETRCTimeCompatibility.formatHMS(limit) == "596523:14:07")
    #expect(TrainTimeValue(hours: 596_523, minutes: 14, seconds: 7) == limit)
    #expect(TrainTimeValue(hours: 596_523, minutes: 14, seconds: 8) == nil)
    #expect(TrainTimeValue(hours: Int64.max, minutes: 0) == nil)
    #expect(TrainTimeValue(hours: 0, minutes: Int64.max) == nil)
    // Each product is representable; adding the products exceeds Int64.max.
    #expect(TrainTimeValue(hours: Int64.max / 3_600, minutes: Int64.max / 60) == nil)
    // The first sum is representable; the final seconds addition overflows.
    #expect(TrainTimeValue(hours: 0, minutes: 1, seconds: Int64.max) == nil)
    #expect(TrainTimeValue(hours: -1, minutes: 0) == nil)
}

@Test func s3BoundaryNormalizedShiftChecksAdditionBeforeModulo() throws {
    let one = try #require(TrainTimeValue(secondsSinceStart: 1))
    #expect(one.shifted(bySeconds: Int64.max, periodHours: 24) == nil)
    // -2^63 is representable. Its positive 86400-second residue is 30592.
    let zero = try #require(TrainTimeValue(secondsSinceStart: 0))
    #expect(zero.shifted(bySeconds: Int64.min, periodHours: 24)?.secondsSinceStart == 30_592)
    #expect(one.shifted(bySeconds: -2, periodHours: 24)?.secondsSinceStart == 86_399)
}

@Test func s3BoundaryNegativeExplicitPeriodsRemainSigned() throws {
    let a = try #require(TrainTimeValue(secondsSinceStart: 10))
    let b = try #require(TrainTimeValue(secondsSinceStart: 20))
    // O3: d+n*P = 10-2*129600, without modulo or sign clipping.
    #expect(a.strictDifference(to: b, additionalPeriods: -2, periodHours: 36)?.seconds == -259_190)
    #expect(a.strictDifference(to: a, additionalPeriods: -1, periodHours: 24)?.seconds == -86_400)
    #expect(a.strictDifference(to: b, additionalPeriods: Int64.min, periodHours: 24) == nil)
}

@Test func s3BoundaryPeriodEdgesPreserveRecordedClocks() throws {
    for (hours, period) in [(24, Int64(86_400)), (36, 129_600), (48, 172_800)] {
        let before = try #require(TrainTimeValue(secondsSinceStart: period - 1))
        let edge = try #require(TrainTimeValue(secondsSinceStart: period))
        let after = try #require(TrainTimeValue(secondsSinceStart: period + 1))
        #expect(before.isValid(periodHours: hours))
        #expect(!edge.isValid(periodHours: hours))
        #expect(!after.isValid(periodHours: hours))
        #expect(edge.secondsSinceStart == period)
        #expect(after.secondsSinceStart == period + 1)
        #expect(before.shifted(bySeconds: 1, periodHours: hours)?.secondsSinceStart == 0)
        #expect(edge.shifted(bySeconds: 0, periodHours: hours)?.secondsSinceStart == 0)
        #expect(after.shifted(bySeconds: 0, periodHours: hours)?.secondsSinceStart == 1)
    }
}

@Test func s3BoundaryForwardWithinPeriodSuccessAndRejection() throws {
    let zero = try #require(TrainTimeValue(secondsSinceStart: 0))
    let last = try #require(TrainTimeValue(secondsSinceStart: 86_399))
    let edge = try #require(TrainTimeValue(secondsSinceStart: 86_400))
    #expect(zero.forwardWithinPeriod(to: last, periodHours: 24)?.seconds == 86_399)
    #expect(last.forwardWithinPeriod(to: zero, periodHours: 24)?.seconds == 1)
    #expect(last.forwardWithinPeriod(to: last, periodHours: 24)?.seconds == 0)
    #expect(edge.forwardWithinPeriod(to: zero, periodHours: 24) == nil)
    #expect(zero.forwardWithinPeriod(to: edge, periodHours: 24) == nil)
    #expect(TrainTimeValue.unknown.forwardWithinPeriod(to: zero, periodHours: 24) == nil)
}

@Test func s3BoundaryCodableRoundTripsUnknownMidnightAndLimit() throws {
    let midnight = try #require(TrainTimeValue(secondsSinceStart: 0))
    let limit = try #require(TrainTimeValue(secondsSinceStart: 2_147_483_647))
    for (time, expected) in [(TrainTimeValue.unknown, "null"), (midnight, "0"), (limit, "2147483647")] {
        let data = try JSONEncoder().encode(time)
        #expect(String(decoding: data, as: UTF8.self) == expected)
        #expect(try JSONDecoder().decode(TrainTimeValue.self, from: data) == time)
    }
    #expect(midnight != .unknown)
}

@Test func s3BoundaryNonASCIIIsExplicitlyUnsupported() {
    // Swift policy: report unsupported input; do not pretend Qt's Unicode-digit
    // parser has been reproduced, or turn this failure into a real midnight.
    for input in ["０８:００:００", "٠٨:٠٠", "08:00é", "中08:00"] {
        #expect(QETRCTimeCompatibility.parseASCII(input) == .invalid)
        #expect(QETRCTimeCompatibility.parseASCII(input).value == nil)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_TRAIN_TIME_PROBE"] != nil))
func s3FrozenQtTimeProbeRunsAndMatchesSwift() throws {
    let path = try #require(ProcessInfo.processInfo.environment["QETRC_QT_TRAIN_TIME_PROBE"])
    let cases: [[String: Any]] = [
        ["left": "", "period_hours": 24],
        ["left": "00:00:00", "right": "00:00:00", "period_hours": 36, "additional_periods": 2],
        ["left": "08:00:60", "period_hours": 24],
        ["left": "08:60:00", "period_hours": 24],
        ["left": "25:00:00", "period_hours": 24],
        ["left": "25:00:00", "period_hours": 48],
        ["left": "47:59:50", "right": "00:00:10", "period_hours": 48, "offset_seconds": 20, "additional_periods": 1],
        ["left": "23:59:50", "right": "00:00:10", "period_hours": 24, "offset_seconds": 20, "additional_periods": 1],
        ["left": "00:00:10", "period_hours": 24, "offset_seconds": -20],
        ["left": "08::30", "period_hours": 24],
        ["left": "08:00:xx", "period_hours": 24],
        ["left": "0800", "period_hours": 24],
        ["left": "08:00:00:1", "period_hours": 24],
        ["left": "25:00:00", "right": "00:00:00", "period_hours": 24],
        ["left": "00:00:10", "right": "00:00:20", "period_hours": 36, "additional_periods": -2],
        ["left": "596523:14:07", "period_hours": 24],
        ["left": "23:59:59", "right": "00:00:00", "period_hours": 24, "offset_seconds": 1],
        ["left": "24:00:00", "period_hours": 24, "offset_seconds": 0],
        ["left": "24:00:01", "period_hours": 24, "offset_seconds": 0]
    ]
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    let input = Pipe(), output = Pipe(), error = Pipe()
    process.standardInput = input; process.standardOutput = output; process.standardError = error
    try process.run()
    input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: cases))
    try input.fileHandleForWriting.close()
    let resultData = output.fileHandleForReading.readDataToEndOfFile()
    let stderr = error.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0, "Qt probe failed: \(String(decoding: stderr, as: UTF8.self))")
    let results = try #require(JSONSerialization.jsonObject(with: resultData) as? [[String: Any]])
    #expect(results.count == cases.count)
    for (input, reference) in zip(cases, results) {
        let leftText = input["left"] as! String
        let left = QETRCTimeCompatibility.parseASCII(leftText).value ?? .unknown
        #expect(reference["left_seconds"] as? Int == (left.secondsSinceStart.map(Int.init) ?? -1))
        #expect(reference["left_null"] as? Bool == (left == .unknown))
        #expect(reference["left_hms"] as? String == QETRCTimeCompatibility.formatHMS(left))
        let hours = input["period_hours"] as! Int
        #expect(reference["left_valid"] as? Bool == left.isValid(periodHours: hours))
        if let rightText = input["right"] as? String {
            let right = QETRCTimeCompatibility.parseASCII(rightText).value ?? .unknown
            #expect(reference["right_seconds"] as? Int == (right.secondsSinceStart.map(Int.init) ?? -1))
            #expect(reference["right_hms"] as? String == QETRCTimeCompatibility.formatHMS(right))
            #expect(reference["signed"] as? Int == left.signedDifference(to: right).map { Int($0.seconds) })
            #expect(reference["forward_once"] as? Int == left.forwardDifferenceOnce(to: right, periodHours: hours).map { Int($0.seconds) })
            let cycles = input["additional_periods"] as? Int ?? 0
            #expect(reference["strict"] as? Int == left.strictDifference(to: right, additionalPeriods: Int64(cycles), periodHours: hours).map { Int($0.seconds) })
        }
        if let offset = input["offset_seconds"] as? Int {
            #expect(reference["wrapped"] as? Int == left.shifted(bySeconds: Int64(offset), periodHours: hours).flatMap(\.secondsSinceStart).map(Int.init))
            #expect(reference["unrefined"] as? Int == left.shiftedUnrefined(bySeconds: Int64(offset)).map { Int($0.seconds) })
        }
    }
}
