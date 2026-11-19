import Foundation

/// A pure projection of one document revision. These values do not own or edit
/// the timetable, time provenance, history, or serialized path declarations.
struct DocumentBindingResult {
    var trains: [UUID: TrainBindingResult] = [:]
    var diagnostics: [BindingDiagnostic] = []
    func binding(for trainID: UUID) -> TrainBindingResult? { trains[trainID] }
}

struct BindingDiagnostic: Equatable {
    enum Code: String { case ambiguousTrain, missingTrain, ambiguousRailway, invalidPath, invalidSegment, ambiguousStation, withdrawFirstBinding, unboundStation, pathLateStart, pathEarlyStop, singleStation, emptySegment }
    var code: Code
    var trainID: UUID?
    var pathID: UUID?
    var segmentIndex: Int?
    var message: String
}

struct TrainBindingResult {
    enum Mode { case automatic, explicit, ambiguous }
    var mode: Mode
    var assignedPathIDs: [UUID] = []
    var runs: [BoundTrainRun] = []
    /// Auxiliary one-station locations discarded as drawable TrainLines by Qt.
    /// Retained for existing Inspector/hit-test geometry, never for through runs.
    var isolatedStations: [BoundTrainRun] = []
    var segments: [BoundPathSegment] = []
    var diagnostics: [BindingDiagnostic] = []
}

struct BoundStation: Equatable {
    var timetableIndex: Int
    /// Station.id is currently its name. It is qualified by the run's RailwayID;
    /// stationIndex preserves occurrence identity inside this immutable result.
    var stationID: String
    var stationIndex: Int
}

struct BoundTrainRun {
    var trainID: UUID
    var railwayID: UUID
    var pathID: UUID?
    var segmentIndex: Int?
    /// Frozen Qt Direction: 0 Down, 1 Up, 2 Undefined.
    var direction: Int
    var stops: [BoundStation]
    var startLabel = true
    var endLabel = true

    func timetableStops(in train: Train) -> [TimetableStop] {
        stops.compactMap { train.stops.indices.contains($0.timetableIndex) ? train.stops[$0.timetableIndex] : nil }
    }
}

struct BoundPathSegment {
    enum State { case invalid, empty, single, line }
    var pathID: UUID
    var segmentIndex: Int
    var railwayID: UUID?
    var state: State
    var direction: Int?
    var mileage: Double?
    var stops: [BoundStation]
}

/// Shared by binding, persistence normalization and the read-only validity UI.
/// Qt checks segments in order and stops at the first error. Earlier valid
/// segments may already have corrected direction/mileage; later raw fields stay
/// untouched. This projection carries that result without mutating the input.
struct ValidatedTrainPath {
    var isValid: Bool
    var segments: [ValidatedPathSegment]
    var diagnostics: [BindingDiagnostic]
}

struct ValidatedPathSegment {
    var railwayID: UUID?
    var startStationIndex: Int?
    var endStationIndex: Int?
    var direction: Int
    var mileage: Double?
}
