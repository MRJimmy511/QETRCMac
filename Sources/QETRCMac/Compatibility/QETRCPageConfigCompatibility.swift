import Foundation

/// File provenance only; not another authoritative page or drawing cache.
enum QETRCPageConfigCompatibility {
    struct Source {
        let baseline: [String: Any]
        let inheritedConfig: [String: Any]?
    }

    /// Config::fromJson does NOT merge a nonempty partial page with the root.
    /// Empty/transparent pages inherit the whole effective Diagram config.
    /// Uses the frozen official built-in SystemJson.transparent_config=true;
    /// external per-install Qt preferences are not imported into this app.
    static func read(page: [String: Any], root: [String: Any]) -> (effective: [String: Any], inherited: [String: Any]?) {
        let raw = page["config"] as? [String: Any] ?? [:]
        if !raw.isEmpty && raw["transparent_config"] as? Bool != true { return (raw, nil) }
        let parent = root["config"] as? [String: Any] ?? [:]
        let effective = parent["transparent_config"] as? Bool == true ? [:] : parent
        return (effective, effective)
    }

    static func write(computed: [String: Any], original: [String: Any]?, source: Source) -> [String: Any]? {
        if NSDictionary(dictionary: computed).isEqual(to: source.baseline) { return original }
        if let inherited = source.inheritedConfig {
            // An edit to an inherited page must detach from the root, otherwise
            // Qt ignores the edited field. Retain inherited unsupported config
            // (e.g. fonts) and unknown page extensions, not ignored local fonts.
            let otherKnown = Set(["rail_font", "train_font", "time_font", "table_row_height",
                "link_line_height", "auto_paint", "default_db_file", "default_keche_width",
                "default_huoche_width", "transparent_config", "hide_non_first_side_header"])
            var result = (original ?? [:]).filter { source.baseline[$0.key] == nil && !otherKnown.contains($0.key) }
            result.merge(inherited) { _, inherited in inherited }
            result.merge(computed) { _, computed in computed }
            result["transparent_config"] = false
            return result
        }
        return changedMembers(computed, baseline: source.baseline, original: original ?? [:])
    }

    private static func changedMembers(_ computed: [String: Any], baseline: [String: Any], original: [String: Any]) -> [String: Any] {
        var result = original
        for (key, value) in computed {
            if let old = baseline[key], NSDictionary(dictionary: [key: old]).isEqual(to: [key: value]) { continue }
            if let nested = value as? [String: Any], let old = baseline[key] as? [String: Any] {
                result[key] = changedMembers(nested, baseline: old, original: original[key] as? [String: Any] ?? [:])
            } else { result[key] = value }
        }
        return result
    }
}
