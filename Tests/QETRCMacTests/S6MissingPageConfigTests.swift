import Testing
import Foundation
@testable import QETRCMac

@Test(arguments:[false,true])
@MainActor func s6AbsentAndEmptyPagesInheritRootThroughSaveEditAndHistory(_ emptyArray:Bool) throws {
    let config:[String:Any]=["start_hour":8,"end_hour":10,"seconds_per_pix":30,
        "pixels_per_km":6,"text_color":"#123456","extension_root":"retain"]
    var root:[String:Any]=["line":["name":"缺页继承","stations":[
        ["zhanming":"甲","licheng":0],["zhanming":"乙","licheng":10]]],
        "trains":[],"config":config]
    if emptyArray {root["pages"] = [[String:Any]]()}
    let bytes=try JSONSerialization.data(withJSONObject:root)
    let workspace=DiagramWorkspace(document:try QETRCFileDecoder.decode(bytes,fallbackName:"缺页"))
    #expect(workspace.document.pages.count == 1)
    #expect(workspace.activePage.secondsPerPixel == 30)
    #expect(workspace.activePage.startHour == 8 && workspace.activePage.endHour == 10)
    #expect(workspace.activePage.pixelsPerKilometer == 6)
    let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:directory)}
    let target=directory.appendingPathComponent("save.pyetgr")
    func save() throws -> [String:Any] {
        var outcome:Result<DocumentSaveResult,Error>?
        workspace.session.saveService.save(to:target) {outcome=$0}
        _=try #require(outcome).get()
        return try #require(JSONSerialization.jsonObject(with:Data(contentsOf:target)) as? [String:Any])
    }
    let unedited=try save()
    #expect(NSDictionary(dictionary:try #require(unedited["config"] as? [String:Any])).isEqual(to:config))
    let uneditedPage=try #require((unedited["pages"] as? [[String:Any]])?.first)
    #expect(uneditedPage["config"] == nil)
    let pristine=workspace.session.revision
    workspace.updateActivePage(secondsPerPixel:31)
    #expect(workspace.session.revision != pristine && workspace.isDirty)
    workspace.undo()
    #expect(workspace.activePage.secondsPerPixel == 30 && !workspace.isDirty)
    workspace.redo()
    #expect(workspace.activePage.secondsPerPixel == 31 && workspace.isDirty)
    let edited=try save()
    let editedConfig=try #require((edited["pages"] as? [[String:Any]])?.first?["config"] as? [String:Any])
    #expect(editedConfig["transparent_config"] as? Bool == false)
    #expect(editedConfig["extension_root"] as? String == "retain")
    #expect(editedConfig["start_hour"] as? Int == 8 && editedConfig["end_hour"] as? Int == 10)
    #expect(NSDictionary(dictionary:try #require(edited["config"] as? [String:Any])).isEqual(to:config))
    let reopened=try QETRCFileDecoder.decode(Data(contentsOf:target),fallbackName:"重开")
    #expect(reopened.pages[0].secondsPerPixel == 31 && reopened.pages[0].pixelsPerKilometer == 6)
    #expect(reopened.pages[0].startHour == 8 && reopened.pages[0].endHour == 10)
    #expect(workspace.session.canUndo && !workspace.isDirty)
}
