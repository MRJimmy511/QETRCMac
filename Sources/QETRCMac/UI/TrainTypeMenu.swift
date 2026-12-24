import SwiftUI

/// Only an explicit menu action applies a new type. Displaying a historical
/// category (including old K/T train numbers) does not convert the document.
struct TrainTypeMenu: View {
    let category: String
    var legacyLabel: String?
    let existing: [String]
    var editing: Binding<Bool>?
    let choose: (String) -> Void

    @State private var enteringOther = false
    @State private var draft = ""
    @FocusState private var editingLetters: Bool

    private var label: String {
        if let legacyLabel, legacyLabel == category, TrainPrefix(rawValue: category) != nil { return category }
        if let code = TrainPrefix(rawValue: category) { return code.label }
        if category.isEmpty { return "选择类型" }
        return legacyLabel ?? category
    }

    var body: some View {
        if enteringOther {
            VStack(alignment: .leading, spacing: 6) {
                Text("其他列车类型")
                HStack {
                    TextField("自定义字头", text: $draft, prompt: Text("如 M、CR"))
                        .labelsHidden()
                        .accessibilityLabel("自定义字头")
                        .textFieldStyle(.roundedBorder)
                        .focused($editingLetters)
                        .onSubmit { applyDraft() }
                        .onExitCommand { enteringOther = false }
                        .submitScope()
                    Button("取消") { enteringOther = false }
                    Button("确定") { applyDraft() }
                        .disabled(TrainPrefix.letters(draft) == nil)
                }
                .buttonStyle(.bordered)
                Group {
                    if let value = TrainPrefix.letters(draft) {
                        Text(TrainPrefix(rawValue: value)?.propertyTitle ?? "可在列车属性中指定客运或货运")
                    } else {
                        Text("请使用英文字母，保存时自动转为大写")
                    }
                }
                .foregroundStyle(.secondary).font(.caption)
            }
            .onAppear { editing?.wrappedValue = true; editingLetters = true }
            .onDisappear { editing?.wrappedValue = false }
        } else {
            typeMenu
        }
    }

    private var typeMenu: some View {
        LabeledContent("列车类型") {
            Menu {
                ForEach(TrainPrefix.allCases, id: \.rawValue) { code in
                    if code == .Z || code == .B || code == .DJ { Divider() }
                    Button(code.label) { choose(code.rawValue) }
                }
                Divider()
                Button("其他…") {
                    draft = TrainPrefix(rawValue: category) == nil ? (TrainPrefix.letters(category) ?? "") : ""
                    DispatchQueue.main.async { enteringOther = true }
                }
                Menu("运行图原有类型") {
                    ForEach(existing, id: \.self) { name in Button(name) { choose(name) } }
                }
            } label: {
                Text(label).lineLimit(1)
            }
            .menuStyle(.borderedButton)
            .accessibilityLabel("列车类型")
            .accessibilityValue(label)
        }
    }

    private func applyDraft() {
        guard let value = TrainPrefix.letters(draft) else { return }
        enteringOther = false
        choose(value)
    }
}

extension DiagramWorkspace {
    var namedTrainTypes: [String] {
        Set(trainCategories).union(document.typeRules.map(\.category))
            .union(document.typeStyles.keys).union(["未分类"])
            .filter { !["", "default", "其他_"].contains($0) && TrainPrefix(rawValue: $0) == nil }
            .sorted()
    }
}
