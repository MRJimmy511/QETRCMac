import Foundation

enum DocumentLoadService {
    struct LoadedDocument {
        let document: DiagramDocument
        let metadata: DocumentImportMetadata
    }
    static func load(from url: URL) throws -> LoadedDocument {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let result: QETRCImportResult
        let fallback = url.deletingPathExtension().lastPathComponent
        if url.pathExtension.lowercased() == "trc" {
            result = QETRCImportResult(document: try TRCExchange.decode(data, fallbackName: fallback), diagnostics: [])
        } else {
            let root = try JSONSerialization.jsonObject(with: data)
            guard let object = root as? [String: Any], !object.isEmpty else { throw QETRCFileDecoder.DecodeError.emptyDocument }
            try ImportStructureValidator.validate(object)
            result = try QETRCFileDecoder.decodeWithDiagnostics(data, fallbackName: fallback)
        }
        let metadata = DocumentImportMetadata(diagnostics: result.diagnostics, source: try ImportedDocumentSource(url: url),
                                             policy: .evaluate(result.diagnostics))
        return LoadedDocument(document: result.document, metadata: metadata)
    }
}
