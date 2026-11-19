import SwiftUI
import Testing
@testable import QETRCMac

@Test @MainActor func s6ZeroLabelStepTerminatesAndSeparatesLabels() {
    let railway = Railway(name: "S6", stations: [.init(name: "A", kilometer: 0), .init(name: "B", kilometer: 10)])
    func train(_ name: String) -> Train {
        Train(number: name, category: "客车", origin: "A", destination: "B", color: .blue,
              stops: [.init(station: "A", arrival: 480, departure: 480), .init(station: "B", arrival: 510, departure: 510)])
    }
    let a = train("A1"), b = train("A2")
    let renderer = DiagramRenderer(railways: [railway], trains: [a,b], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24, avoidLabelOverlap: true,
                                   baseLabelHeight: 15, stepLabelHeight: 0)
    FileHandle.standardError.write(Data("P0 entered archived labelOffsets\n".utf8))
    try! Data("entered archived labelOffsets\n".utf8).write(to:URL(fileURLWithPath:"/Users/jim/QETRCMac/Docs/Evidence/S6Integration/06-p0-isolated/entered-archived-label-function.txt"))
    let offsets = renderer.labelOffsets()
    #expect(offsets.count == 2)
    #expect(offsets[a.id]!.isFinite && offsets[b.id]!.isFinite)
    #expect(abs(offsets[a.id]! - offsets[b.id]!) >= 10)
}
