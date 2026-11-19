import Foundation

enum CSVExchange {
    static func timetableCSV(for trains: [Train]) throws -> String {
        try TimeExchangeValidation.requireKnown(trains.flatMap(\.stops))
        var rows = [["车次", "类型", "始发", "终到", "车站", "到达", "出发", "办理业务", "股道", "备注"]]
        for train in trains {
            for stop in train.stops {
                rows.append([train.number, train.category, train.origin, train.destination, stop.station,
                             clock(stop.arrival, second: stop.arrivalSecond), clock(stop.departure, second: stop.departureSecond),
                             stop.business ? "是" : "否", stop.track, stop.note])
            }
        }
        return rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func trainInfoCSV(for trains: [Train]) -> String {
        ([ ["车次", "类型", "始发", "终到", "显示", "标签"] ] + trains.map { [$0.number, $0.category, $0.origin, $0.destination, $0.visible ? "是" : "否", $0.tags.joined(separator: ";")] })
            .map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func stationCSV(for railway: Railway) -> String {
        ([ ["线路", "车站", "里程", "股道", "客运", "货运", "方向", "等级", "对里程", "显示", "前单线"] ] + railway.stations.map {
            [railway.name, $0.name, String(format: "%.3f", $0.kilometer), $0.tracks.joined(separator: ";"), boolText($0.passenger), boolText($0.freight), $0.direction.map(String.init) ?? "", $0.level.map(String.init) ?? "", $0.counter.map { String(format: "%.3f", $0) } ?? "", boolText($0.visible), boolText($0.prevSingle)]
        })
            .map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func eventCSV(for trains: [Train], periodHours: Int = 24) throws -> String {
        try TimeExchangeValidation.requireCalculable(trains.flatMap(\.stops), periodHours: periodHours)
        var rows = [["车次", "车站", "事件", "时刻"]]
        for train in trains {
            for stop in DiagramAnalysis.normalised(train.stops, periodHours: periodHours) {
                rows.append([train.number, stop.station, "到达", clock(stop.arrival, second: stop.arrivalSecond)])
                if stop.departure != stop.arrival || stop.departureSecond != stop.arrivalSecond {
                    rows.append([train.number, stop.station, "出发", clock(stop.departure, second: stop.departureSecond)])
                }
            }
        }
        return rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func intervalCountCSV(for railway: Railway, trains: [Train], paths: [TrainPath] = [],
                                 allRailways: [Railway] = [], maxPassedStations: Int = 3,
                                 bindings: DocumentBindingResult? = nil) -> String {
        let counts = DiagramAnalysis.intervalCounts(on: railway, trains: trains, paths: paths,
                                                    allRailways: allRailways, maxPassedStations: maxPassedStations, bindings: bindings)
        let types = Array(Set(counts.flatMap { $0.byCategory.keys })).sorted()
        let rows = [["行别", "发站", "到站", "总数"] + types] + counts.map { count in
            [count.direction, count.from, count.to, String(count.total)] + types.map { String(count.byCategory[$0] ?? 0) }
        }
        return rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func intervalPairCountCSV(_ counts: [IntervalPairCount], centerStation: String,
                                     asSource: Bool) -> String {
        let rows = [["发站", "到站", "车次数", "始发数", "终到数", "始发终到数", "车次"]] + counts.map { count in
            [asSource ? centerStation : count.station,
             asSource ? count.station : centerStation,
             String(count.total), String(count.startCount), String(count.endCount),
             String(count.startEndCount), count.trainNumbers.joined(separator: ";")]
        }
        return rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    /// Matches qETRC's five-column ruler CSV: from, to, runtime, start allowance, stop allowance.
    static func rulerCSV(for ruler: Ruler) -> String {
        ruler.intervals.map { [$0.from, $0.to, String($0.runtime), String($0.startAllowance), String($0.stopAllowance)].map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func importRuler(_ text: String, name: String) throws -> Ruler {
        let intervals = text.split(whereSeparator: { $0.isNewline }).compactMap { line -> RulerInterval? in
            let values = parse(String(line))
            guard values.count >= 5, let runtime = Int(values[2]), runtime > 0, let start = Int(values[3]), let stop = Int(values[4]) else { return nil }
            return RulerInterval(from: values[0], to: values[1], runtime: runtime, startAllowance: start, stopAllowance: stop)
        }
        guard !intervals.isEmpty else { throw CSVError.noValidRows }
        return Ruler(name: name, intervals: intervals)
    }

    /// Matches qETRC's four-column forbid CSV: from, to, begin, end.
    static func forbidCSV(for windows: [ForbidWindow]) -> String {
        windows.map { [$0.from, $0.to, clock($0.start), clock($0.end)].map(escape).joined(separator: ",") }.joined(separator: "\n")
    }

    static func importForbids(_ text: String, name: String) throws -> [ForbidWindow] {
        let windows = text.split(whereSeparator: { $0.isNewline }).compactMap { line -> ForbidWindow? in
            let values = parse(String(line))
            guard values.count >= 4, let start = QETRCFileDecoder.minutes(values[2]), let end = QETRCFileDecoder.minutes(values[3]) else { return nil }
            return ForbidWindow(name: name, from: values[0], to: values[1], start: start, end: end)
        }
        guard !windows.isEmpty else { throw CSVError.noValidRows }
        return windows
    }

    static func importStations(_ text: String, into railway: inout Railway) throws -> Int {
        let rows = text.split(whereSeparator: { $0.isNewline }).map { parse(String($0)) }
        guard let header = rows.first else { return 0 }
        let columns = Dictionary(uniqueKeysWithValues: header.enumerated().map {
            ($0.element.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespaces), $0.offset)
        })
        guard let stationColumn = columns["车站"] ?? columns["station"] else { throw CSVError.missingStationColumn }
        let mileageColumn = columns["里程"] ?? columns["mileage"]
        let tracksColumn = columns["股道"] ?? columns["tracks"]
        let passengerColumn = columns["客运"] ?? columns["passenger"]
        let freightColumn = columns["货运"] ?? columns["freight"]
        let directionColumn = columns["方向"] ?? columns["direction"]
        let levelColumn = columns["等级"] ?? columns["level"]
        let counterColumn = columns["对里程"] ?? columns["counter"]
        let visibleColumn = columns["显示"] ?? columns["show"]
        let prevSingleColumn = columns["前单线"] ?? columns["prevSingle"]
        railway.stations = rows.dropFirst().compactMap { row in
            guard stationColumn < row.count, !row[stationColumn].isEmpty else { return nil }
            let mileage = mileageColumn.flatMap { $0 < row.count ? Double(row[$0]) : nil } ?? 0
            func field(_ column: Int?) -> String? { column.flatMap { $0 < row.count ? row[$0] : nil } }
            return Station(name: row[stationColumn], kilometer: mileage,
                           tracks: field(tracksColumn)?.split(separator: ";").map(String.init).filter { !$0.isEmpty } ?? [],
                           passenger: boolValue(field(passengerColumn)), freight: boolValue(field(freightColumn)),
                           level: field(levelColumn).flatMap(Int.init), counter: field(counterColumn).flatMap(Double.init), visible: boolValue(field(visibleColumn)), prevSingle: boolValue(field(prevSingleColumn)), direction: field(directionColumn).flatMap(Int.init))
        }
        return railway.stations.count
    }

    /// Imports the CSV exported above. Existing trains are replaced by number; newly
    /// encountered trains are created. This deliberately accepts both Chinese and
    /// English column headers to help spreadsheet workflows.
    static func importTimetable(_ text: String, into document: inout DiagramDocument) throws -> Int {
        var candidate = document
        let count = try importTimetableValidated(text, into: &candidate)
        document = candidate
        return count
    }

    private static func importTimetableValidated(_ text: String, into document: inout DiagramDocument) throws -> Int {
        let rows = text.split(whereSeparator: { $0.isNewline }).map { parse(String($0)) }
        guard let header = rows.first else { throw CSVError.noValidRows }
        let firstColumn = header.first?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{FEFF}", with: "") ?? ""
        if firstColumn != "车次" && firstColumn.lowercased() != "train" {
            return try importQtTimetableRows(rows, into: &document)
        }
        let columns = Dictionary(uniqueKeysWithValues: header.enumerated().map {
            ($0.element.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespaces), $0.offset)
        })
        func value(_ row: [String], _ keys: [String]) -> String { keys.compactMap { columns[$0].flatMap { $0 < row.count ? row[$0] : nil } }.first ?? "" }
        guard columns["车次"] != nil || columns["train"] != nil else { throw CSVError.missingTrainColumn }
        var grouped: [String: [(String, String, String, String, String, String)]] = [:]
        var meta: [String: (String, String, String)] = [:]
        for row in rows.dropFirst() {
            let number = value(row, ["车次", "train"])
            let station = value(row, ["车站", "station"])
            guard !number.isEmpty, !station.isEmpty else { continue }
            guard QETRCFileDecoder.clockParts(value(row, ["到达", "arrival"])) != nil,
                  QETRCFileDecoder.clockParts(value(row, ["出发", "departure"])) != nil else { throw CSVError.noValidRows }
            grouped[number, default: []].append((station, value(row, ["到达", "arrival"]), value(row, ["出发", "departure"]), value(row, ["办理业务", "business"]), value(row, ["股道", "track"]), value(row, ["备注", "note"])))
            meta[number] = (value(row, ["类型", "type"]), value(row, ["始发", "origin"]), value(row, ["终到", "destination"]))
        }
        var importedCount = 0
        for (number, rows) in grouped {
            let stops = rows.compactMap { row -> TimetableStop? in
                guard let arrival = QETRCFileDecoder.clockParts(row.1), let departure = QETRCFileDecoder.clockParts(row.2) else { return nil }
                let business = ["是", "true", "1", "yes"].contains(row.3.lowercased())
                return TimetableStop(station: row.0, arrival: arrival.minutes, departure: departure.minutes,
                                     arrivalSecond: arrival.second, departureSecond: departure.second,
                                     business: business, track: row.4, note: row.5)
            }
            guard !stops.isEmpty else { continue }
            importedCount += 1
            let info = meta[number] ?? ("未分类", stops.first!.station, stops.last!.station)
            if let index = document.trains.firstIndex(where: { $0.number == number }) {
                document.trains[index].stops = stops
                document.trains[index].category = info.0.isEmpty ? document.trains[index].category : info.0
                document.trains[index].origin = info.1.isEmpty ? stops.first!.station : info.1
                document.trains[index].destination = info.2.isEmpty ? stops.last!.station : info.2
            } else {
                document.trains.append(Train(number: number, category: info.0.isEmpty ? "未分类" : info.0,
                                             origin: info.1.isEmpty ? stops.first!.station : info.1,
                                             destination: info.2.isEmpty ? stops.last!.station : info.2,
                                             color: [.blue, .red, .green, .orange][document.trains.count % 4], stops: stops))
            }
        }
        guard importedCount > 0 else { throw CSVError.noValidRows }
        return importedCount
    }

    /// qETRC 2026 CSV import: headerless columns are train, station, arrival,
    /// departure, track, note, origin, destination. Existing stops are appended.
    private static func importQtTimetableRows(_ rows: [[String]], into document: inout DiagramDocument) throws -> Int {
        var changedTrainNumbers = Set<String>()
        for row in rows {
            // Existing headerless CSV permits a standalone non-record line.
            // Identifiable station records must never lose bad time columns.
            if row.count == 1 { continue }
            guard row.count >= 4 else { throw CSVError.noValidRows }
            let number = row[0].replacingOccurrences(of: "\u{FEFF}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let station = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty, !station.isEmpty,
                  let arrival = QETRCFileDecoder.clockParts(row[2]),
                  let departure = QETRCFileDecoder.clockParts(row[3]) else { throw CSVError.noValidRows }
            let track = row.count >= 5 ? row[4] : ""
            let note = row.count >= 6 ? row[5] : ""
            let origin = row.count >= 7 ? row[6] : ""
            let destination = row.count >= 8 ? row[7] : ""
            if let index = document.trains.firstIndex(where: { $0.number == number }) {
                document.trains[index].stops.append(TimetableStop(station: station, arrival: arrival.minutes,
                                                                 departure: departure.minutes, arrivalSecond: arrival.second,
                                                                 departureSecond: departure.second, business: true,
                                                                 track: track, note: note))
                if !origin.isEmpty { document.trains[index].origin = origin }
                if !destination.isEmpty { document.trains[index].destination = destination }
            } else {
                let category = document.typeRules.first(where: { $0.matches(number) })?.category ?? "未分类"
                document.trains.append(Train(number: number, category: category, origin: origin,
                                             destination: destination, color: .blue,
                                             stops: [TimetableStop(station: station, arrival: arrival.minutes,
                                                                   departure: departure.minutes, arrivalSecond: arrival.second,
                                                                   departureSecond: departure.second, business: true,
                                                                   track: track, note: note)]))
            }
            changedTrainNumbers.insert(number)
        }
        guard !changedTrainNumbers.isEmpty else { throw CSVError.noValidRows }
        return changedTrainNumbers.count
    }

    /// Imports the basic-info CSV exported by `trainInfoCSV`. Existing trains are
    /// updated by number; unknown numbers are created with an empty timetable.
    static func importTrainInfo(_ text: String, into document: inout DiagramDocument) throws -> Int {
        let rows = text.split(whereSeparator: { $0.isNewline }).map { parse(String($0)) }
        guard let header = rows.first else { throw CSVError.noValidRows }
        let firstColumn = header.first?.replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if firstColumn != "车次" && firstColumn.lowercased() != "train" {
            return try importQtTrainInfoRows(rows, into: &document)
        }
        let columns = Dictionary(uniqueKeysWithValues: header.enumerated().map {
            ($0.element.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespaces), $0.offset)
        })
        guard let numberColumn = columns["车次"] ?? columns["train"] else { throw CSVError.missingTrainColumn }
        func value(_ row: [String], _ keys: [String]) -> String { keys.compactMap { columns[$0].flatMap { $0 < row.count ? row[$0] : nil } }.first ?? "" }
        var count = 0
        for row in rows.dropFirst() where numberColumn < row.count {
            let number = row[numberColumn].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty else { continue }
            let category = value(row, ["类型", "type"])
            let origin = value(row, ["始发", "origin"])
            let destination = value(row, ["终到", "destination"])
            let shown = value(row, ["显示", "shown", "visible"])
            let tags = value(row, ["标签", "tags"]).split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if let index = document.trains.firstIndex(where: { $0.number == number }) {
                if !category.isEmpty { document.trains[index].category = category }
                if !origin.isEmpty { document.trains[index].origin = origin }
                if !destination.isEmpty { document.trains[index].destination = destination }
                if !shown.isEmpty { document.trains[index].visible = !["否", "false", "0", "no"].contains(shown.lowercased()) }
                if !tags.isEmpty { document.trains[index].tags = tags }
            } else {
                document.trains.append(Train(number: number, category: category.isEmpty ? "未分类" : category, origin: origin, destination: destination,
                                             color: [.blue, .red, .green, .orange][document.trains.count % 4], visible: !["否", "false", "0", "no"].contains(shown.lowercased()), stops: [], tags: tags))
            }
            count += 1
        }
        guard count > 0 else { throw CSVError.noValidRows }
        addMissingTagDefinitions(to: &document)
        return count
    }

    /// qETRC's basic-info importer accepts a headerless train/origin/terminal/type
    /// table. A repeated full train name is ignored after its first occurrence.
    private static func importQtTrainInfoRows(_ rows: [[String]], into document: inout DiagramDocument) throws -> Int {
        var seen = Set<String>()
        for row in rows where !row.isEmpty {
            let number = row[0].replacingOccurrences(of: "\u{FEFF}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty, seen.insert(number).inserted else { continue }
            let origin = row.count >= 2 ? row[1] : ""
            let destination = row.count >= 3 ? row[2] : ""
            let category = row.count >= 4 ? row[3] : ""
            if let index = document.trains.firstIndex(where: { $0.number == number }) {
                if !origin.isEmpty { document.trains[index].origin = origin }
                if !destination.isEmpty { document.trains[index].destination = destination }
                if !category.isEmpty { document.trains[index].category = category }
            } else {
                document.trains.append(Train(number: number, category: category.isEmpty ? "未分类" : category,
                                             origin: origin, destination: destination, color: .blue, stops: []))
            }
        }
        guard !seen.isEmpty else { throw CSVError.noValidRows }
        return seen.count
    }

    private static func addMissingTagDefinitions(to document: inout DiagramDocument) {
        for name in Set(document.trains.flatMap(\.tags)).sorted()
        where !document.tagDefinitions.contains(where: { $0.name == name }) {
            document.tagDefinitions.append(TrainTagDefinition(name: name))
        }
    }

    enum CSVError: LocalizedError { case missingTrainColumn, missingStationColumn, noValidRows
        var errorDescription: String? {
            switch self { case .missingTrainColumn: "CSV 中没有“车次”列。"; case .missingStationColumn: "CSV 中没有“车站”列。"; case .noValidRows: "CSV 中没有可导入的数据行。" }
        }
    }

    private static func clock(_ minute: Int, second: Int = 0) -> String {
        second == 0 ? String(format: "%02d:%02d", minute / 60, minute % 60)
                    : String(format: "%02d:%02d:%02d", minute / 60, minute % 60, second)
    }
    private static func boolText(_ value: Bool?) -> String { value.map { $0 ? "是" : "否" } ?? "" }
    private static func boolValue(_ value: String?) -> Bool? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !value.isEmpty else { return nil }
        if ["是", "true", "1", "yes"].contains(value) { return true }
        if ["否", "false", "0", "no"].contains(value) { return false }
        return nil
    }
    private static func escape(_ value: String) -> String { value.contains(where: { ",$\"\n".contains($0) }) ? "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\"" : value }
    private static func parse(_ line: String) -> [String] {
        var result: [String] = []; var current = ""; var quoted = false; var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "\"" && quoted && line.index(after: index) < line.endIndex && line[line.index(after: index)] == "\"" { current.append("\""); index = line.index(after: index) }
            else if character == "\"" { quoted.toggle() }
            else if character == "," && !quoted { result.append(current); current = "" }
            else { current.append(character) }
            index = line.index(after: index)
        }
        result.append(current); return result
    }
}
