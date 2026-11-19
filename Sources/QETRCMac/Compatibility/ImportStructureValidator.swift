import Foundation

/// Check only known containers/records that the current codec would silently
/// empty or compact away. Missing optional fields and unknown fields are untouched.
enum ImportStructureValidator {
    struct InvalidStructure: LocalizedError {
        let path: String
        var errorDescription: String? { "运行图字段 \(path) 结构无效；已拒绝加载以避免静默丢弃。" }
    }
    static func validate(_ root: [String: Any]) throws {
        func config(_ value: Any?, _ path: String) throws {
            guard let object = try object(value, path) else { return }
            _ = try self.object(object["margins"], path + ".margins")
            try strings(object["not_show_types"], path + ".not_show_types")
        }
        try config(root["config"], "$.config")
        _ = try object(root["options"], "$.options")
        var lines = try objects(root["lines"], "$.lines").enumerated().map { ($0.element, "$.lines[\($0.offset)]") }
        if let line = try object(root["line"], "$.line") { lines.append((line, "$.line")) }
        for (line, path) in lines {
            for (i, station) in try objects(line["stations"], path + ".stations").enumerated() {
                try requiredString(station["zhanming"], "\(path).stations[\(i)].zhanming")
                try strings(station["tracks"], "\(path).stations[\(i)].tracks")
            }
            for (i, ruler) in try objects(line["rulers"], path + ".rulers").enumerated() {
                for (j, node) in try objects(ruler["nodes"], "\(path).rulers[\(i)].nodes").enumerated() {
                    try endpoints(node, "\(path).rulers[\(i)].nodes[\(j)]")
                }
            }
            for key in ["forbid", "forbid2"] {
                guard let forbid = try object(line[key], path + "." + key) else { continue }
                for (i, node) in try objects(forbid["nodes"], "\(path).\(key).nodes").enumerated() {
                    let nodePath = "\(path).\(key).nodes[\(i)]"
                    try endpoints(node, nodePath)
                    for clock in ["begin", "end"] where QETRCFileDecoder.minutes(node[clock] as? String) == nil {
                        throw InvalidStructure(path: nodePath + "." + clock)
                    }
                }
            }
        }
        for (i, train) in try objects(root["trains"], "$.trains").enumerated() {
            let path = "$.trains[\(i)]"
            _ = try objects(train["timetable"], path + ".timetable")
            _ = try object(train["UI"], path + ".UI")
            for key in ["checi", "tags"] { try strings(train[key], path + "." + key) }
        }
        for (i, page) in try objects(root["pages"], "$.pages").enumerated() {
            try config(page["config"], "$.pages[\(i)].config")
            try strings(page["railways"], "$.pages[\(i)].railways")
        }
        for key in ["routings", "circuits"] {
            for (i, routing) in try objects(root[key], "$." + key).enumerated() {
                for (j, entry) in try objects(routing["order"], "$.\(key)[\(i)].order").enumerated() {
                    try requiredString(entry["checi"], "$.\(key)[\(i)].order[\(j)].checi", nonempty: true)
                }
            }
        }
        for (i, path) in try objects(root["paths"], "$.paths").enumerated() {
            _ = try objects(path["segments"], "$.paths[\(i)].segments")
            try strings(path["trains"], "$.paths[\(i)].trains")
            for (j, ruler) in try objects(path["rulers"], "$.paths[\(i)].rulers").enumerated() {
                _ = try objects(ruler["segments"], "$.paths[\(i)].rulers[\(j)].segments")
            }
        }
        for (i, filter) in try objects(root["filters"], "$.filters").enumerated() {
            for key in ["types", "includes", "excludes", "routings", "startings", "terminals", "include_tags", "exclude_tags"] {
                try strings(filter[key], "$.filters[\(i)].\(key)")
            }
        }
        if let manager = try object(root["tag_manager"], "$.tag_manager") {
            for (i, tag) in try objects(manager["tags"], "$.tag_manager.tags").enumerated() {
                try requiredString(tag["name"], "$.tag_manager.tags[\(i)].name", nonempty: true)
            }
        }
    }
    private static func object(_ value: Any?, _ path: String) throws -> [String: Any]? {
        guard let value else { return nil }
        guard let object = value as? [String: Any] else { throw InvalidStructure(path: path) }
        return object
    }
    private static func objects(_ value: Any?, _ path: String) throws -> [[String: Any]] {
        guard let value else { return [] }
        guard let array = value as? [Any] else { throw InvalidStructure(path: path) }
        return try array.enumerated().map { i, value in
            guard let object = value as? [String: Any] else { throw InvalidStructure(path: "\(path)[\(i)]") }
            return object
        }
    }
    private static func strings(_ value: Any?, _ path: String) throws {
        if let value, !(value is [String]) { throw InvalidStructure(path: path) }
    }
    private static func requiredString(_ value: Any?, _ path: String, nonempty: Bool = false) throws {
        guard let string = value as? String, !nonempty || !string.isEmpty else { throw InvalidStructure(path: path) }
    }
    private static func endpoints(_ node: [String: Any], _ path: String) throws {
        for key in ["fazhan", "daozhan"] { try requiredString(node[key], path + "." + key) }
    }
}
