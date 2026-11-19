import Foundation

/// Application-scoped metadata only. Sessions/windows are weak; no document,
/// checkpoint, undo history or duplicate dirty flag is stored here.
@MainActor final class OpenDocumentRegistry {
    static let shared = OpenDocumentRegistry()
    enum Operation: Equatable { case open, save, export }
    enum RegistryError: LocalizedError {
        case occupied, busy, stale, closed, externalChange
        var errorDescription: String? {
            switch self {
            case .occupied: "文件已由其他文档窗口占用，请使用原窗口或另存。"
            case .busy: "文件存在尚未结束的打开或写入预约，请稍后重试。"
            case .stale: "文件操作预约已失效。"
            case .closed: "文档窗口已关闭。"
            case .externalChange: "磁盘文件已被外部修改或替换，已阻止覆盖，请另存。"
            }
        }
    }
    struct Permit: Equatable {
        let id: UUID
        let sessionID: UUID
        let documentID: UUID
        let requestID: UUID
        let operation: Operation
        let target: FileIdentity
    }
    enum OpenResult { case existing(UUID), reserved(Permit) }
    private final class Entry {
        weak var session: DocumentSession?
        var source: Result<FileIdentity, Error>?
        var version: FileDiskVersion?
        var activate: (() -> Void)?
        var windowID: UUID?
        var closed = false
        init(_ session: DocumentSession) { self.session = session }
    }
    private struct Reservation {
        let permit: Permit
        var version: FileDiskVersion?
    }
    private var entries: [UUID: Entry] = [:]
    private var reservations: [UUID: Reservation] = [:]
    private var incomingOpens: [UUID: FileIdentity] = [:]

    /// A system open can arrive before SwiftUI has created its target Session.
    /// Hold only file identity until a new window claims this incoming request.
    func reserveIncomingOpen(_ url: URL) throws -> UUID {
        prune()
        let target = try FileIdentity(url)
        if try owner(of: target) != nil { throw RegistryError.occupied }
        for other in incomingOpens.values where try same(other, target) { throw RegistryError.busy }
        for reservation in reservations.values where try same(reservation.permit.target, target) { throw RegistryError.busy }
        let id = UUID(); incomingOpens[id] = target; return id
    }
    func releaseIncomingOpen(_ id: UUID) { incomingOpens.removeValue(forKey: id) }

    func register(_ session: DocumentSession) { entries[session.registryID] = Entry(session) }
    private func prune() {
        entries = entries.filter { $0.value.session != nil }
        reservations = reservations.filter { entries[$0.value.permit.sessionID] != nil }
    }
    func sourceChanged(_ session: DocumentSession) {
        guard let entry = entries[session.registryID] else { return }
        entry.version = nil
        entry.source = session.sourceURL.map { url in
            Result {
                let identity = try FileIdentity(url)
                entry.version = try FileDiskVersion.read(identity)
                return identity
            }
        }
    }
    func attachWindow(session: DocumentSession, windowID: UUID, activate: @escaping () -> Void) {
        guard let entry = entries[session.registryID], !entry.closed else { return }
        entry.windowID = windowID; entry.activate = activate
    }
    func windowClosed(sessionID: UUID, windowID: UUID) {
        guard let entry = entries[sessionID], entry.windowID == windowID else { return }
        entry.closed = true; entry.source = nil; entry.version = nil; entry.activate = nil
        // In-flight write permits remain held until their exact operation exits.
        // A denied close never emits willClose, so it never reaches here.
    }
    func activate(_ sessionID: UUID) { entries[sessionID]?.activate?() }

    /// Borrow current sessions; callers must not cache a document or dirty flag.
    var activeWindows: [(windowID: UUID, session: DocumentSession)] {
        prune()
        return entries.values.compactMap { entry in
            guard !entry.closed, let id = entry.windowID, let session = entry.session else { return nil }
            return (id, session)
        }.sorted { $0.windowID.uuidString < $1.windowID.uuidString }
    }
    var hasPendingFileOperations: Bool {
        prune()
        return !reservations.isEmpty || !incomingOpens.isEmpty
    }

    private func same(_ a: FileIdentity, _ b: FileIdentity) throws -> Bool {
        switch a.compare(to: b) {
        case .same: return true
        case .different: return false
        case .uncertain: throw FileIdentity.IdentityError.unavailable
        }
    }
    private func owner(of target: FileIdentity) throws -> UUID? {
        for (id, entry) in entries where !entry.closed {
            guard let source = entry.source else { continue }
            // Keep the sampled resource (rename/hard-link detection), also check
            // the current source path (atomic replacement and changed symlinks).
            let captured = try source.get()
            if try same(captured, target) { return id }
            if let url = entry.session?.sourceURL, let current = try FileIdentity.live(url), try same(current, target) { return id }
        }
        return nil
    }
    func existingOwner(of url: URL) throws -> UUID? {
        prune()
        let target = try FileIdentity(url)
        if let owner = try owner(of: target) { return owner }
        for reservation in reservations.values where try same(reservation.permit.target, target) { throw RegistryError.busy }
        for other in incomingOpens.values where try same(other, target) { throw RegistryError.busy }
        return nil
    }
    func beginOpen(_ url: URL, session: DocumentSession) throws -> OpenResult {
        prune()
        let target = try FileIdentity(url)
        if let owner = try owner(of: target) { activate(owner); return .existing(owner) }
        return .reserved(try reserve(url, session: session, operation: .open, requestID: UUID()))
    }

    func reserve(_ url: URL, session: DocumentSession, operation: Operation, requestID: UUID) throws -> Permit {
        prune()
        guard let entry = entries[session.registryID], !entry.closed else { throw RegistryError.closed }
        let target = try FileIdentity(url)
        try check(target, session: session, operation: operation, excluding: nil)
        let permit = Permit(id: UUID(), sessionID: session.registryID, documentID: session.documentID,
                            requestID: requestID, operation: operation, target: target)
        reservations[permit.id] = Reservation(permit: permit, version: try FileDiskVersion.read(target))
        return permit
    }
    private func check(_ target: FileIdentity, session: DocumentSession, operation: Operation, excluding: UUID?) throws {
        for other in incomingOpens.values where try same(other, target) { throw RegistryError.busy }
        for entry in entries.values where !entry.closed {
            if operation != .open, let other = entry.session { try other.validateWriteTarget(target.url) }
            guard let source = entry.source else { continue }
            let captured = try source.get()
            let current = try entry.session?.sourceURL.flatMap(FileIdentity.live)
            let overlaps = try same(captured, target) || (current.map { try same($0, target) } ?? false)
            guard overlaps else { continue }
            if entry.session !== session || operation == .export { throw RegistryError.occupied }
            if operation != .open, entry.version != (try FileDiskVersion.read(target)) { throw RegistryError.externalChange }
        }
        for reservation in reservations.values where reservation.permit.id != excluding {
            let other = reservation.permit
            if try same(other.target, target) {
                // Only the existing same-Session save FIFO may share a target.
                guard other.sessionID == session.registryID, other.documentID == session.documentID,
                      other.operation == .save, operation == .save else { throw RegistryError.busy }
            }
        }
    }
    func validate(_ permit: Permit, session: DocumentSession) throws {
        guard reservations[permit.id]?.permit == permit, permit.sessionID == session.registryID,
              permit.documentID == session.documentID else { throw RegistryError.stale }
        guard entries[session.registryID]?.closed == false else { throw RegistryError.closed }
        let target = try FileIdentity(permit.target.requestedURL)
        try check(target, session: session, operation: permit.operation, excluding: permit.id)
        guard reservations[permit.id]?.version == (try FileDiskVersion.read(target)) else { throw RegistryError.externalChange }
    }
    /// Refresh only this operation's identity after atomic replacement. An old
    /// completion cannot attach its result to a replacement document.
    func didWrite(_ permit: Permit, session: DocumentSession) {
        guard reservations[permit.id]?.permit == permit else { return }
        do {
            let updated = try FileIdentity(permit.target.requestedURL), version = try FileDiskVersion.read(updated)
            for (id, reservation) in reservations where reservation.permit.sessionID == permit.sessionID &&
                reservation.permit.documentID == permit.documentID && reservation.permit.operation == .save {
                if try same(reservation.permit.target, updated) { reservations[id]?.version = version }
            }
        } catch {
            // Disk success is still a fact. Future writes fail closed; never
            // convert a completed write into a fictitious non-write failure.
            if session.documentID == permit.documentID { entries[session.registryID]?.source = .failure(error) }
        }
    }
    func release(_ permit: Permit) {
        guard reservations[permit.id]?.permit == permit else { return }
        reservations.removeValue(forKey: permit.id)
    }
    func hasConflictingOperation(_ session: DocumentSession, excluding permit: Permit? = nil) -> Bool {
        prune()
        let excluded = permit.flatMap { candidate -> UUID? in
            guard candidate.sessionID == session.registryID, candidate.documentID == session.documentID,
                  candidate.operation == .open, reservations[candidate.id]?.permit == candidate else { return nil }
            return candidate.id
        }
        return reservations.values.contains { $0.permit.sessionID == session.registryID && $0.permit.id != excluded }
    }
}
