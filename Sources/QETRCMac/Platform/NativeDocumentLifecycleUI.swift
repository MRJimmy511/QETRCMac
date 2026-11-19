import AppKit
import UniformTypeIdentifiers

/// Presentation only. E1 decides; these AppKit sheets never mark a document saved.
@MainActor final class NativeDocumentLifecycleUI: DocumentWindowLifecycleUI {
    private final class WindowReference { weak var value: NSWindow?; init(_ value: NSWindow) { self.value = value } }
    private struct Prompt { let windowID: UUID; let alert: NSAlert }
    private struct Destination { let windowID: UUID; let panel: NSSavePanel }
    private var windows: [UUID: WindowReference] = [:]
    private var prompts: [UUID: Prompt] = [:]
    private var destinations: [UUID: Destination] = [:]
    func bind(window: NSWindow, id: UUID) { windows[id] = WindowReference(window) }
    func unbind(id: UUID) {
        for requestID in prompts.filter({ $0.value.windowID == id }).map(\.key) { dismiss(requestID: requestID) }
        for requestID in destinations.filter({ $0.value.windowID == id }).map(\.key) {
            if let destination = destinations.removeValue(forKey: requestID) { destination.panel.cancel(nil) }
        }
        windows.removeValue(forKey: id)
    }
    func present(_ request: DocumentLifecycleRequest, completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void) {
        guard prompts[request.id] == nil, let window = windows[request.windowID]?.value else { completion(.cancel); return }
        let alert = NSAlert()
        alert.messageText = "是否保存对“\(window.title)”的更改？"
        alert.informativeText = "如果不保存，尚未保存的更改将会丢失。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "放弃更改")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        prompts[request.id] = Prompt(windowID: request.windowID, alert: alert)
        // Leave windowShouldClose's original callback before presenting UI.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.prompts[request.id]?.alert === alert else { return }
            guard window.attachedSheet == nil else { self.prompts.removeValue(forKey: request.id); completion(.cancel); return }
            NativeLifecycleEvents.record("prompt-presented", window: window, windowID: request.windowID, request: request)
            alert.beginSheetModal(for: window) { [weak self, weak window] response in
                guard self?.prompts.removeValue(forKey: request.id) != nil else { return }
                let decision: DocumentLifecycleDecision
                switch response {
                case .alertFirstButtonReturn: decision = .save
                case .alertSecondButtonReturn: decision = .discard
                default: decision = .cancel
                }
                NativeLifecycleEvents.record("prompt-decision", window: window, windowID: request.windowID,
                                             request: request, detail: String(describing: decision))
                completion(decision)
            }
        }
    }
    func dismiss(requestID: UUID) {
        guard let prompt = prompts.removeValue(forKey: requestID) else { return }
        if let parent = prompt.alert.window.sheetParent { parent.endSheet(prompt.alert.window, returnCode: .cancel) }
    }
    func chooseDestination(_ request: DocumentLifecycleRequest, name: String,
                           completion: @escaping @MainActor (URL?) -> Void) {
        guard let window = windows[request.windowID]?.value else { completion(nil); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.qETRCDocument, .json]
        panel.nameFieldStringValue = name
        destinations[request.id] = Destination(windowID: request.windowID, panel: panel)
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.destinations[request.id]?.panel === panel else { return }
            guard window.attachedSheet == nil else { self.destinations.removeValue(forKey: request.id); completion(nil); return }
            NativeLifecycleEvents.record("save-panel-presented", window: window, windowID: request.windowID, request: request)
            panel.beginSheetModal(for: window) { [weak self, weak window] response in
                guard self?.destinations.removeValue(forKey: request.id) != nil else { return }
                NativeLifecycleEvents.record("save-panel-result", window: window, windowID: request.windowID,
                                             request: request, detail: response == .OK ? "selected" : "cancelled")
                completion(response == .OK ? panel.url : nil)
            }
        }
    }
    func showError(_ error: Error, windowID: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.windows[windowID]?.value, window.attachedSheet == nil else { return }
            let alert = NSAlert()
            alert.messageText = "无法完成文档操作"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning; alert.addButton(withTitle: "好")
            alert.beginSheetModal(for: window)
        }
    }
}

/// Opt-in evidence only, no UI, permissions or decision overrides. Normal runs
/// never write a log. GUI acceptance supplies a unique temporary output path.
@MainActor enum NativeLifecycleEvents {
    static func record(_ event: String, window: NSWindow?, windowID: UUID,
                       request: DocumentLifecycleRequest? = nil, detail: String = "") {
        guard let path = ProcessInfo.processInfo.environment["QETRC_E4_EVENT_LOG"] else { return }
        var row: [String: Any] = ["event": event, "time": ISO8601DateFormatter().string(from: Date()),
            "pid": ProcessInfo.processInfo.processIdentifier, "windowID": windowID.uuidString,
            "window": window?.windowNumber ?? -1, "title": window?.title ?? "", "detail": detail]
        if let request {
            row["requestID"] = request.id.uuidString; row["documentID"] = request.documentID.uuidString
            row["generation"] = request.revision.generation; row["stateID"] = String(describing: request.revision.stateID)
            row["intent"] = String(describing: request.intent)
        }
        do {
            var data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]); data.append(10)
            let url = URL(fileURLWithPath: path)
            if !FileManager.default.fileExists(atPath: path) { try Data().write(to: url, options: .withoutOverwriting) }
            let handle = try FileHandle(forWritingTo: url); defer { try? handle.close() }
            try handle.seekToEnd(); try handle.write(contentsOf: data)
        } catch { NSLog("Lifecycle evidence log: %@", error.localizedDescription) }
    }
}
