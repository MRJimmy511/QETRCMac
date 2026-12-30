import SwiftUI

/// Search-only selector: free text is a filter, never a new station name.
/// Existing invalid/unbound records can be displayed without changing them.
struct ExistingStationPicker: View {
    let title: String
    let current: String
    let stations: [String]
    var allowsUnspecified = false
    var action: (String) -> Void
    @State private var show = false
    @State private var search = ""
    private var filtered: [String] {
        let q=search.trimmingCharacters(in:.whitespacesAndNewlines)
        return stations.filter { q.isEmpty || $0.localizedCaseInsensitiveContains(q) }
    }
    private func choose(_ name:String) { action(name);show=false }
    var body: some View {
        Button {
            search = ""; show = true
        } label: {
            HStack {
                Text(current.isEmpty ? "请选择" : current).lineLimit(1)
                Spacer(minLength:3)
                Image(systemName:"chevron.up.chevron.down").font(.caption)
            }
        }
        .accessibilityLabel(title).accessibilityValue(current.isEmpty ? "未指定" : current)
        .popover(isPresented:$show,arrowEdge:.bottom) {
            VStack(alignment:.leading,spacing:8) {
                Text(title).font(.headline)
                TextField("搜索车站关键词",text:$search).textFieldStyle(.roundedBorder)
                    .onSubmit { if let exact=filtered.first(where:{$0==search}) { choose(exact) } else if filtered.count==1 { choose(filtered[0]) } }
                if allowsUnspecified && search.isEmpty { Button("未指定") { choose("") } }
                if filtered.isEmpty { Text("没有匹配的既有车站").foregroundStyle(.secondary) }
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:4) {
                        ForEach(filtered,id:\.self) { name in
                            Button { choose(name) } label: {
                                HStack { Text(name);Spacer();if name==current {Image(systemName:"checkmark")} }
                                    .frame(maxWidth:.infinity,alignment:.leading).padding(5)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.bordered)
                            .accessibilityLabel(name)
                        }
                    }
                }
            }.padding(12).frame(width:265,height:330)
        }
    }
}
