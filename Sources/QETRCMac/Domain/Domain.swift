import Foundation
import SwiftUI
import AppKit

struct Station: Identifiable {
    var id: String { name }
    var name: String
    var kilometer: Double
    var tracks: [String] = []
    var passenger: Bool? = nil
    var freight: Bool? = nil
    var level: Int? = nil
    var counter: Double? = nil
    var visible: Bool? = nil
    var prevSingle: Bool? = nil
    var direction: Int? = nil
    var preservedPayload: [String: Any] = [:]
}

struct Ruler: Identifiable {
    let id = UUID()
    var name: String
    var intervals: [RulerInterval]
    /// Qt `different`: when false, an absent up-direction interval reuses
    /// the corresponding down-direction ruler node.
    var different: Bool = true
    var preservedPayload: [String: Any] = [:]
}

struct RulerInterval: Hashable {
    var from: String
    var to: String
    /// Runtime in seconds; qETRC calls this `interval`.
    var runtime: Int
    var startAllowance: Int
    var stopAllowance: Int
}

struct ForbidWindow: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var from: String
    var to: String
    var start: Int
    var end: Int
    var sharedLegacy = false
    var fourClock: FourClockEnvelope? = nil
    var unknownFourClockPayload: Data? = nil
}

/// Presentation and directional semantics stored on a whole qETRC forbid set,
/// rather than on any individual maintenance window.
struct ForbidDisplaySettings: Hashable {
    var different: Bool = true
    var downShow: Bool = false
    var upShow: Bool = false
}

/// qETRC's page-local `config.margins`, kept independent of UI types.
struct DiagramMargins: Equatable {
    var leftWhite = 15
    var rightWhite = 10
    var up = 90
    var down = 90
    var labelWidth = 60
    var mileLabelWidth = 35
    var rulerLabelWidth = 70
    var countLabelWidth = 60
    var left = 220
    var right = 170
    var titleRowHeight = 40
    var firstRowAppend = 15
    var gapBetweenRailways = 150

    init() {}

    init(json: [String: Any]) {
        self.init()
        leftWhite = json["left_white"] as? Int ?? leftWhite
        rightWhite = json["right_white"] as? Int ?? rightWhite
        up = json["up"] as? Int ?? up
        down = json["down"] as? Int ?? down
        labelWidth = json["label_width"] as? Int ?? labelWidth
        mileLabelWidth = json["mile_label_width"] as? Int ?? mileLabelWidth
        rulerLabelWidth = json["ruler_label_width"] as? Int ?? rulerLabelWidth
        countLabelWidth = json["count_label_width"] as? Int ?? countLabelWidth
        left = json["left"] as? Int ?? left
        right = json["right"] as? Int ?? right
        titleRowHeight = json["title_row_height"] as? Int ?? titleRowHeight
        firstRowAppend = json["first_row_append"] as? Int ?? firstRowAppend
        gapBetweenRailways = json["gap_between_railways"] as? Int ?? gapBetweenRailways
    }

    var json: [String: Int] {
        ["left_white": leftWhite, "right_white": rightWhite, "up": up, "down": down,
         "label_width": labelWidth, "mile_label_width": mileLabelWidth,
         "ruler_label_width": rulerLabelWidth, "count_label_width": countLabelWidth,
         "left": left, "right": right, "title_row_height": titleRowHeight,
         "first_row_append": firstRowAppend, "gap_between_railways": gapBetweenRailways]
    }

    func totalLeft(showRulerBar: Bool, showMileBar: Bool) -> Int {
        left - (showRulerBar ? 0 : rulerLabelWidth) - (showMileBar ? 0 : mileLabelWidth)
    }

    func totalRight(showCountBar: Bool) -> Int {
        right - (showCountBar ? 0 : countLabelWidth)
    }
}

struct DiagramPage: Identifiable {
    let id = UUID()
    var name: String
    var railwayNames: [String]
    /// Per-page description persisted by qETRC as `note`.
    var note: String = ""
    var startHour = 0
    var endHour = 24
    /// Core geometry subset of qETRC page Config. These remain page-local,
    /// matching qETRC rather than becoming global UI preferences.
    var secondsPerPixel: Double = 25
    /// qETRC vertical scale: use mileage when positive, otherwise station
    /// running-time coefficients use seconds per pixel.
    var pixelsPerKilometer: Double = 4
    var secondsPerPixelY: Double = 12
    var minutesPerVerticalLine: Double = 10
    var minutesPerVerticalSecond: Double = 30
    var minutesPerVerticalBold: Double = 60
    /// qETRC `dash_as_second_level_vline`: draw secondary time grid as dash.
    var dashSecondLevelVerticalLines: Bool = false
    /// qETRC grid pen widths. They are page-local because pages may present
    /// the same timetable at different visual densities.
    var defaultGridWidth: Double = 1
    var boldGridWidth: Double = 2.5
    /// qETRC `valid_width`: hit-test tolerance in diagram pixels.
    var validWidth: Int = 3
    /// qETRC drawing colors, retained as hex strings to keep the domain model
    /// value-semantic and independent of SwiftUI/AppKit color spaces.
    var gridColorHex: String = "#AAAA7F"
    var textColorHex: String = "#0000FF"
    var backgroundColorHex: String = "#FFFFFF"
    var inverseColors: Bool = false
    /// qETRC `not_show_types`.  This is a page-level drawing choice, not a
    /// global filter, so documents can keep distinct views of the same trains.
    var hiddenCategories: Set<String> = []
    /// qETRC routing-link presentation controls.  The routing itself remains
    /// document data; these values only decide whether its connections render.
    var showLinkLines: Int = 2
    var showNonLocalLinkLines: Bool = true
    var maxLinkLineDuration: Int = 0
    /// qETRC `link_line_label_type`: 0 none, 1 following train name, 2 routing name.
    var linkLineLabelType: Int = 0
    /// qETRC `link_line_color`: 0 follows the source train line, 1 follows
    /// the page text palette.
    var linkLineColor: Int = 0
    /// qETRC's routing-link vertical placement policy.  A floating connector
    /// receives a collision-free lane; otherwise it remains on its station.
    var floatingLinkLine: Bool = true
    var baseLinkHeight: Int = 5
    var stepLinkHeight: Int = 5
    /// qETRC side-table visibility.  These are document drawing settings, not
    /// inspector-only preferences, and therefore must round-trip with a page.
    var showRulerBar: Bool = true
    var showMileBar: Bool = true
    var showCountBar: Bool = true
    /// qETRC label collision policy.  The renderer consumes these values;
    /// they are not view-local state because two pages may intentionally use
    /// different annotation density.
    var avoidLabelOverlap: Bool = true
    /// qETRC fixed label offsets used when automatic collision avoidance is
    /// disabled.  These are deliberately distinct from the stacking policy.
    var startLabelHeight: Int = 30
    var endLabelHeight: Int = 15
    var baseLabelHeight: Int = 15
    var stepLabelHeight: Int = 15
    /// qETRC `train_label_color`: 0 follows the train line, 1 follows the
    /// page text palette.  Keep the raw integer for format compatibility.
    var trainLabelColor: Int = 0
    /// qETRC `train_name_mark_style`: 0 classic endpoint labels, 1 routing-link labels.
    var trainNameMarkStyle: Int = 0
    var showEndTrainName: Bool = true
    var hideStartLabelStarting: Bool = false
    var hideStartLabelNonStarting: Bool = false
    var hideEndLabelTerminal: Bool = false
    var hideEndLabelNonTerminal: Bool = false
    var hideEndLabelLink: Bool = false
    /// qETRC `show_line_in_station`: whether dwell time is drawn as a
    /// horizontal station segment rather than a discontinuity.
    var showLineInStation: Bool = true
    /// qETRC `showFullCheci`; otherwise use the directional alias when one is
    /// available for the rendered direction.
    var showFullTrainName: Bool = false
    /// qETRC `show_time_mark`: 0 hidden, 1 selected train, 2 all trains.
    var showTimeMark: Int = 1
    /// 0 rounds a >=30-second time mark up; 1 floors it.
    var secondRoundOption: Int = 0
    var showStationLevel: Int = 5
    var boldLineLevel: Int = 2
    var preservedPayload: [String: Any] = [:]
    var margins = DiagramMargins()
    /// Qt `minute_mark_gap_pix`: minimum preferred spacing of minute labels.
    var minuteMarkGapPixels: Double = 200
    var configSource: QETRCPageConfigCompatibility.Source? = nil
}

/// Global qETRC `options`. This is deliberately separate from page viewport
/// settings: it governs timetable semantics, including the repeat period.
struct DiagramOptions {
    var maxPassedStations: Int = 3
    var periodHours: Int = 24
    var preservedPayload: [String: Any] = [:]
    /// An unrepresentable period stays in preservedPayload; zero rejects math.
    var preservesMalformedPeriod: Bool = false
}

/// Ordered qETRC `type_regex` rule.  The first matching rule wins, matching
/// TypeManager::fromRegex rather than relying on a fixed built-in prefix list.
struct TrainTypeRule: Hashable, Identifiable {
    let id = UUID()
    var category: String
    var pattern: String
    var passenger: Bool

    func matches(_ number: String) -> Bool {
        (try? NSRegularExpression(pattern: pattern)).map {
            $0.firstMatch(in: number, range: NSRange(number.startIndex..., in: number)) != nil
        } ?? false
    }
}

/// Value-semantic subset of qETRC TypeManager's `default_colors` and
/// `line_styles`.  Style `0` is Qt NoPen; `1...5` map to drawn pen styles.
struct TrainTypeStyle: Hashable {
    var colorHex: String
    var lineStyle: Int
    var lineWidth: Double
}

/// qETRC `tag_manager.tags` contains definitions even when no train uses them.
struct TrainTagDefinition: Identifiable {
    var id: String { name }
    var name: String
    var note: String = ""
    var preservedPayload: [String: Any] = [:]
}

struct RoutingEntry: Identifiable, Hashable {
    let id = UUID()
    var trainNumber: String
    var link: Bool
    var virtual: Bool
    /// Qt stores these only for virtual routing nodes; real train nodes
    /// derive their terminals from the bound train.
    var startStation: String = ""
    var endStation: String = ""
}

struct TrainRouting: Identifiable {
    let id = UUID()
    var name: String
    var model: String
    var owner: String
    var note: String
    var entries: [RoutingEntry]
    var preservedPayload: [String: Any] = [:]
}

struct TrainPath: Identifiable {
    let id = UUID()
    var name: String
    var note: String
    var startStation: String = ""
    var segments: [TrainPathSegment] = []
    var rulers: [PathRuler] = []
    /// One authoritative association list. Names are wire references until they
    /// can be resolved uniquely; resolved entries retain object identity.
    var trainReferences: [PathTrainReference]
    var trainNumbers: [String] {
        get { trainReferences.map(\.wireName) }
        set { trainReferences = newValue.map(PathTrainReference.named) }
    }
    var valid: Bool
    var preservedPayload: [String: Any] = [:]

    init(name: String, note: String, startStation: String = "", segments: [TrainPathSegment] = [],
         rulers: [PathRuler] = [], trainNumbers: [String], valid: Bool, preservedPayload: [String: Any] = [:]) {
        self.name = name; self.note = note; self.startStation = startStation
        self.segments = segments; self.rulers = rulers
        self.trainReferences = trainNumbers.map(PathTrainReference.named)
        self.valid = valid; self.preservedPayload = preservedPayload
    }
}

/// A directed section of a multi-railway train path.  These keys map directly
/// to qETRC's `TrainPathSeg` JSON representation.
struct TrainPathSegment: Identifiable, Hashable {
    let id = UUID()
    var railwayReference: PathRailwayReference
    var railwayName: String {
        get { railwayReference.wireName }
        set { railwayReference = .named(newValue) }
    }
    var endStation: String
    /// qETRC direction enum (0/1); retained as an integer for exact exchange.
    var direction: Int = 0
    var mileage: Double = 0
    var preservedPayload: [String: Any] = [:]

    init(railwayName: String, endStation: String, direction: Int = 0, mileage: Double = 0,
         preservedPayload: [String: Any] = [:], railwayReference: PathRailwayReference? = nil) {
        self.railwayReference = railwayReference ?? .named(railwayName)
        self.endStation = endStation; self.direction = direction; self.mileage = mileage
        self.preservedPayload = preservedPayload
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.railwayReference == rhs.railwayReference && lhs.endStation == rhs.endStation
            && lhs.direction == rhs.direction && lhs.mileage == rhs.mileage
            && NSDictionary(dictionary: lhs.preservedPayload).isEqual(to: rhs.preservedPayload)
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(id); hasher.combine(railwayReference); hasher.combine(endStation)
        hasher.combine(direction); hasher.combine(mileage)
        hasher.combine(NSDictionary(dictionary: preservedPayload).hash)
    }
}

/// A named set of rulers, one reference per path section.
struct PathRuler: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var rulerNames: [String]
}

struct TimetableStop: Hashable, Codable {
    var station: String
    var arrivalTime: RecordedTrainTime
    var departureTime: RecordedTrainTime
    /// Legacy UI projections only. There is no separately stored minute/second.
    /// -1 is deliberately not midnight. Business code must use the clock APIs.
    var arrival: Int {
        get { arrivalTime.seconds.map { Int($0 / 60) } ?? -1 }
        set { arrivalTime = Self.replacingMinutes(of: arrivalTime, with: newValue) }
    }
    var departure: Int {
        get { departureTime.seconds.map { Int($0 / 60) } ?? -1 }
        set { departureTime = Self.replacingMinutes(of: departureTime, with: newValue) }
    }
    var arrivalSecond: Int {
        get { arrivalTime.seconds.map { Int($0 % 60) } ?? -1 }
        set { arrivalTime = Self.replacingSecond(of: arrivalTime, with: newValue) }
    }
    var departureSecond: Int {
        get { departureTime.seconds.map { Int($0 % 60) } ?? -1 }
        set { departureTime = Self.replacingSecond(of: departureTime, with: newValue) }
    }
    /// Whether passengers/freight are handled at this stop (qETRC `business`).
    var business: Bool = false
    /// Assigned platform/track (qETRC `track`).
    var track: String = ""
    /// Operational note attached to this stop (qETRC `note`).
    var note: String = ""

    init(station: String, arrivalTime: RecordedTrainTime, departureTime: RecordedTrainTime,
         business: Bool = false, track: String = "", note: String = "") {
        self.station = station; self.arrivalTime = arrivalTime; self.departureTime = departureTime
        self.business = business; self.track = track; self.note = note
    }

    init(station: String, arrival: Int, departure: Int, arrivalSecond: Int = 0, departureSecond: Int = 0,
         business: Bool = false, track: String = "", note: String = "") {
        self.init(station: station,
                  arrivalTime: .init(TrainTimeValue(hours: 0, minutes: Int64(arrival), seconds: Int64(arrivalSecond)) ?? .unknown),
                  departureTime: .init(TrainTimeValue(hours: 0, minutes: Int64(departure), seconds: Int64(departureSecond)) ?? .unknown),
                  business: business, track: track, note: note)
    }

    var hasKnownTimes: Bool { arrivalTime.clock != nil && departureTime.clock != nil }
    var hasStop: Bool { hasKnownTimes && arrivalTime.seconds != departureTime.seconds }

    private static func replacingMinutes(of time: RecordedTrainTime, with minutes: Int) -> RecordedTrainTime {
        guard let old = time.seconds,
              let value = TrainTimeValue(hours: 0, minutes: Int64(minutes), seconds: old % 60) else { return time }
        return time.replacingClock(value)
    }
    private static func replacingSecond(of time: RecordedTrainTime, with second: Int) -> RecordedTrainTime {
        guard let old = time.seconds, (0...59).contains(second),
              let value = TrainTimeValue(hours: 0, minutes: old / 60, seconds: Int64(second)) else { return time }
        return time.replacingClock(value)
    }
}

struct Train: Identifiable {
    let id = UUID()
    /// qETRC `checi[0]`, the canonical/full train number used by references.
    var number: String
    /// qETRC `checi[1]`, the direction-specific down-train display name.
    var downNumber: String = ""
    /// qETRC `checi[2]`, the direction-specific up-train display name.
    var upNumber: String = ""
    var category: String
    /// qETRC TrainPassenger enum: 0 freight, 1 derive from type, 2 passenger.
    var passenger: Int = TrainPassenger.automatic.rawValue
    /// Transitional typed view. Keep unknown raw values intact for round trips.
    var passengerMode: TrainPassenger? { TrainPassenger(rawValue: passenger) }
    var origin: String
    var destination: String
    var color: Color
    var colorHex: String? = nil
    /// qETRC UI pen width; zero means use the type/default width.
    var lineWidth: Double = 0
    /// Qt pen style enum: 0 no pen, 1 solid, 2 dash, 3 dot, 4 dash-dot, 5 dash-dot-dot.
    var lineStyle: Int = 1
    var visible = true
    /// qETRC `autoItem`: whether the diagram line is automatically generated.
    /// Manual item geometry is retained in `preservedPayload` until that rendering
    /// mode has a native counterpart, but the flag itself must round-trip exactly.
    var autoItem = true
    var stops: [TimetableStop]
    var tags: [String] = []
    var preservedPayload: [String: Any] = [:]

    var summary: String { "\(origin) → \(destination)" }
    var allNumbers: [String] { [number, downNumber, upNumber].filter { !$0.isEmpty } }
}

struct Railway: Identifiable {
    let id = UUID()
    var name: String
    var stations: [Station]
    var rulers: [Ruler] = []
    /// Name of qETRC's selected ordinate ruler.  When present it defines the
    /// vertical running-time scale instead of physical mileage.
    var ordinateRulerName: String? = nil
    var forbids: [ForbidWindow] = []
    var forbidSettings: [String: ForbidDisplaySettings] = [:]
    var preservedPayload: [String: Any] = [:]
}

struct DiagramDocument {
    var title: String
    var railways: [Railway]
    var pages: [DiagramPage]
    var trains: [Train]
    var options = DiagramOptions()
    var typeRules: [TrainTypeRule] = []
    var typeStyles: [String: TrainTypeStyle] = [:]
    var tagDefinitions: [TrainTagDefinition] = []
    var savedFilters: [SavedTrainFilter] = []
    var routings: [TrainRouting] = []
    var paths: [TrainPath] = []
    var routingStorageKey = "circuits"
    var note: String = ""
    var version = "SwiftUI"
    /// Narrow codec provenance. Keeps inherited style values out of serialized config.
    var typeConfigSource: QETRCTypeConfigCompatibility.Source? = nil
    /// Unknown keys are retained so opening and saving an existing qETRC file does
    /// not discard settings that the native app has not implemented yet.
    var preservedPayload: [String: Any] = [:]

    var railway: Railway {
        get { railways.first ?? Railway(name: "未命名线路", stations: []) }
        set { if railways.isEmpty { railways = [newValue] } else { railways[0] = newValue } }
    }
}

enum QETRCFileDecoder {
    enum DecodeError: LocalizedError, Equatable {
        case emptyDocument
        case unsupportedForbidSet
        var errorDescription: String? {
            switch self {
            case .emptyDocument:return "运行图 JSON 为空或根对象无效。"
            case .unsupportedForbidSet:return "天窗扩展版本未知或数据不完整。为避免丢失精确边界，本次拒绝加载；原文件保持不变。"
            }
        }
    }

    /// Imports the pyETRC/qETRC JSON dialect, including multi-line pages.
    static func decode(_ data: Data, fallbackName: String) throws -> DiagramDocument {
        try decodeWithDiagnostics(data, fallbackName: fallbackName).document
    }

    /// Opt-in diagnostic API; the existing document-only API remains compatible.
    static func decodeWithDiagnostics(_ data: Data, fallbackName: String) throws -> QETRCImportResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], !root.isEmpty else {
            throw DecodeError.emptyDocument
        }
        var diagnostics: [ImportDiagnostic] = []
        let typeConfig = try QETRCTypeConfigCompatibility.read(root, diagnostics: &diagnostics)
        var rawLines: [[String: Any]] = []
        if let line = root["line"] as? [String: Any], !line.isEmpty { rawLines.append(line) }
        rawLines += root["lines"] as? [[String: Any]] ?? []
        // Never let a future or damaged native set extension fall back to the
        // approximate Qt projection and then silently overwrite exact data.
        for line in rawLines {
            for key in ["forbid","forbid2"] {
                guard let payload=line[key] as? [String:Any] else{continue}
                var nodes=payload["nodes"] as? [[String:Any]] ?? []
                if let raw=payload["qetrc_mac_legacy_settings"] {
                    guard let ext=raw as? [String:Any],integer(ext["version"])==1,
                          let exact=ext["exact_nodes"] as? [[String:Any]],
                          ext["different"] is Bool,ext["downShow"] is Bool,ext["upShow"] is Bool,
                          Set(ext.keys).isSubset(of:["version","exact_nodes","different","downShow","upShow","old_reader_unsupported"]) else{throw DecodeError.unsupportedForbidSet}
                    nodes=exact
                }
                for node in nodes where payload["qetrc_mac_legacy_settings"] != nil || node["qetrc_mac_four_clock"] != nil {
                    guard node["fazhan"] is String,node["daozhan"] is String,
                          minutes(node["begin"] as? String) != nil,minutes(node["end"] as? String) != nil else{throw DecodeError.unsupportedForbidSet}
                }
            }
        }
        let rawOptions = (root["options"] as? [String: Any]) ?? (root["config"] as? [String: Any]) ?? [:]
        let parsedPeriod = integer(rawOptions["period_hours"])
        let periodHours = rawOptions["period_hours"] == nil ? 24 : parsedPeriod ?? 0
        let railways = rawLines.enumerated().map { index, line in decodeRailway(line, periodHours:periodHours, fallbackName: index == 0 ? fallbackName : "线路 \(index + 1)") }
        for railway in railways where railway.forbids.contains(where: { $0.unknownFourClockPayload != nil }) {
            diagnostics.append(.init(severity: .warning, code: .unsupportedForbidEnvelope, path: "$.line", message: "\(railway.name) 含未知四时刻天窗扩展；保留原数据，禁止按未知边界自动排图。"))
        }
        let palette: [Color] = [.blue, .red, .green, .orange, .purple, .pink, .teal, .indigo]
        let rawTrains = root["trains"] as? [[String: Any]] ?? []
        let decodedTrains = rawTrains.enumerated().compactMap { index, item -> (sourceIndex: Int, train: Train)? in
            let names = item["checi"] as? [String] ?? []
            guard let number = names.first(where: { !$0.isEmpty }) else {
                diagnostics.append(.init(severity: .warning, code: .skippedTrain, path: "$.trains[\(index)].checi", message: "列车缺少可用车次，沿用现有规则跳过；保存会省略该记录。"))
                return nil
            }
            let rawStops = item["timetable"] as? [[String: Any]] ?? []
            let stops = rawStops.enumerated().compactMap { stopIndex, stop -> TimetableStop? in
                let path = "$.trains[\(index)].timetable[\(stopIndex)]"
                guard let station = stop["zhanming"] as? String else {
                    diagnostics.append(.init(severity: .warning, code: .skippedTimetableStop, path: "\(path).zhanming", message: "时刻表记录缺少站名，沿用现有规则跳过；保存会省略该记录。"))
                    return nil
                }
                let arrival = RecordedTrainTime.imported(stop["ddsj"])
                let departure = RecordedTrainTime.imported(stop["cfsj"])
                if arrival.clock == nil {
                    diagnostics.append(.init(severity: .warning, code: .defaultedTime, path: "\(path).ddsj", message: arrival.isInvalid ? "到达时间非法；保留原始字段，禁止作为午夜参与计算，原始来源受保护。" : "到达时间未声明；保留原始字段，不推断为午夜。"))
                }
                if departure.clock == nil {
                    diagnostics.append(.init(severity: .warning, code: .defaultedTime, path: "\(path).cfsj", message: departure.isInvalid ? "出发时间非法；保留原始字段，禁止作为午夜参与计算，原始来源受保护。" : "出发时间未声明；保留原始字段，不复制到达时间。"))
                }
                for (name, time) in [("ddsj", arrival), ("cfsj", departure)] where time.hasNonstandardOriginal {
                    diagnostics.append(.init(severity: .warning, code: .nonstandardTime, path: "\(path).\(name)", message: "按官方宽松规则解释的非标准时间；保留原文并保护来源，仅显式修改后替换。"))
                }
                return TimetableStop(station: station, arrivalTime: arrival, departureTime: departure,
                                     business: stop["business"] as? Bool ?? false,
                                     track: stop["track"] as? String ?? "",
                                     note: stop["note"] as? String ?? "")
            }
            let ui = item["UI"] as? [String: Any]
            let passenger = item["passenger"] == nil ? TrainPassenger.automatic.rawValue : Int(QETRCFileDecoder.number(item["passenger"]))
            if TrainPassenger(rawValue: passenger) == nil {
                diagnostics.append(.init(severity: .warning, code: .unknownPassenger, path: "$.trains[\(index)].passenger", message: "未知客货属性值 \(passenger)，保留原整数，不强制转换为已知枚举。"))
            }
            let train = Train(number: number, downNumber: names.count > 1 ? names[1] : "", upNumber: names.count > 2 ? names[2] : "", category: item["type"] as? String ?? "未分类", passenger: passenger,
                         // Qt keeps undeclared terminals empty. Timetable bounds
                         // do not necessarily describe the train's actual route.
                         origin: item["sfz"] as? String ?? "",
                         destination: item["zdz"] as? String ?? "",
                         color: Color(hex: ui?["Color"] as? String) ?? palette[index % palette.count], colorHex: ui?["Color"] as? String,
                         lineWidth: QETRCFileDecoder.number(ui?["LineWidth"]), lineStyle: Int(QETRCFileDecoder.number(ui?["LineStyle"], default: 1)),
                         visible: item["shown"] as? Bool ?? true, autoItem: item["autoItem"] as? Bool ?? true, stops: stops,
                         tags: item["tags"] as? [String] ?? [], preservedPayload: item)
            return (index, train)
        }
        var trains = decodedTrains.map(\.train)
        let rawPages = root["pages"] as? [[String: Any]] ?? []
        // Qt's createDefaultPage uses the Diagram's effective configuration.
        // Route absent/empty pages through the same parser and provenance as
        // an inherited page, rather than materializing independent defaults.
        let pageInputs: [[String: Any]] = rawPages.isEmpty
            ? [["name": "默认运行图", "railways": railways.isEmpty ? [fallbackName] : railways.map(\.name)]]
            : rawPages
        let pages = pageInputs.enumerated().map { index, page in
            let resolved = QETRCPageConfigCompatibility.read(page: page, root: root)
            let config = resolved.effective
            var result = DiagramPage(name: page["name"] as? String ?? "运行图 \(index + 1)",
                               railwayNames: page["railways"] as? [String] ?? railways.map(\.name),
                               note: page["note"] as? String ?? "",
                               startHour: config["start_hour"] as? Int ?? 0,
                               endHour: config["end_hour"] as? Int ?? 24, secondsPerPixel: number(config["seconds_per_pix"], default: 25),
                               pixelsPerKilometer: number(config["pixels_per_km"], default: 4),
                               secondsPerPixelY: number(config["seconds_per_pix_y"], default: 12),
                               minutesPerVerticalLine: number(config["minutes_per_vertical_line"], default: 10),
                               minutesPerVerticalSecond: number(config["minutes_per_vertical_second"], default: 30),
                               minutesPerVerticalBold: number(config["minutes_per_vertical_bold"], default: 60),
                               dashSecondLevelVerticalLines: config["dash_as_second_level_vline"] as? Bool ?? false,
                               defaultGridWidth: number(config["default_grid_width"], default: 1),
                               boldGridWidth: number(config["bold_grid_width"], default: 2.5),
                               validWidth: config["valid_width"] as? Int ?? 3,
                               gridColorHex: config["grid_color"] as? String ?? "#AAAA7F",
                               textColorHex: config["text_color"] as? String ?? "#0000FF",
                               backgroundColorHex: config["background_color"] as? String ?? "#FFFFFF",
                               inverseColors: config["inverse_color"] as? Bool ?? false,
                               hiddenCategories: Set(config["not_show_types"] as? [String] ?? []),
                               showLinkLines: config["show_link_line"] as? Int ?? 2,
                               showNonLocalLinkLines: config["show_non_local_link_lines"] as? Bool ?? true,
                               maxLinkLineDuration: config["max_link_line_duration"] as? Int ?? 0,
                               linkLineLabelType: config["link_line_label_type"] as? Int ?? 0,
                               linkLineColor: config["link_line_color"] as? Int ?? 0,
                               floatingLinkLine: config["floating_link_line"] as? Bool ?? true,
                               baseLinkHeight: config["base_link_height"] as? Int ?? 5,
                               stepLinkHeight: config["step_link_height"] as? Int ?? 5,
                               showRulerBar: config["show_ruler_bar"] as? Bool ?? true,
                               showMileBar: config["show_mile_bar"] as? Bool ?? true,
                               showCountBar: config["show_count_bar"] as? Bool ?? true,
                               avoidLabelOverlap: config["avoid_cover"] as? Bool ?? true,
                               startLabelHeight: config["start_label_height"] as? Int ?? 30,
                               endLabelHeight: config["end_label_height"] as? Int ?? 15,
                               baseLabelHeight: config["base_label_height"] as? Int ?? 15,
                               stepLabelHeight: config["step_label_height"] as? Int ?? 15,
                               trainLabelColor: config["train_label_color"] as? Int ?? 0,
                               trainNameMarkStyle: config["train_name_mark_style"] as? Int ?? 0,
                               showEndTrainName: config["end_label_checi"] as? Bool ?? true,
                               hideStartLabelStarting: config["hide_start_label_starting"] as? Bool ?? false,
                               hideStartLabelNonStarting: config["hide_start_label_non_starting"] as? Bool ?? false,
                               hideEndLabelTerminal: config["hide_end_label_terminal"] as? Bool ?? false,
                               hideEndLabelNonTerminal: config["hide_end_label_non_terminal"] as? Bool ?? false,
                               hideEndLabelLink: config["hide_end_label_link"] as? Bool ?? false,
                               showLineInStation: config["show_line_in_station"] as? Bool ?? true,
                               showFullTrainName: config["showFullCheci"] as? Bool ?? false,
                               showTimeMark: config["show_time_mark"] as? Int ?? 1,
                               secondRoundOption: config["second_round_option"] as? Int ?? 0,
                               showStationLevel: config["show_station_level"] as? Int ?? 5,
                               boldLineLevel: config["bold_line_level"] as? Int ?? 2,
                               preservedPayload: page,
                               margins: DiagramMargins(json: config["margins"] as? [String: Any] ?? [:]),
                               minuteMarkGapPixels: config["minute_mark_gap_pix"] == nil ? 200 : number(config["minute_mark_gap_pix"]))
            var baselinePage = result
            baselinePage.preservedPayload["config"] = config
            result.configSource = .init(baseline: QETRCFileEncoder.pagePayload(baselinePage)["config"] as? [String: Any] ?? [:], inheritedConfig: resolved.inherited)
            return result
        }
        let usableRailways = railways.isEmpty ? [Railway(name: fallbackName, stations: [])] : railways
        let routingStorageKey = root["routings"] != nil ? "routings" : "circuits"
        let rawRoutings = (root[routingStorageKey] as? [[String: Any]]) ?? []
        let routings = rawRoutings.map { routing in
            let entries = (routing["order"] as? [[String: Any]] ?? []).compactMap { entry -> RoutingEntry? in
                guard let number = entry["checi"] as? String, !number.isEmpty else { return nil }
                return RoutingEntry(trainNumber: number, link: entry["link"] as? Bool ?? true,
                                    virtual: entry["virtual"] as? Bool ?? false,
                                    startStation: entry["start"] as? String ?? "",
                                    endStation: entry["end"] as? String ?? "")
            }
            return TrainRouting(name: routing["name"] as? String ?? "未命名交路", model: routing["model"] as? String ?? "",
                                owner: routing["owner"] as? String ?? "", note: routing["note"] as? String ?? "", entries: entries, preservedPayload: routing)
        }
        let paths = (root["paths"] as? [[String: Any]] ?? []).map { path in
            let segments = (path["segments"] as? [[String: Any]] ?? []).map {
                TrainPathSegment(railwayName: $0["rail_name"] as? String ?? "", endStation: $0["end_station"] as? String ?? "", direction: Int(number($0["dir"])), mileage: number($0["mile"]), preservedPayload: $0)
            }
            let rulers = (path["rulers"] as? [[String: Any]] ?? []).map { ruler in
                let names = (ruler["segments"] as? [[String: Any]] ?? []).map { $0["ruler_name"] as? String ?? "" }
                return PathRuler(name: ruler["name"] as? String ?? "未命名径路标尺", rulerNames: Array(names.prefix(segments.count)) + Array(repeating: "", count: max(0, segments.count - names.count)))
            }
            return TrainPath(name: path["name"] as? String ?? "未命名径路", note: path["note"] as? String ?? "",
                      startStation: path["start_station"] as? String ?? "", segments: segments, rulers: rulers,
                      trainNumbers: path["trains"] as? [String] ?? [], valid: path["valid"] as? Bool ?? false, preservedPayload: path)
        }
        var typeRules = (typeConfig["type_regex"] as? [[Any]] ?? []).compactMap { item -> TrainTypeRule? in
            guard item.count >= 2, let category = item[0] as? String, let pattern = item[1] as? String, !category.isEmpty else { return nil }
            return TrainTypeRule(category: category, pattern: pattern, passenger: item.count > 2 ? (item[2] as? Bool ?? false) : false)
        }
        let resolvedTypes = QETRCTypeConfigCompatibility.resolve(fields: typeConfig, config: root["config"] as? [String: Any] ?? [:], rules: typeRules, categories: trains.map(\.category))
        typeRules = resolvedTypes.rules
        let typeStyles = resolvedTypes.styles
        for index in trains.indices {
            let item = rawTrains[decodedTrains[index].sourceIndex]
            let ui = item["UI"] as? [String: Any] ?? [:]
            guard let style = typeStyles[trains[index].category] ?? typeStyles["default"] else { continue }
            if ui["Color"] == nil {
                trains[index].color = Color(hex: style.colorHex) ?? trains[index].color
                trains[index].colorHex = style.colorHex
            }
            // Qt resolves an explicit UI pen's width against the type pen,
            // while an omitted style on that pen defaults to SolidLine.
            if ui["LineWidth"] == nil || trains[index].lineWidth == 0 { trains[index].lineWidth = style.lineWidth }
            if ui["LineStyle"] == nil { trains[index].lineStyle = ui.isEmpty ? style.lineStyle : 1 }
        }
        let options = DiagramOptions(maxPassedStations: integer(rawOptions["max_passed_stations"]) ?? 3,
                                     periodHours: periodHours,
                                     preservedPayload: rawOptions,
                                     preservesMalformedPeriod: rawOptions["period_hours"] != nil && parsedPeriod == nil)
        if TrainTimeCalculations.periodSeconds(periodHours) == nil {
            diagnostics.append(.init(severity: .warning, code: .invalidTimePeriod, path: "$.options.period_hours", message: "运行图周期无效；原始字段已保留，依赖周期的计算被拒绝。"))
        }
        let rawTagManager = root["tag_manager"] as? [String: Any] ?? [:]
        let savedFilters = (root["filters"] as? [[String: Any]] ?? []).map(SavedTrainFilter.init(json:))
        var tagDefinitions = (rawTagManager["tags"] as? [[String: Any]] ?? []).compactMap { payload -> TrainTagDefinition? in
            guard let name = payload["name"] as? String, !name.isEmpty else { return nil }
            return TrainTagDefinition(name: name, note: payload["note"] as? String ?? "", preservedPayload: payload)
        }
        for name in Set(trains.flatMap(\.tags)).sorted() where !tagDefinitions.contains(where: { $0.name == name }) {
            tagDefinitions.append(TrainTagDefinition(name: name))
        }
        var document = DiagramDocument(title: usableRailways.first?.name ?? fallbackName, railways: usableRailways,
                               pages: pages,
                               trains: trains, options: options, typeRules: typeRules, typeStyles: typeStyles, tagDefinitions: tagDefinitions,
                               savedFilters: savedFilters,
                               routings: routings, paths: paths, routingStorageKey: routingStorageKey, note: root["markdown"] as? String ?? "",
                               version: root["qetrc_version"] as? String ?? "SwiftUI",
                               typeConfigSource: .init(fields: typeConfig, rules: typeRules, styles: typeStyles, requiresDetachment: resolvedTypes.requiresDetachment), preservedPayload: root)
        document.resolvePathReferences()
        for (pathIndex, path) in document.paths.enumerated() {
            for (referenceIndex, reference) in path.trainReferences.enumerated() {
                if case .unresolved(let name, _) = reference {
                    let count = document.trains.filter { $0.number == name }.count
                    diagnostics.append(.init(severity: .warning,
                        code: count > 1 ? .ambiguousBindingReference : .unresolvedBindingReference,
                        path: "$.paths[\(pathIndex)].trains[\(referenceIndex)]",
                        message: "径路引用[\(name)]不能唯一解析；原始引用已保留，禁止推测关联。"))
                }
            }
            for (segmentIndex, segment) in path.segments.enumerated() {
                if case .unresolved(let name, _) = segment.railwayReference {
                    diagnostics.append(.init(severity: .warning, code: .unresolvedBindingReference,
                        path: "$.paths[\(pathIndex)].segments[\(segmentIndex)].rail_name",
                        message: "径路线路引用[\(name)]不能唯一解析；原始引用已保留。"))
                }
            }
        }
        return QETRCImportResult(document: document, diagnostics: diagnostics)
    }

    private static func decodeRailway(_ line: [String: Any], periodHours:Int, fallbackName: String) -> Railway {
        let rawStations = line["stations"] as? [[String: Any]] ?? []
        let stations = rawStations.compactMap { item -> Station? in
            guard let name = item["zhanming"] as? String else { return nil }
            return Station(name: name, kilometer: number(item["licheng"]), tracks: item["tracks"] as? [String] ?? [], passenger: item["passenger"] as? Bool, freight: item["freight"] as? Bool, level: (item["dengji"] as? NSNumber)?.intValue, counter: item["counter"] as? Double ?? (item["counter"] as? NSNumber)?.doubleValue, visible: item["show"] as? Bool, prevSingle: item["prevSingle"] as? Bool, direction: (item["direction"] as? NSNumber)?.intValue, preservedPayload: item)
        }
        let rulers = (line["rulers"] as? [[String: Any]] ?? []).map { ruler in
            Ruler(name: ruler["name"] as? String ?? "未命名标尺", intervals: (ruler["nodes"] as? [[String: Any]] ?? []).compactMap { node in
                guard let from = node["fazhan"] as? String, let to = node["daozhan"] as? String else { return nil }
                return RulerInterval(from: from, to: to, runtime: Int(number(node["interval"])), startAllowance: Int(number(node["start"])), stopAllowance: Int(number(node["stop"])))
            }, different: ruler["different"] as? Bool ?? true, preservedPayload: ruler)
        }
        let rawForbids = [("综合维修", line["forbid"] as? [String: Any]), ("综合施工", line["forbid2"] as? [String: Any])]
        let forbidSettings = Dictionary(uniqueKeysWithValues: rawForbids.compactMap { name, payload -> (String, ForbidDisplaySettings)? in
            guard let payload else { return nil }
            let ext=payload["qetrc_mac_legacy_settings"] as? [String: Any]
            let source=integer(ext?["version"])==1 ? (ext ?? payload):payload
            return (name, ForbidDisplaySettings(different: source["different"] as? Bool ?? true,
                                                downShow: source["downShow"] as? Bool ?? false,
                                                upShow: source["upShow"] as? Bool ?? false))
        })
        let forbids = rawForbids.flatMap { name, payload in
            let ext=payload?["qetrc_mac_legacy_settings"] as? [String:Any]
            let nodes=integer(ext?["version"])==1 ? (ext?["exact_nodes"] as? [[String:Any]] ?? payload?["nodes"] as? [[String:Any]] ?? []):(payload?["nodes"] as? [[String:Any]] ?? [])
            return nodes.compactMap { node -> ForbidWindow? in
                if integer(ext?["version"])==1,node["qetrc_mac_projection_only"] as? Bool == true {return nil}
                guard let from = node["fazhan"] as? String, let to = node["daozhan"] as? String,
                      let start = minutes(node["begin"] as? String), let end = minutes(node["end"] as? String) else { return nil }
                var window = ForbidWindow(name: name, from: from, to: to, start: start, end: end)
                window.sharedLegacy=node["qetrc_mac_shared"] as? Bool == true
                if node["qetrc_mac_four_clock"] == nil,
                   let a=clockParts(node["begin"] as? String),let b=clockParts(node["end"] as? String),
                   a.second != 0 || b.second != 0 {
                    let x=Int64(start*60+a.second),y=Int64(end*60+b.second)
                    if let period=TrainTimeCalculations.periodSeconds(periodHours),
                       let exact=FourClockEnvelope.manual(x,y,x,y,period:period),exact.conservativeQt != nil {
                        window.fourClock=exact
                        window.sharedLegacy=forbidSettings[name]?.different==false
                    } else {window.unknownFourClockPayload=Data("null".utf8)}
                }
                if let raw = node["qetrc_mac_four_clock"] {
                    if let ext = raw as? [String: Any], integer(ext["version"]) == 1,
                       let fs = integer(ext["from_start"]), let fe = integer(ext["from_end"]),
                       let ts = integer(ext["to_start"]), let te = integer(ext["to_end"]),
                       let period = integer(ext["period"]),
                       let envelope = FourClockEnvelope(fromStart: Int64(fs), fromEnd: Int64(fe), toStart: Int64(ts), toEnd: Int64(te), period: Int64(period)),
                       let fallback = envelope.conservativeQt {
                        window.fourClock = envelope
                        window.start = Int(fallback.begin / 60); window.end = Int(fallback.end / 60)
                    } else {
                        window.unknownFourClockPayload = try? JSONSerialization.data(withJSONObject: raw, options: [.fragmentsAllowed, .sortedKeys])
                    }
                }
                return window
            }
        }
        let ordinate = (line["ordinate"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return Railway(name: line["name"] as? String ?? fallbackName, stations: stations, rulers: rulers, ordinateRulerName: ordinate, forbids: forbids, forbidSettings: forbidSettings, preservedPayload: line)
    }

    static func minutes(_ value: String?) -> Int? {
        clockParts(value)?.minutes
    }

    static func clockParts(_ value: String?) -> (minutes: Int, second: Int)? {
        guard let value else { return nil }
        guard let seconds = QETRCTimeCompatibility.parseASCII(value).value?.secondsSinceStart else { return nil }
        return (Int(seconds / 60), Int(seconds % 60))
    }

    private static func number(_ value: Any?) -> Double { (value as? NSNumber)?.doubleValue ?? value as? Double ?? 0 }
    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, String(cString: number.objCType) != "c" else { return nil }
        if let integer = Int(number.stringValue) { return integer }
        guard let exact = Decimal(string: number.stringValue),
              let candidate = Int(exactly: number.doubleValue), Decimal(candidate) == exact else { return nil }
        return candidate
    }
    private static func number(_ value: Any?, default defaultValue: Double) -> Double {
        guard let value else { return defaultValue }
        return number(value)
    }
}

enum QETRCFileEncoder {
    static func encode(_ document: DiagramDocument, pretty: Bool = true) throws -> Data {
        for path in document.paths {
            for segment in path.segments {
                switch segment.railwayReference {
                case .named: break
                case .unresolved(let name, _):
                    if document.railways.filter({ $0.name == name }).count == 1 { throw BindingWriteError.unrepresentableReference(name) }
                case .resolved(let id, let original):
                    guard let railway = document.railways.first(where: { $0.id == id }),
                          document.railways.filter({ $0.name == railway.name }).count == 1 else {
                        throw BindingWriteError.unrepresentableReference(original)
                    }
                }
            }
            for reference in path.trainReferences {
                if case .unresolved(let name, _) = reference,
                   document.trains.filter({ $0.number == name }).count == 1 {
                    // Qt has no wire marker for a deliberately unresolved name.
                    // Writing it now would reconnect on reopen. Refuse instead.
                    throw BindingWriteError.unrepresentableReference(name)
                }
                if case .resolved(let id, let original, _) = reference {
                    guard let train = document.trains.first(where: { $0.id == id }),
                          document.trains.filter({ $0.number == train.number }).count == 1 else {
                        throw BindingWriteError.unrepresentableReference(original)
                    }
                }
            }
        }
        var root = document.preservedPayload
        root["qetrc_version"] = document.version
        root["markdown"] = document.note
        let encodedLines = document.railways.map(railwayPayload)
        for line in encodedLines {
            for key in ["forbid","forbid2"] {
                if let group=line[key] as? [String:Any],let ext=group["qetrc_mac_legacy_settings"] as? [String:Any],
                   ext["old_reader_unsupported"] as? Bool == true {
                    throw EncodingError.invalidValue(key,.init(codingPath:[],debugDescription:"天窗无法安全投影至旧格式（可能全天封锁），未保存。"))
                }
            }
        }
        root["line"] = encodedLines.first ?? railwayPayload(nil)
        root["lines"] = Array(encodedLines.dropFirst())
        root["trains"] = document.trains.map { trainPayload($0, typeStyles: document.typeStyles, originalStyles: document.typeConfigSource?.styles ?? [:]) }
        QETRCTypeConfigCompatibility.write(rules: document.typeRules, styles: document.typeStyles, source: document.typeConfigSource, into: &root)
        var tagManager = root["tag_manager"] as? [String: Any] ?? [:]
        var allTagDefinitions = document.tagDefinitions
        for name in Set(document.trains.flatMap(\.tags)).sorted() where !allTagDefinitions.contains(where: { $0.name == name }) {
            allTagDefinitions.append(TrainTagDefinition(name: name))
        }
        tagManager["tags"] = allTagDefinitions.map { definition -> [String: Any] in
            var payload = definition.preservedPayload
            payload["name"] = definition.name
            payload["note"] = definition.note
            return payload
        }
        root["tag_manager"] = tagManager
        root["filters"] = document.savedFilters.map(\.json)
        root[document.routingStorageKey] = document.routings.map { routing -> [String: Any] in
            var payload = routing.preservedPayload
            payload["name"] = routing.name; payload["model"] = routing.model; payload["owner"] = routing.owner; payload["note"] = routing.note
            payload["order"] = routing.entries.map { entry in
                ["checi": entry.trainNumber, "link": entry.link, "virtual": entry.virtual,
                 "start": entry.virtual ? entry.startStation : "",
                 "end": entry.virtual ? entry.endStation : ""] as [String: Any]
            }
            return payload
        }
        root["paths"] = document.paths.map { path -> [String: Any] in
            var payload = path.preservedPayload
            let validated = TrainRailwayBinding.validate(path: path, railways: document.railways)
            payload["name"] = path.name; payload["note"] = path.note; payload["start_station"] = path.startStation; payload["trains"] = path.serializedTrainNames(in: document.trains); payload["valid"] = validated.isValid
            payload["segments"] = path.segments.enumerated().map { index, segment -> [String: Any] in
                var value = segment.preservedPayload
                value["rail_name"] = segment.serializedRailwayName(in: document.railways); value["end_station"] = segment.endStation
                value["dir"] = validated.segments[index].direction; value["mile"] = validated.segments[index].mileage ?? segment.mileage
                return value
            }
            payload["rulers"] = path.rulers.map { ["name": $0.name, "segments": $0.rulerNames.map { ["ruler_name": $0] }] }
            return payload
        }
        var options = document.options.preservedPayload
        options["max_passed_stations"] = document.options.maxPassedStations
        if !document.options.preservesMalformedPeriod || document.options.periodHours != 0 {
            options["period_hours"] = document.options.periodHours
        }
        root["options"] = options
        root["pages"] = document.pages.map(pagePayload)
        guard JSONSerialization.isValidJSONObject(root) else {
            throw EncodingError.invalidValue(root, .init(codingPath: [], debugDescription: "运行图包含非法 JSON 值，例如非有限数值或不支持的扩展对象。"))
        }
        return try JSONSerialization.data(withJSONObject: root, options: pretty ? [.prettyPrinted, .sortedKeys] : [])
    }

    /// Also provides the typed baseline captured once by the compatibility
    /// decoder. Does not serialize the whole document for input comparisons.
    static func pagePayload(_ page: DiagramPage) -> [String: Any] {
            var payload = page.preservedPayload
            var config = page.configSource?.inheritedConfig ?? (payload["config"] as? [String: Any] ?? [:])
            config["start_hour"] = page.startHour; config["end_hour"] = page.endHour; config["seconds_per_pix"] = page.secondsPerPixel
            config["pixels_per_km"] = page.pixelsPerKilometer
            config["seconds_per_pix_y"] = page.secondsPerPixelY
            config["minute_mark_gap_pix"] = page.minuteMarkGapPixels
            var marginPayload = config["margins"] as? [String: Any] ?? [:]
            for (key, value) in page.margins.json { marginPayload[key] = value }
            config["margins"] = marginPayload
            config["minutes_per_vertical_line"] = page.minutesPerVerticalLine
            config["minutes_per_vertical_second"] = page.minutesPerVerticalSecond
            config["minutes_per_vertical_bold"] = page.minutesPerVerticalBold
            config["dash_as_second_level_vline"] = page.dashSecondLevelVerticalLines
            config["default_grid_width"] = page.defaultGridWidth
            config["bold_grid_width"] = page.boldGridWidth
            config["valid_width"] = page.validWidth
            config["grid_color"] = page.gridColorHex
            config["text_color"] = page.textColorHex
            config["background_color"] = page.backgroundColorHex
            config["inverse_color"] = page.inverseColors
            config["not_show_types"] = page.hiddenCategories.sorted()
            config["show_link_line"] = page.showLinkLines
            config["show_non_local_link_lines"] = page.showNonLocalLinkLines
            config["max_link_line_duration"] = page.maxLinkLineDuration
            config["link_line_label_type"] = page.linkLineLabelType
            config["link_line_color"] = page.linkLineColor
            config["floating_link_line"] = page.floatingLinkLine
            config["base_link_height"] = page.baseLinkHeight
            config["step_link_height"] = page.stepLinkHeight
            config["show_ruler_bar"] = page.showRulerBar
            config["show_mile_bar"] = page.showMileBar
            config["show_count_bar"] = page.showCountBar
            config["avoid_cover"] = page.avoidLabelOverlap
            config["start_label_height"] = page.startLabelHeight
            config["end_label_height"] = page.endLabelHeight
            config["base_label_height"] = page.baseLabelHeight
            config["step_label_height"] = page.stepLabelHeight
            config["train_label_color"] = page.trainLabelColor
            config["train_name_mark_style"] = page.trainNameMarkStyle
            config["end_label_checi"] = page.showEndTrainName
            config["hide_start_label_starting"] = page.hideStartLabelStarting
            config["hide_start_label_non_starting"] = page.hideStartLabelNonStarting
            config["hide_end_label_terminal"] = page.hideEndLabelTerminal
            config["hide_end_label_non_terminal"] = page.hideEndLabelNonTerminal
            config["hide_end_label_link"] = page.hideEndLabelLink
            config["show_line_in_station"] = page.showLineInStation
            config["showFullCheci"] = page.showFullTrainName
            config["show_time_mark"] = page.showTimeMark
            config["second_round_option"] = page.secondRoundOption
            config["show_station_level"] = page.showStationLevel
            config["bold_line_level"] = page.boldLineLevel
            if let source = page.configSource {
                config = QETRCPageConfigCompatibility.write(computed: config, original: page.preservedPayload["config"] as? [String: Any], source: source) ?? [:]
                if page.preservedPayload["config"] == nil && config.isEmpty {
                    payload.removeValue(forKey: "config")
                } else { payload["config"] = config }
            } else { payload["config"] = config }
            payload["name"] = page.name; payload["note"] = page.note
            payload["railways"] = page.railwayNames
            return payload
    }

    private static func railwayPayload(_ railway: Railway?) -> [String: Any] {
        guard let railway else { return [:] }
        let groupedForbids = Dictionary(grouping: railway.forbids, by: \.name)
        var result = railway.preservedPayload
        result["name"] = railway.name
        result["stations"] = railway.stations.map { station -> [String: Any] in
            var payload = station.preservedPayload; payload["zhanming"] = station.name; payload["licheng"] = station.kilometer; payload["show"] = payload["show"] as? Bool ?? true
            if !station.tracks.isEmpty { payload["tracks"] = station.tracks } else { payload.removeValue(forKey: "tracks") }
            if let passenger = station.passenger { payload["passenger"] = passenger }
            if let freight = station.freight { payload["freight"] = freight }
            if let level = station.level { payload["dengji"] = level }
            if let counter = station.counter { payload["counter"] = counter }
            if let visible = station.visible { payload["show"] = visible }
            if let prevSingle = station.prevSingle { payload["prevSingle"] = prevSingle }
            if let direction = station.direction { payload["direction"] = direction }
            return payload
        }
        result["rulers"] = railway.rulers.map { ruler -> [String: Any] in
            var payload = ruler.preservedPayload; payload["name"] = ruler.name; payload["different"] = ruler.different
            payload["nodes"] = ruler.intervals.map { ["fazhan": $0.from, "daozhan": $0.to, "interval": $0.runtime, "start": $0.startAllowance, "stop": $0.stopAllowance] }; return payload
        }
        result["ordinate"] = railway.ordinateRulerName ?? NSNull()
        result["forbid"] = forbidPayload(groupedForbids["综合维修"] ?? [], settings: railway.forbidSettings["综合维修"],railway:railway)
        result["forbid2"] = forbidPayload(groupedForbids["综合施工"] ?? [], settings: railway.forbidSettings["综合施工"],railway:railway)
        return result
    }

    private static func forbidPayload(_ windows: [ForbidWindow], settings: ForbidDisplaySettings?,railway:Railway) -> [String: Any] {
        let settings = settings ?? ForbidDisplaySettings()
        let nodes=windows.map { window -> [String: Any] in
                    let fallback = window.fourClock?.conservativeQt
                    var row: [String: Any] = ["fazhan": window.from, "daozhan": window.to,
                        "begin": clock(fallback.map { Int($0.begin / 60) } ?? window.start),
                        "end": clock(fallback.map { Int($0.end / 60) } ?? window.end)]
                    if window.sharedLegacy {row["qetrc_mac_shared"]=true}
                    if let e = window.fourClock {
                        row["qetrc_mac_four_clock"] = ["version": 1, "from_start": e.fromStart, "from_end": e.fromEnd,
                           "to_start": e.toStart, "to_end": e.toEnd, "period": e.period]
                    } else if let raw = window.unknownFourClockPayload {
                        row["qetrc_mac_four_clock"] = try? JSONSerialization.jsonObject(with: raw, options: .fragmentsAllowed)
                    }
                    return row
        }
        // Old Qt has one node per actual directed leg and overwrites
        // duplicates. Keep exact original rows in a versioned native sidecar;
        // the old nodes are a union hull (complement of largest uncovered arc).
        guard let first=windows.compactMap(\.fourClock).first else {
            return ["different":settings.different,"downShow":settings.downShow,"upShow":settings.upShow,"nodes":nodes]
        }
        let period=Int(first.period/60)
        let down=RailwayLeg.chain(railway.stations,down:true),up=RailwayLeg.chain(railway.stations,down:false)
        let actual=Set(down+up)
        var unsupported=false, projected=[RailwayLeg:[Range<Int>]]()
        for window in windows {
            let fallback=window.fourClock?.conservativeQt
            let start=fallback.map{Int($0.begin/60)} ?? window.start
            let end=fallback.map{Int($0.end/60)} ?? window.end
            guard window.unknownFourClockPayload==nil,window.fourClock.map({Int($0.period/60)==period && fallback != nil}) ?? true,
                  (0..<period).contains(start),(0..<period).contains(end),
                  let i=TrainRailwayBinding.stationIndex(named:window.from,on:railway),
                  let j=TrainRailwayBinding.stationIndex(named:window.to,on:railway),i != j else {unsupported=true;continue}
            if start==end {continue}
            let low=min(i,j),high=max(i,j)
            let legs=(i<j ? down:up).filter{min($0.from,$0.to)>=low && max($0.from,$0.to)<=high}
            guard legs.first?.from==i,legs.last?.to==j else{unsupported=true;continue}
            let ranges:[Range<Int>]=end>start ? [start..<end]:[start..<period,0..<end]
            for leg in legs {
                projected[leg,default:[]].append(contentsOf:ranges)
                let reverse=RailwayLeg(from:leg.to,to:leg.from)
                if actual.contains(reverse) && (RulerDepartureAdvice.isSingle(railway,from:leg.from,to:leg.to) || window.sharedLegacy || (window.fourClock==nil && !settings.different)) {
                    projected[reverse,default:[]].append(contentsOf:ranges)
                }
            }
        }
        var oldRows=[[String:Any]]()
        for leg in projected.keys.sorted(by:{($0.from,$0.to)<($1.from,$1.to)}) {
            let sorted=(projected[leg] ?? []).filter{!$0.isEmpty}.sorted{$0.lowerBound<$1.lowerBound}
            var merged=[Range<Int>]()
            for arc in sorted {
                if let last=merged.last,last.upperBound>=arc.lowerBound {
                    merged[merged.count-1]=last.lowerBound..<max(last.upperBound,arc.upperBound)
                } else {merged.append(arc)}
            }
            guard let begin=merged.first,let last=merged.last else{continue}
            var gap=(start:last.upperBound,end:begin.lowerBound+period)
            for (left,right) in zip(merged,merged.dropFirst()) where right.lowerBound-left.upperBound>gap.end-gap.start {
                gap=(left.upperBound,right.lowerBound)
            }
            guard gap.end>gap.start else {unsupported=true;continue}
            oldRows.append(["fazhan":railway.stations[leg.from].name,"daozhan":railway.stations[leg.to].name,
                            "begin":clock(gap.end%period),"end":clock(gap.start%period)])
        }
        return ["different":true,"downShow":settings.downShow,"upShow":settings.different ? settings.upShow:settings.downShow,
                "qetrc_mac_legacy_settings":["version":1,"different":settings.different,"downShow":settings.downShow,"upShow":settings.upShow,"exact_nodes":nodes,
                   "old_reader_unsupported":unsupported],
                "nodes":oldRows]

    }

    private static func trainPayload(_ train: Train, typeStyles: [String: TrainTypeStyle], originalStyles: [String: TrainTypeStyle]) -> [String: Any] {
        var payload = train.preservedPayload
        var ui = payload["UI"] as? [String: Any] ?? [:]
        let typeStyle = typeStyles[train.category] ?? typeStyles["default"]
        let usesTypeStyle: Bool
        if let typeStyle {
            usesTypeStyle = (train.colorHex ?? train.color.hexString).caseInsensitiveCompare(typeStyle.colorHex) == .orderedSame
                && train.lineWidth == typeStyle.lineWidth && train.lineStyle == typeStyle.lineStyle
        } else {
            usesTypeStyle = train.colorHex == nil && train.lineWidth == 0 && train.lineStyle == 1
        }
        // Qt writes an empty UI object when a train has no individual pen.
        // Materializing the inherited type pen would stop later type-style
        // edits from affecting that train after a save/reopen cycle.
        let originalCategory = payload["type"] as? String ?? train.category
        let originalStyle = originalStyles[originalCategory] ?? originalStyles["default"]
        // A type edit must not turn an unchanged inherited train pen into an
        // explicit copy of the old type pen. Individual edits still serialize.
        let stillInherited = ui.isEmpty && originalStyle.map {
            (train.colorHex ?? train.color.hexString).caseInsensitiveCompare($0.colorHex) == .orderedSame
                && train.lineWidth == $0.lineWidth && train.lineStyle == $0.lineStyle
        } == true
        if !ui.isEmpty && payload["checi"] != nil {
            // An imported partial UI pen inherits its omitted width/color.
            // Preserve that absence unless this train's corresponding value
            // changed; a type-style edit alone must not freeze the old value.
            let originalColor = ui["Color"] as? String ?? originalStyle?.colorHex
            let originalWidth = (ui["LineWidth"] as? NSNumber)?.doubleValue ?? 0
            let resolvedWidth = originalWidth == 0 ? (originalStyle?.lineWidth ?? 0) : originalWidth
            let originalLineStyle = (ui["LineStyle"] as? NSNumber)?.intValue ?? 1
            let sameColor = train.colorHex == nil && originalColor == nil
                || train.colorHex?.caseInsensitiveCompare(originalColor ?? "") == .orderedSame
            if !sameColor { ui["Color"] = train.colorHex ?? train.color.hexString }
            if train.lineWidth != resolvedWidth { ui["LineWidth"] = train.lineWidth }
            if train.lineStyle != originalLineStyle { ui["LineStyle"] = train.lineStyle }
        } else if !(usesTypeStyle || stillInherited) {
            ui["Color"] = train.colorHex ?? train.color.hexString
            ui["LineWidth"] = train.lineWidth
            ui["LineStyle"] = train.lineStyle
        }
        payload["checi"] = [train.number, train.downNumber, train.upNumber]
        payload["type"] = train.category; payload["passenger"] = train.passenger; payload["sfz"] = train.origin; payload["zdz"] = train.destination
        payload["shown"] = train.visible; payload["autoItem"] = train.autoItem; payload["tags"] = train.tags; payload["UI"] = ui
        payload["timetable"] = train.stops.map { stop -> [String: Any] in
            var row: [String: Any] = ["zhanming": stop.station]
            row["ddsj"] = stop.arrivalTime.jsonValue()
            row["cfsj"] = stop.departureTime.jsonValue()
            if stop.business { row["business"] = true }
            if !stop.track.isEmpty { row["track"] = stop.track }
            if !stop.note.isEmpty { row["note"] = stop.note }
            return row
        }
        return payload
    }

    private static func clock(_ minutes: Int, second: Int = 0) -> String { String(format: "%02d:%02d:%02d", minutes / 60, minutes % 60, min(max(second, 0), 59)) }
}

extension Color {
    init?(hex: String?) {
        guard let hex else { return nil }
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let rgb = Int(value, radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    var hexString: String {
        guard let color = NSColor(self).usingColorSpace(.deviceRGB) else { return "#007AFF" }
        return String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()), Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
    }
}

extension DiagramDocument {
    @MainActor static let preview = DiagramDocument(
        title: "成渝铁路 · 日常运行图",
        railways: [Railway(name: "成渝铁路", stations: [
            .init(name: "重庆西", kilometer: 0), .init(name: "璧山", kilometer: 38),
            .init(name: "永川东", kilometer: 67), .init(name: "内江北", kilometer: 151),
            .init(name: "成都东", kilometer: 308)
        ])], pages: [DiagramPage(name: "日常运行图", railwayNames: ["成渝铁路"])],
        trains: [
            Train(number: "G8601", category: "高速", origin: "重庆西", destination: "成都东", color: .blue,
                  stops: [.init(station: "重庆西", arrival: 450, departure: 450), .init(station: "璧山", arrival: 462, departure: 464), .init(station: "永川东", arrival: 477, departure: 479), .init(station: "内江北", arrival: 514, departure: 516), .init(station: "成都东", arrival: 565, departure: 565)]),
            Train(number: "D5102", category: "动车", origin: "成都东", destination: "重庆西", color: .orange,
                  stops: [.init(station: "成都东", arrival: 510, departure: 510), .init(station: "内江北", arrival: 555, departure: 557), .init(station: "永川东", arrival: 594, departure: 596), .init(station: "璧山", arrival: 611, departure: 613), .init(station: "重庆西", arrival: 628, departure: 628)])
        ], note: "SwiftUI 原生 macOS 工作台预览")
}
