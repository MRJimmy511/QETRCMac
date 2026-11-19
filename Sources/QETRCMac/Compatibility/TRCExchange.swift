import Foundation
import SwiftUI
import CoreFoundation

enum TRCExchange {
    private enum Section { case none, circuit, train, color, lineType }

    static func decode(_ data: Data, fallbackName: String) throws -> DiagramDocument {
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb18030) else { throw TRCError.invalidText }
        var section: Section = .none
        let lines = text.components(separatedBy: .newlines)
        guard lines.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == "***Circuit***" }) else {
            throw TRCError.invalidText
        }
        var index = 0
        var railway = Railway(name: fallbackName, stations: [])
        var trains: [Train] = []
        var colors: [String: String] = [:]
        var routingOrder: [String] = []
        var routingMembers: [String: [(index: Int, number: String)]] = [:]
        while index < lines.count {
            let line = lines[index].trimmingCharacters(in: .whitespacesAndNewlines); index += 1
            guard !line.isEmpty else { continue }
            switch line {
            case "***Circuit***":
                section = .circuit
                if index < lines.count { railway.name = lines[index].trimmingCharacters(in: .whitespacesAndNewlines); index += 1 }
                if index < lines.count { index += 1 } // declared length
            case "===Train===":
                section = .train
                guard index < lines.count else { continue }
                let header = csv(lines[index]); index += 1
                guard header.count >= 4 else { continue }
                let number = header[1]
                if header.count >= 5 {
                    let routingParts = header[4].split(separator: "_", omittingEmptySubsequences: false)
                    if routingParts.count == 2, let order = Int(routingParts[1]), !routingParts[0].isEmpty {
                        let routingName = String(routingParts[0])
                        if routingMembers[routingName] == nil { routingOrder.append(routingName) }
                        routingMembers[routingName, default: []].append((order, number))
                    }
                }
                let origin = index < lines.count ? lines[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""; index += 1
                let destination = index < lines.count ? lines[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""; index += 1
                var stops: [TimetableStop] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
                    if candidate == "***Circuit***" || candidate == "===Train===" || candidate == "---Color---" || candidate == "---LineType---" || candidate == "...Setup..." { break }
                    index += 1
                    if candidate.isEmpty { continue }
                    let parts = csv(candidate)
                    guard parts.count >= 3, let arrival = QETRCFileDecoder.clockParts(parts[1]), let departure = QETRCFileDecoder.clockParts(parts[2]) else { throw TRCError.invalidText }
                    stops.append(TimetableStop(station: parts[0], arrival: arrival.minutes, departure: departure.minutes,
                                               arrivalSecond: arrival.second, departureSecond: departure.second,
                                               business: parts.count <= 3 || parts[3].lowercased() == "true",
                                               track: parts.count > 5 ? parts[5] : ""))
                }
                trains.append(Train(number: number, downNumber: header[2], upNumber: header[3],
                                    category: inferredCategory(number), origin: origin, destination: destination, color: .blue, stops: stops))
            case "---Color---": section = .color
            case "---LineType---": section = .lineType
            case "...Setup...": section = .none
            default:
                if section == .circuit {
                    let fields = csv(line)
                    guard fields.count >= 3, let mile = Double(fields[1]) else { continue }
                    railway.stations.append(Station(name: fields[0], kilometer: mile,
                                                    level: Int(fields[2]),
                                                    visible: fields.count < 4 || fields[3].lowercased() == "false",
                                                    prevSingle: fields.count >= 6 && fields[5].lowercased() == "false"))
                    if fields.count >= 10, !fields[9].isEmpty {
                        let times = fields[9].split(separator: "-", maxSplits: 1).map(String.init)
                        if times.count == 2, let start = QETRCFileDecoder.minutes(times[0]), let end = QETRCFileDecoder.minutes(times[1]), railway.stations.count >= 2 {
                            railway.forbids.append(ForbidWindow(name: "综合维修", from: railway.stations[railway.stations.count - 2].name, to: railway.stations.last!.name, start: start, end: end))
                        }
                    }
                } else if section == .color {
                    let fields = csv(line)
                    if fields.count >= 4, let red = Int(fields[1]), let green = Int(fields[2]), let blue = Int(fields[3]) { colors[fields[0]] = String(format: "#%02X%02X%02X", red, green, blue) }
                }
            }
        }
        for trainIndex in trains.indices {
            if let hex = colors[trains[trainIndex].number] { trains[trainIndex].colorHex = hex; trains[trainIndex].color = Color(hex: hex) ?? .blue }
        }
        let routings = routingOrder.map { name in
            let members = (routingMembers[name] ?? []).sorted { $0.index < $1.index }
            return TrainRouting(name: name, model: "", owner: "", note: "",
                                entries: members.enumerated().map { offset, member in
                                    RoutingEntry(trainNumber: member.number, link: offset + 1 < members.count, virtual: false)
                                })
        }
        return DiagramDocument(title: railway.name, railways: [railway], pages: [DiagramPage(name: "默认运行图", railwayNames: [railway.name])], trains: trains, routings: routings)
    }

    static func encode(_ document: DiagramDocument, railway: Railway) throws -> Data {
        try TimeExchangeValidation.requireKnown(document.trains.flatMap(\.stops))
        let length = railway.stations.last?.kilometer ?? 0
        var output = ["***Circuit***", railway.name, String(Int(length.rounded(.toNearestOrAwayFromZero)))]
        for (index, station) in railway.stations.enumerated() {
            let mile = Int(station.kilometer.rounded(.toNearestOrAwayFromZero))
            var row = "\(station.name),\(mile),\(station.level ?? 4),\(station.visible == false ? "true" : "false"),,\(station.prevSingle == true ? "false" : "true"),4,1440,1440,"
            if index > 0, let forbid = railway.forbids.first(where: { $0.from == railway.stations[index - 1].name && $0.to == station.name }) { row += "\(clock(forbid.start))-\(clock(forbid.end))" }
            output.append(row)
        }
        for train in document.trains {
            let routingInfo = document.routings.compactMap { routing -> String? in
                guard let index = routing.entries.firstIndex(where: { !$0.virtual && $0.trainNumber == train.number }) else { return nil }
                return "\(routing.name.replacingOccurrences(of: "_", with: "-"))_\(index)"
            }.first ?? ""
            output += ["===Train===", "trf2,\(train.number),\(train.downNumber),\(train.upNumber),\(routingInfo)", train.origin, train.destination]
            output += train.stops.map { "\($0.station),\(clock($0.arrival, second: $0.arrivalSecond)),\(clock($0.departure, second: $0.departureSecond)),\($0.business ? "true" : "false"),NA,\($0.track)" }
        }
        output.append("---Color---")
        for train in document.trains {
            let hex = train.colorHex ?? "#007AFF"
            let rgb = Int(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x007AFF
            output.append("\(train.number),\((rgb >> 16) & 255),\((rgb >> 8) & 255),\(rgb & 255)")
        }
        output.append("---LineType---")
        for train in document.trains { output.append("\(train.number),0,1") }
        return output.joined(separator: "\n").data(using: .utf8)!
    }

    enum TRCError: LocalizedError { case invalidText
        var errorDescription: String? { "无法读取 TRC 文本。" }
    }

    private static func inferredCategory(_ number: String) -> String {
        let first = number.uppercased().first
        return first == "G" || first == "C" ? "高速" : first == "D" ? "动车" : first == "K" ? "快速" : "未分类"
    }
    private static func clock(_ minute: Int, second: Int = 0) -> String { String(format: "%02d:%02d:%02d", minute / 60, minute % 60, second) }
    private static func csv(_ line: String) -> [String] { line.split(separator: ",", omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) } }
}
