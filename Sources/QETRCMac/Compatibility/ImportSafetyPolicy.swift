import Foundation

/// Permission is independent of diagnostic display severity. Only an explicit
/// allowlist may overwrite the imported source; unknown codes stay protected.
enum ImportSafetyPolicy: Equatable, Sendable {
    case allowsOriginalOverwrite
    case requiresSaveAs

    static func evaluate(_ diagnostics: [ImportDiagnostic]) -> Self {
        diagnostics.allSatisfy { [.unknownPassenger, .legacyTypeConfig].contains($0.code) }
            ? .allowsOriginalOverwrite : .requiresSaveAs
    }
}

enum ImportSafetyError: LocalizedError {
    case protectedOriginal(URL)
    var errorDescription: String? {
        switch self {
        case .protectedOriginal(let url):
            "导入可能丢失部分信息，原始文件 \(url.lastPathComponent) 受保护；请另存到其他文件。"
        }
    }
}
