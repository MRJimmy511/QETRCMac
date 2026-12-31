import Foundation

/// Import findings are separate from document data and are never serialized.
struct ImportDiagnostic: Equatable, Sendable {
    enum Severity: String, Sendable { case warning }
    /// Open set: future diagnostic codes must survive and default to protection.
    struct Code: RawRepresentable, Hashable, Sendable {
        let rawValue: String
        init(rawValue: String) { self.rawValue = rawValue }
        static let unsupportedForbidEnvelope = Self(rawValue: "unsupportedForbidEnvelope")
        static let legacyTypeConfig = Self(rawValue: "legacyTypeConfig")
        static let conflictingTypeConfig = Self(rawValue: "conflictingTypeConfig")
        static let unknownPassenger = Self(rawValue: "unknownPassenger")
        static let skippedTrain = Self(rawValue: "skippedTrain")
        static let skippedTimetableStop = Self(rawValue: "skippedTimetableStop")
        static let defaultedTime = Self(rawValue: "defaultedTime")
        static let invalidTimePeriod = Self(rawValue: "invalidTimePeriod")
        static let nonstandardTime = Self(rawValue: "nonstandardTime")
        static let ambiguousBindingReference = Self(rawValue: "ambiguousBindingReference")
        static let unresolvedBindingReference = Self(rawValue: "unresolvedBindingReference")
    }
    let severity: Severity
    let code: Code
    let path: String
    let message: String
}

struct QETRCImportResult {
    let document: DiagramDocument
    let diagnostics: [ImportDiagnostic]
}
