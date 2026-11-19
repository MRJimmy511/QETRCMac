import Foundation

/// A path's wire name is resolved once to an existing railway identity. A
/// later rename/new same-named railway must not redirect that relationship.
enum PathRailwayReference: Hashable {
    case named(String)
    case resolved(railwayID: UUID, originalName: String)
    case unresolved(name: String, reason: PathReferenceFailure)

    var wireName: String {
        switch self {
        case .named(let name), .resolved(_, let name), .unresolved(let name, _): name
        }
    }
    func resolvedID(in railways: [Railway]) -> UUID? {
        switch self {
        case .resolved(let id, _): return railways.contains { $0.id == id } ? id : nil
        case .named(let name):
            let matches = railways.filter { $0.name == name }
            return matches.count == 1 ? matches[0].id : nil
        case .unresolved: return nil
        }
    }
}

extension TrainPathSegment {
    mutating func resolveRailway(in railways: [Railway]) {
        if case .unresolved = railwayReference { return }
        guard let id = railwayReference.resolvedID(in: railways), let railway = railways.first(where: { $0.id == id }) else {
            railwayReference = .unresolved(name: railwayName, reason: railways.filter { $0.name == railwayName }.count > 1 ? .ambiguous : .missing)
            return
        }
        railwayReference = .resolved(railwayID: id, originalName: railway.name)
    }

    func serializedRailwayName(in railways: [Railway]) -> String {
        if case .resolved(let id, let original) = railwayReference { return railways.first(where: { $0.id == id })?.name ?? original }
        return railwayName
    }
}
