import Testing
import SwiftUI
@testable import QETRCMac

private let workbookSceneProbe=ProcessInfo.processInfo.environment["QETRC_QT_SCENE_PROBE"]

/// User-provided workbook, first unambiguous block only. The fixture explicitly
/// declares synthetic equal station spacing and retains its conversion source.
/// This is renderer coverage, not acceptance of a general XLSX importer.
@Test(.enabled(if:workbookSceneProbe != nil))
@MainActor func s6RealWorkbookSamplePreservesClocksAndMatchesNativePaths() throws {
    let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
    let data=try Data(contentsOf:root.appendingPathComponent("Fixtures/Compatibility/S6/chengdu-strict-partial.pyetgr"))
    let document=try QETRCFileDecoder.decode(data,fallbackName:"成都点单测试")
    #expect(document.trains.count == 14 && document.railways.first?.stations.count == 5)
    #expect(document.trains.allSatisfy { $0.origin.isEmpty && $0.destination.isEmpty })
    let workspace=DiagramWorkspace(document:document)
    let revision=workspace.session.revision
    let renderer=workspace.diagramRenderer(scope:.fullPage)
    let scene=renderer.makeScene()
    #expect(scene.diagnostics.isEmpty)
    // The approved S3 policy rejects geometry for a train with an unknown
    // clock. Native Qt draws invalid-time wrapping lines for these records;
    // this is a documented defensive difference, not a positive equivalence
    // target. Preserve all clocks and compare every fully computable train.
    let uncomputable=Set(document.trains.filter {
        $0.stops.contains { $0.arrivalTime.clock == nil || $0.departureTime.clock == nil }
    }.map(\.id))
    #expect(uncomputable.count == 8)
    #expect(document.trains.count-uncomputable.count == 6)
    #expect(scene.strokes.allSatisfy { !uncomputable.contains($0.trainID) })
    let temporary=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:temporary) }
    let stdout=temporary.appendingPathComponent("stdout.json"),stderr=temporary.appendingPathComponent("stderr.log")
    FileManager.default.createFile(atPath:stdout.path,contents:nil)
    FileManager.default.createFile(atPath:stderr.path,contents:nil)
    var request:[String:Any]=["document":try JSONSerialization.jsonObject(with:data)]
    var evidence:URL?
    if let directory=ProcessInfo.processInfo.environment["QETRC_S6_SCENE_EVIDENCE"] {
        let path=URL(fileURLWithPath:directory).appendingPathComponent("real-workbook")
        try FileManager.default.createDirectory(at:path,withIntermediateDirectories:false)
        evidence=path
        request["png"]=path.appendingPathComponent("qt.png").path
        request["pdf"]=path.appendingPathComponent("qt.pdf").path
        try data.write(to:path.appendingPathComponent("input.pyetgr"),options:.withoutOverwriting)
    }
    let process=Process(),pipe=Pipe()
    process.executableURL=URL(fileURLWithPath:try #require(workbookSceneProbe))
    process.standardInput=pipe
    process.standardOutput=try FileHandle(forWritingTo:stdout)
    process.standardError=try FileHandle(forWritingTo:stderr)
    try process.run()
    try pipe.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:request))
    try pipe.fileHandleForWriting.close()
    process.waitUntilExit()
    if let evidence {
        try Data(contentsOf:stdout).write(to:evidence.appendingPathComponent("qt-scene.json"),options:.withoutOverwriting)
        try Data(contentsOf:stderr).write(to:evidence.appendingPathComponent("qt-stderr.log"),options:.withoutOverwriting)
        try #require(DiagramExport.png(renderer:renderer)).write(to:evidence.appendingPathComponent("swift.png"),options:.withoutOverwriting)
        try #require(DiagramExport.pdf(renderer:renderer)).write(to:evidence.appendingPathComponent("swift.pdf"),options:.withoutOverwriting)
    }
    #expect(process.terminationStatus == 0)
    let native=try #require(JSONSerialization.jsonObject(with:Data(contentsOf:stdout)) as? [String:Any])
    #expect(abs(renderer.chartWidth-(try #require(native["width"] as? Double)))<0.01)
    #expect(abs(renderer.chartHeight-(try #require(native["height"] as? Double)))<0.01)
    let runs=try #require(native["runs"] as? [[String:Any]])
    #expect(runs.count == 14)
    for run in runs {
        let index=try #require(run["train_index"] as? Int)
        let objects=try #require(run["objects"] as? [[String:Any]])
        let elements=try #require(objects.first { $0["kind"] as? String == "line" }?["elements"] as? [[String:Any]])
        let strokes=scene.strokes.filter { $0.trainID == document.trains[index].id }
        var segments:[(CGPoint,CGPoint)]=[],last:CGPoint?
        for element in elements {
            let point=CGPoint(x:try #require(element["x"] as? Double),y:try #require(element["y"] as? Double))
            if element["type"] as? Int == 1,let last,last != point {segments.append((last,point))}
            last=point
        }
        if uncomputable.contains(document.trains[index].id) {
            #expect(strokes.isEmpty)
            continue // Explicit S3 safety category above, not Qt equivalence.
        }
        #expect(strokes.count == segments.count)
        for (stroke,segment) in zip(strokes,segments) {
            #expect(hypot(stroke.from.x-segment.0.x,stroke.from.y-segment.0.y)<0.01)
            #expect(hypot(stroke.to.x-segment.1.x,stroke.to.y-segment.1.y)<0.01)
        }
    }
    let reopened=try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document,pretty:false),fallbackName:"重开")
    #expect(reopened.trains.map { $0.stops.map { [$0.arrivalTime,$0.departureTime] } } == document.trains.map { $0.stops.map { [$0.arrivalTime,$0.departureTime] } })
    #expect(reopened.trains.allSatisfy { $0.origin.isEmpty && $0.destination.isEmpty })
    #expect(workspace.session.revision == revision)
}
