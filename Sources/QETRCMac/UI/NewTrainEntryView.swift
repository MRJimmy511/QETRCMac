import SwiftUI

/// One entry point for all methods of adding a train. Existing train editing
/// remains separate; no train is created until the selected flow confirms.
struct NewTrainEntryView: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: DiagramWorkspace
    private enum Method: Hashable { case ruler, blank, template }
    @State private var method: Method = .ruler

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("新增列车").font(.title2.bold())
                Picker("新增方式", selection: $method) {
                    Text("自动排图").tag(Method.ruler)
                    Text("空白列车").tag(Method.blank)
                    Text("现有列车模板").tag(Method.template)
                }.pickerStyle(.segmented)
            }.padding(20)
            Divider()
            switch method {
            case .ruler:
                RulerPaintView(workspace: workspace)
            case .blank:
                NewTrainPopover(workspace: workspace, mode: .blank) { dismiss() }
            case .template:
                NewTrainPopover(workspace: workspace, mode: .template) { dismiss() }
            }
        }.frame(minWidth: method == .ruler ? 780 : 510)
    }
}
