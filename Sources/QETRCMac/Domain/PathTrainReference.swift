import Foundation

/// Qt persists names, but an already resolved relationship follows a Train ID.
/// `originalName` is a wire/display spelling, never a second matching key.
enum PathTrainReference: Equatable {
    case named(String)
    case resolved(trainID: UUID, originalName: String, pathOrder: Int? = nil)
    case unresolved(name: String, reason: PathReferenceFailure)

    var wireName: String {
        switch self {
        case .named(let name): name
        case .resolved(_, let name, _): name
        case .unresolved(let name, _): name
        }
    }

    func resolvedID(in trains: [Train]) -> UUID? {
        switch self {
        case .resolved(let id, _, _): return trains.contains { $0.id == id } ? id : nil
        case .named(let name):
            let matches = trains.filter { $0.number == name }
            return matches.count == 1 ? matches[0].id : nil
        case .unresolved: return nil
        }
    }

    /// Runtime-only order belongs to this edge, not a second association list.
    var pathOrder: Int? {
        if case .resolved(_, _, let order) = self { return order }
        return nil
    }
}

enum PathReferenceFailure: Hashable { case missing, ambiguous }

enum BindingWriteError: LocalizedError {
    case unrepresentableReference(String)
    var errorDescription: String? {
        switch self {
        case .unrepresentableReference(let name): "径路引用[\(name)]不能安全写为唯一对象名称；未写入文件。"
        }
    }
}

extension TrainPath {
    func resolvedTrainIDs(in trains: [Train]) -> [UUID] {
        trainReferences.compactMap { $0.resolvedID(in: trains) }
    }

    mutating func resolveReferences(in trains: [Train]) {
        trainReferences = trainReferences.map { reference in
            if case .unresolved = reference { return reference }
            guard let id = reference.resolvedID(in: trains), let train = trains.first(where: { $0.id == id }) else {
                return .unresolved(name: reference.wireName, reason: trains.filter { $0.number == reference.wireName }.count > 1 ? .ambiguous : .missing)
            }
            return .resolved(trainID: id, originalName: train.number, pathOrder: reference.pathOrder)
        }
    }

    func serializedTrainNames(in trains: [Train]) -> [String] {
        trainReferences.map { reference in
            switch reference {
            case .named(let name): return name
            case .unresolved(let name, _): return name
            case .resolved(let id, let original, _): return trains.first(where: { $0.id == id })?.number ?? original
            }
        }
    }
}

extension DiagramDocument {
    mutating func resolvePathReferences() {
        for index in paths.indices {
            paths[index].resolveReferences(in: trains)
            for segment in paths[index].segments.indices { paths[index].segments[segment].resolveRailway(in: railways) }
        }
        // Loading reconstructs Qt's order in file path order. Existing runtime
        // ranks survive edits, resolution, renames and history restoration.
        var next: [UUID: Int] = [:]
        for path in paths {
            for reference in path.trainReferences {
                if case .resolved(let id, _, let order?) = reference {
                    let (following, overflow) = order.addingReportingOverflow(1)
                    next[id] = max(next[id] ?? 0, overflow ? Int.max : following)
                }
            }
        }
        for path in paths.indices {
            for member in paths[path].trainReferences.indices {
                if case .resolved(let id, let name, nil) = paths[path].trainReferences[member] {
                    let order = next[id] ?? 0
                    paths[path].trainReferences[member] = .resolved(trainID: id, originalName: name, pathOrder: order)
                    let (following, overflow) = order.addingReportingOverflow(1)
                    next[id] = overflow ? Int.max : following
                }
            }
        }
    }

    func nextPathAssignmentOrder(for id: UUID) -> Int? {
        let maximum = paths.flatMap(\.trainReferences).filter { $0.resolvedID(in: trains) == id }.compactMap(\.pathOrder).max() ?? -1
        let (result, overflow) = maximum.addingReportingOverflow(1)
        return overflow ? nil : result
    }

    func orderedPathAssignments(for id: UUID) -> [(path: Int, member: Int)] {
        var entries: [(path: Int, member: Int, rank: Int, tie: Int)] = []
        for path in paths.indices {
            for member in paths[path].trainReferences.indices {
                let reference = paths[path].trainReferences[member]
                if reference.resolvedID(in: trains) == id {
                    entries.append((path, member, reference.pathOrder ?? entries.count, entries.count))
                }
            }
        }
        return entries.sorted { $0.rank == $1.rank ? $0.tie < $1.tie : $0.rank < $1.rank }.map { ($0.path, $0.member) }
    }

    mutating func removePathAssignments(for identifiers: Set<UUID>) {
        resolvePathReferences()
        for index in paths.indices {
            paths[index].trainReferences.removeAll { reference in
                reference.resolvedID(in: trains).map { identifiers.contains($0) } ?? false
            }
        }
    }
}
