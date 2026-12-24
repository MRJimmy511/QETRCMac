import SwiftUI

struct TrainPrefixGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("车次字头说明").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(TrainPrefix.allCases, id: \.self) { code in
                        LabeledContent(code.label, value: code.propertyTitle)
                    }
                }
            }.frame(height: 354)
            Text("2026 版用于新建。旧图中 X 可为货运，T、K 可为特快、快速，纯数字也可为客车。具体新旧车次对应关系请查 12306。选择字头会同步客货属性，车次号保持不变。选择“其他”可填写自定义字母。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Link("铁路 12306 官方公告", destination: URL(string: "https://www.12306.cn/mormhweb/zxdt/202611/t20261105_46591.html?tab=t2")!)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
