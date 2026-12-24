import Foundation

/// qETRC's persisted `filters` entry, independent of SwiftUI selection state.
struct SavedTrainFilter: Identifiable {
    var id: String { name }
    var name: String
    var note = ""
    var useType = false
    var types: [String] = []
    var useInclude = false
    var includes: [String] = []
    var useExclude = false
    var excludes: [String] = []
    var useRouting = false
    var routings: [String] = []
    var selectNoRouting = false
    var useStarting = false
    var startings: [String] = []
    var useTerminal = false
    var terminals: [String] = []
    var useIncludeTag = false
    var includeTags: [String] = []
    var useExcludeTag = false
    var excludeTags: [String] = []
    /// Qt TrainPassenger: 0 freight, 1 all/auto, 2 passenger.
    var passengerType = 1
    var showOnly = false
    var useInverse = false
    var preservedPayload: [String: Any] = [:]

    /// Keep an editor's trailing blank line while typing, but do not persist it
    /// as an empty regular expression (which would match every train name).
    func cleanedEditorLists() -> SavedTrainFilter {
        var result = self
        result.types = Self.clean(types)
        result.includes = Self.clean(includes)
        result.excludes = Self.clean(excludes)
        result.routings = Self.clean(routings)
        result.startings = Self.clean(startings)
        result.terminals = Self.clean(terminals)
        result.includeTags = Self.clean(includeTags)
        result.excludeTags = Self.clean(excludeTags)
        return result
    }

    init(name: String) { self.name = name }

    init(json: [String: Any]) {
        self.init(name: json["name"] as? String ?? "")
        note = json["note"] as? String ?? ""
        useType = json["useType"] as? Bool ?? false
        types = json["types"] as? [String] ?? []
        useInclude = json["useInclude"] as? Bool ?? false
        includes = json["includes"] as? [String] ?? []
        useExclude = json["useExclude"] as? Bool ?? false
        excludes = json["excludes"] as? [String] ?? []
        useRouting = json["useRouting"] as? Bool ?? false
        routings = json["routings"] as? [String] ?? []
        selectNoRouting = json["selNullRouting"] as? Bool ?? false
        useStarting = json["useStarting"] as? Bool ?? false
        startings = json["startings"] as? [String] ?? []
        useTerminal = json["useTerminal"] as? Bool ?? false
        terminals = json["terminals"] as? [String] ?? []
        useIncludeTag = json["useIncludeTag"] as? Bool ?? false
        includeTags = json["include_tags"] as? [String] ?? []
        useExcludeTag = json["useExcludeTag"] as? Bool ?? false
        excludeTags = json["exclude_tags"] as? [String] ?? []
        passengerType = (json["passengerType"] as? NSNumber)?.intValue ?? 1
        showOnly = json["showOnly"] as? Bool ?? false
        useInverse = json["useInverse"] as? Bool ?? false
        preservedPayload = json
    }

    var json: [String: Any] {
        var payload = preservedPayload
        payload["name"] = name; payload["note"] = note
        payload["useType"] = useType; payload["types"] = types
        payload["useInclude"] = useInclude; payload["includes"] = includes
        payload["useExclude"] = useExclude; payload["excludes"] = excludes
        payload["useRouting"] = useRouting; payload["routings"] = routings
        payload["selNullRouting"] = selectNoRouting
        payload["useStarting"] = useStarting; payload["startings"] = startings
        payload["useTerminal"] = useTerminal; payload["terminals"] = terminals
        payload["useIncludeTag"] = useIncludeTag; payload["include_tags"] = includeTags
        payload["useExcludeTag"] = useExcludeTag; payload["exclude_tags"] = excludeTags
        payload["passengerType"] = passengerType
        payload["showOnly"] = showOnly; payload["useInverse"] = useInverse
        return payload
    }

    func matches(_ train: Train, in document: DiagramDocument) -> Bool {
        let names = train.allNumbers
        let routingName = document.routings.first { routing in
            routing.entries.contains { !$0.virtual && $0.trainNumber == train.number }
        }?.name
        let typeOK = !useType || types.contains(train.category)
        let routingOK = !useRouting || (routingName.map { routings.contains($0) } ?? selectNoRouting)
        let showOK = !showOnly || train.visible
        let startingOK = !useStarting || Self.anyRegex(startings, in: [train.origin])
        let terminalOK = !useTerminal || Self.anyRegex(terminals, in: [train.destination])
        let includeTagOK = !useIncludeTag || !Set(includeTags).isDisjoint(with: train.tags)
        let excludeTag = useExcludeTag && !Set(excludeTags).isDisjoint(with: train.tags)
        let excludeName = useExclude && Self.anyRegex(excludes, in: names)
        let includeName = useInclude && Self.anyRegex(includes, in: names)
        // Match the current Qt Train::getIsPassenger implementation: its explicit
        // False branch also returns true. Keep this source quirk until the Qt
        // reference changes, so applying a saved filter does not silently differ.
        // The new letter types have a defined passenger/freight classification.
        let isPassenger = train.letterPassengerOverride ?? (train.passenger == 0 || train.passenger == 2 || (train.passenger == 1 &&
            (document.typeRules.first(where: { $0.category == train.category })?.passenger ?? true)))
        let passengerOK = passengerType == 1 || (passengerType == 2 ? isPassenger : !isPassenger)
        let result = (typeOK && routingOK && passengerOK && showOK && startingOK && terminalOK &&
                      includeTagOK && !excludeName && !excludeTag) || includeName
        return useInverse ? !result : result
    }

    private static func anyRegex(_ patterns: [String], in values: [String]) -> Bool {
        patterns.contains { pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
            return values.contains { value in
                regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
            }
        }
    }

    private static func clean(_ values: [String]) -> [String] {
        values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
