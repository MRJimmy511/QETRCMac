import Foundation
import CoreFoundation

/// A narrow adapter for the three type settings, not a replacement JSON codec.
enum QETRCTypeConfigCompatibility {
    static let keys = ["type_regex", "default_colors", "line_styles"]

    /// Import provenance, not serialized model state. Exact fields distinguish
    /// absent, explicitly empty, and explicitly zero from resolved display values.
    struct Source {
        let fields: [String: Any]
        let rules: [TrainTypeRule]
        let styles: [String: TrainTypeStyle]
        var requiresDetachment = false
    }

    enum Error: LocalizedError {
        case invalidField(String)
        var errorDescription: String? {
            switch self {
            case .invalidField(let path): return "运行图字段 \(path) 类型无效；未使用默认值覆盖。"
            }
        }
    }

    static func read(_ root: [String: Any], diagnostics: inout [ImportDiagnostic]) throws -> [String: Any] {
        if let config = root["config"], !(config is [String: Any]) {
            throw Error.invalidField("$.config")
        }
        let config = root["config"] as? [String: Any] ?? [:]
        for key in ["default_keche_width", "default_huoche_width"] {
            if let value = config[key], !(numeric(value).map { $0 >= 0 } ?? false) {
                throw Error.invalidField("$.config.\(key)")
            }
        }
        var resolved: [String: Any] = [:]
        for key in keys {
            if let standard = config[key] {
                try validate(standard, key: key, path: "$.config.\(key)")
                resolved[key] = standard
                if let legacy = root[key], !NSDictionary(dictionary: [key: standard]).isEqual(to: [key: legacy]) {
                    diagnostics.append(.init(severity: .warning, code: .conflictingTypeConfig,
                                             path: "$.\(key)", message: "根节点与 config 配置冲突，采用 config；保存时移除旧别名。"))
                }
            } else if let legacy = root[key] {
                try validate(legacy, key: key, path: "$.\(key)")
                resolved[key] = legacy
                diagnostics.append(.init(severity: .warning, code: .legacyTypeConfig,
                                         path: "$.\(key)", message: "读取旧 Swift 根节点配置；保存时迁移到 config。"))
            }
        }
        return resolved
    }

    private static func validate(_ value: Any, key: String, path: String) throws {
        let valid = key == "type_regex" ? value is [[Any]] : value is [String: Any]
        guard valid else { throw Error.invalidField(path) }
        if key == "type_regex", let rows = value as? [[Any]] {
            for (index, row) in rows.enumerated() {
                guard row.count >= 2, let name = row[0] as? String, !name.isEmpty,
                      row[1] is String else { throw Error.invalidField("\(path)[\(index)]") }
                if row.count > 2 {
                    guard let flag = row[2] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID() else {
                        throw Error.invalidField("\(path)[\(index)][2]")
                    }
                }
            }
        } else if let members = value as? [String: Any] {
            for (name, member) in members {
                if key == "default_colors" {
                    guard let color = member as? String, !color.isEmpty else {
                        throw Error.invalidField("\(path).\(name)")
                    }
                } else {
                    guard let pair = member as? [Any], pair.count >= 2,
                          let style = numeric(pair[0]), style.rounded() == style, (0...6).contains(style),
                          let width = numeric(pair[1]), width >= 0 else {
                        throw Error.invalidField("\(path).\(name)")
                    }
                }
            }
        }
    }

    private static func numeric(_ value: Any) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    // Frozen official 8c83b979, TypeManager::initDefaultTypes. This is the
    // built-in baseline, not the user's external Qt config.json preferences.
    static let builtinRules: [TrainTypeRule] = [
        ("高速", #"^G\d+"#, true), ("动车组", #"^D\d+"#, true),
        ("城际", #"^C\d+"#, true), ("直达特快", #"^Z\d+"#, true),
        ("特快", #"^T\d+"#, true), ("快速", #"^K\d+"#, true), ("市郊", #"^S\d+"#, true),
        ("普快", #"^[1-5]\d{3}$"#, true), ("普快", #"^[1-5]\d{3}\D"#, true),
        ("普客", #"^6\d{3}$"#, true), ("普客", #"^6\d{3}\D"#, true),
        ("普客", #"^7[0-5]\d{2}$"#, true), ("普客", #"^7[0-5]\d{2}\D"#, true),
        ("通勤", #"^7\d{3}$"#, true), ("通勤", #"^7\d{3}\D"#, true),
        ("通勤", #"^8\d{3}$"#, true), ("通勤", #"^8\d{3}\D"#, true),
        ("旅游", #"^Y\d+"#, true), ("路用", #"^57\d+"#, true),
        ("特快行包", #"^X1\d{2}"#, true), ("动检", #"^DJ\d+"#, true),
        ("客车底", #"^0[GDCZTKY]\d+"#, true), ("临客", #"^L\d+"#, true),
        ("客车底", #"^0\d{4}"#, true), ("行包", #"^X\d{3}\D"#, false),
        ("行包", #"^X\d{3}$"#, false), ("班列", #"^X\d{4}"#, false),
        ("直达", #"^1\d{4}"#, false), ("直货", #"^2\d{4}"#, false),
        ("区段", #"^3\d{4}"#, false), ("摘挂", #"^4[0-4]\d{3}"#, false),
        ("小运转", #"^4[5-9]\d{3}"#, false), ("单机", #"^5[0-2]\d{3}"#, false),
        ("补机", #"^5[3-4]\d{3}"#, false), ("试运转", #"^55\d{3}"#, false)
    ].map { TrainTypeRule(category: $0.0, pattern: $0.1, passenger: $0.2) }

    private static var builtinStyles: [String: TrainTypeStyle] {
        var result = ["其他_": TrainTypeStyle(colorHex: "#008000", lineStyle: 1, lineWidth: 1)]
        for rule in builtinRules {
            result[rule.category] = TrainTypeStyle(colorHex: "#008000", lineStyle: 1, lineWidth: rule.passenger ? 1.5 : 1)
        }
        for (name, color) in ["快速": "#ff0000", "特快": "#0000ff", "直达特快": "#ff00ff",
                              "动车组": "#804000", "动车": "#804000", "高速": "#ff00be",
                              "城际": "#ff33cc", "市郊": "#852eff", "临客": "#808080"] {
            result[name] = TrainTypeStyle(colorHex: color, lineStyle: 1, lineWidth: 1.5)
        }
        return result
    }

    static func resolve(fields: [String: Any], config: [String: Any], rules: [TrainTypeRule], categories: [String])
        -> (rules: [TrainTypeRule], styles: [String: TrainTypeStyle], requiresDetachment: Bool) {
        let base = TrainTypeStyle(colorHex: "#008000", lineStyle: 1, lineWidth: 1)
        var result = fields["type_regex"] == nil ? builtinStyles : [:]
        var effectiveRules = fields["type_regex"] == nil ? builtinRules : []
        for rule in rules {
            var style = result[rule.category] ?? base
            style.lineWidth = (config[rule.passenger ? "default_keche_width" : "default_huoche_width"] as? NSNumber)?.doubleValue ?? (rule.passenger ? 1 : 0.5)
            result[rule.category] = style
        }
        effectiveRules += rules
        for (name, color) in (fields["default_colors"] as? [String: String] ?? [:]).sorted(by: { $0.key < $1.key }) {
            let key = name == "default" ? "其他_" : name
            var style = result[key] ?? base
            style.colorHex = color
            result[key] = style
        }
        for (name, pair) in (fields["line_styles"] as? [String: [Any]] ?? [:]).sorted(by: { $0.key < $1.key }) {
            let key = name == "default" ? "其他_" : name
            var style = result[key] ?? base
            style.lineStyle = Int((pair[0] as! NSNumber).doubleValue)
            style.lineWidth = (pair[1] as! NSNumber).doubleValue
            result[key] = style
        }
        if result["其他_"] == nil { result["其他_"] = base }
        // Official fromJson rejects a manager with only its default type.
        // SystemJson's frozen built-in transparent_config switch is true.
        let fallback = result.count <= 1 || config["transparent_types"] as? Bool == true
        if fallback { result = builtinStyles; effectiveRules = builtinRules }
        // Train::setType/findOrCreate uses the unconfigured defaultPen for an
        // unknown explicit type, NOT the configurable defaultType's pen.
        for category in categories where result[category] == nil { result[category] = base }
        result["default"] = result["其他_"]
        return (effectiveRules, result, fallback)
    }

    static func write(rules: [TrainTypeRule], styles: [String: TrainTypeStyle], source: Source?, into root: inout [String: Any]) {
        var config = root["config"] as? [String: Any] ?? [:]
        if let source {
            let edited = rules != source.rules || styles != source.styles
            if edited && source.requiresDetachment {
                // A transparent/rejected local config ignored these fields on
                // load. An actual edit must make a valid explicit TypeManager.
                config["transparent_types"] = false
                config["type_regex"] = rules.map { [$0.category, $0.pattern, $0.passenger] as [Any] }
                config["default_colors"] = styles.filter { $0.key != "其他_" }.mapValues(\.colorHex)
                config["line_styles"] = styles.filter { $0.key != "其他_" }.mapValues { [$0.lineStyle, $0.lineWidth] as [Any] }
                root["config"] = config
                for key in keys { root.removeValue(forKey: key) }
                return
            }
            for key in keys { config[key] = source.fields[key] }
            if rules != source.rules {
                config["type_regex"] = rules.map { [$0.category, $0.pattern, $0.passenger] as [Any] }
            }
            var colors = source.fields["default_colors"] as? [String: Any] ?? [:]
            var lines = source.fields["line_styles"] as? [String: Any] ?? [:]
            var changedColors = false, changedLines = false
            for name in Set(source.styles.keys).union(styles.keys) {
                let old = source.styles[name]
                guard let current = styles[name] else {
                    changedColors = colors.removeValue(forKey: name) != nil || changedColors
                    changedLines = lines.removeValue(forKey: name) != nil || changedLines
                    continue
                }
                if old?.colorHex != current.colorHex {
                    colors[name] = current.colorHex
                    changedColors = true
                }
                if old?.lineStyle != current.lineStyle || old?.lineWidth != current.lineWidth {
                    var pair = lines[name] as? [Any] ?? [current.lineStyle, current.lineWidth]
                    pair[0] = current.lineStyle; pair[1] = current.lineWidth
                    lines[name] = pair
                    changedLines = true
                }
            }
            if changedColors { config["default_colors"] = colors }
            if changedLines { config["line_styles"] = lines }
        } else {
            // Newly constructed documents have no inherited source fields.
            config["type_regex"] = rules.map { [$0.category, $0.pattern, $0.passenger] as [Any] }
            config["default_colors"] = styles.mapValues(\.colorHex)
            config["line_styles"] = styles.mapValues { [$0.lineStyle, $0.lineWidth] as [Any] }
        }
        if root["config"] != nil || !config.isEmpty { root["config"] = config }
        // Only recognized aliases are removed. All other payload is retained.
        for key in keys { root.removeValue(forKey: key) }
    }
}
