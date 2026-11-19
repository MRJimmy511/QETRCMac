import Foundation
import CryptoKit

/// A sampled identity, not a permanent inode key. Path slots survive atomic
/// replacement; resource identities additionally recognize confirmed hard links.
struct FileIdentity: Equatable {
    struct Resource: Equatable {
        let volume: UInt64
        let file: UInt64
        let created: Date
        static func read(_ url: URL) throws -> Self {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let volume = attributes[.systemNumber] as? NSNumber,
                  let file = attributes[.systemFileNumber] as? NSNumber,
                  let created = attributes[.creationDate] as? Date else { throw IdentityError.unavailable }
            return Self(volume: volume.uint64Value, file: file.uint64Value, created: created)
        }
    }
    enum Relation { case same, different, uncertain }
    enum Resolution { case identified(FileIdentity), unavailable(Error) }
    enum IdentityError: LocalizedError {
        case unavailable
        var errorDescription: String? { "无法可靠识别文件或目标父目录，已阻止覆盖。" }
    }
    let url: URL
    let requestedURL: URL
    let resource: Resource?
    let parent: Resource
    let name: String
    let caseSensitive: Bool

    init(_ url: URL) throws {
        guard url.isFileURL else { throw IdentityError.unavailable }
        requestedURL = url
        self.url = url.standardizedFileURL.resolvingSymlinksInPath()
        let directory = self.url.deletingLastPathComponent()
        parent = try Resource.read(directory)
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .volumeSupportsCaseSensitiveNamesKey])
        guard values.isDirectory == true, let sensitive = values.volumeSupportsCaseSensitiveNames else {
            throw IdentityError.unavailable
        }
        caseSensitive = sensitive
        name = self.url.lastPathComponent.precomposedStringWithCanonicalMapping
        do { resource = try Resource.read(self.url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { resource = nil }
    }

    static func resolve(_ url: URL) -> Resolution {
        do { return .identified(try Self(url)) } catch { return .unavailable(error) }
    }

    /// A definitely absent source has no new live resource. Retain its sampled
    /// identity/path claim, but don't let a removed parent poison unrelated files.
    static func live(_ url: URL) throws -> Self? {
        do { _ = try Resource.read(url.resolvingSymlinksInPath()) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
        return try Self(url)
    }

    func compare(to other: Self) -> Relation {
        if let resource, resource == other.resource { return .same }
        if parent == other.parent {
            guard caseSensitive == other.caseSensitive else { return .uncertain }
            let equal = caseSensitive ? name == other.name :
                name.compare(other.name, options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX")) == .orderedSame
            return equal ? .same : .different
        }
        return .different
    }
}

/// Finite, synchronous optimistic version check. No watcher or process lock.
struct FileDiskVersion: Equatable {
    let resource: FileIdentity.Resource
    let modified: Date?
    let digest: Data
    static func read(_ identity: FileIdentity) throws -> Self? {
        guard let resource = identity.resource else { return nil }
        let attributes = try FileManager.default.attributesOfItem(atPath: identity.url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw FileIdentity.IdentityError.unavailable }
        return Self(resource: resource, modified: attributes[.modificationDate] as? Date,
                    digest: Data(SHA256.hash(data: try Data(contentsOf: identity.url))))
    }
}
