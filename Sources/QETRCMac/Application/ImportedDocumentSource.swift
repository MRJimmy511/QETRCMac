import Foundation

/// Session-local provenance, not E3's global open-file registry. Retain both
/// captured identity and the live source path, including after a successful Save As.
struct ImportedDocumentSource: Equatable {
    private struct Identity: Equatable {
        let volume: UInt64
        let file: UInt64
        static func read(_ url: URL) throws -> Self? {
            do {
                let values = try FileManager.default.attributesOfItem(atPath: url.path)
                guard let volume = values[.systemNumber] as? NSNumber,
                      let file = values[.systemFileNumber] as? NSNumber else { throw CocoaError(.fileReadUnknown) }
                return Self(volume: volume.uint64Value, file: file.uint64Value)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return nil
            }
        }
    }
    let url: URL
    private let resolvedURL: URL
    private let identity: Identity

    init(url: URL) throws {
        self.url = url.standardizedFileURL
        resolvedURL = url.standardizedFileURL.resolvingSymlinksInPath()
        guard let identity = try Identity.read(resolvedURL) else { throw CocoaError(.fileReadNoSuchFile) }
        self.identity = identity
    }

    func matches(_ target: URL) throws -> Bool {
        let normalized = target.standardizedFileURL
        let resolved = normalized.resolvingSymlinksInPath()
        let liveSource = url.resolvingSymlinksInPath()
        if normalized == url || resolved == resolvedURL || resolved == liveSource { return true }
        guard let targetIdentity = try Identity.read(resolved) else { return false }
        if targetIdentity == identity { return true }
        return targetIdentity == (try Identity.read(liveSource))
    }
}

struct DocumentImportMetadata: Equatable {
    let diagnostics: [ImportDiagnostic]
    let source: ImportedDocumentSource
    let policy: ImportSafetyPolicy
}
