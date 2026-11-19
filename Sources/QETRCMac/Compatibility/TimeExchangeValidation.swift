import Foundation

enum TimeExchangeValidation {
    enum Failure: LocalizedError {
        case unrepresentableTime(String)
        case invalidPeriod
        var errorDescription: String? {
            switch self {
            case .unrepresentableTime(let station):
                return "\(station) 包含未知或非法时刻，不能无损导出到此格式；请先明确修正时刻。"
            case .invalidPeriod:
                return "运行图周期或时刻范围无效，不能计算事件或运行时间。"
            }
        }
    }
    static func requireKnown(_ stops: [TimetableStop]) throws {
        if let stop = stops.first(where: { !$0.hasKnownTimes }) {
            throw Failure.unrepresentableTime(stop.station)
        }
    }
    static func requireCalculable(_ stops: [TimetableStop], periodHours: Int) throws {
        try requireKnown(stops)
        guard TrainTimeCalculations.periodSeconds(periodHours) != nil,
              stops.allSatisfy({ $0.arrivalTime.clock?.isValid(periodHours: periodHours) == true && $0.departureTime.clock?.isValid(periodHours: periodHours) == true }) else { throw Failure.invalidPeriod }
    }
}
