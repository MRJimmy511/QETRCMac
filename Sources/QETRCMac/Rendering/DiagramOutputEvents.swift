import AppKit

/// Optional diagnostics only. Records the real panel callback and write result;
/// it cannot choose a URL, change permissions, or alter a save decision.
@MainActor enum DiagramOutputEvents {
    static func record(_ event:String,session:DocumentSession,url:URL? = nil,detail:String = "") {
        guard let path=ProcessInfo.processInfo.environment["QETRC_S6_OUTPUT_LOG"] else { return }
        let row:[String:Any] = ["event":event,"time":ISO8601DateFormatter().string(from:Date()),
            "pid":ProcessInfo.processInfo.processIdentifier,"window":NSApp.keyWindow?.windowNumber ?? -1,
            "sessionID":session.registryID.uuidString,"documentID":session.documentID.uuidString,
            "stateID":String(describing:session.revision.stateID),"generation":session.revision.generation,
            "isDirty":session.isDirty,"sourceURL":session.sourceURL?.standardizedFileURL.path ?? "",
            "selectedURL":url?.standardizedFileURL.path ?? "","detail":detail]
        do {
            var bytes=try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]);bytes.append(10)
            let target=URL(fileURLWithPath:path)
            if !FileManager.default.fileExists(atPath:path) { try Data().write(to:target,options:.withoutOverwriting) }
            let handle=try FileHandle(forWritingTo:target);defer { try? handle.close() }
            try handle.seekToEnd();try handle.write(contentsOf:bytes)
        } catch { NSLog("Diagram output diagnostics: %@",error.localizedDescription) }
    }
}
