import SwiftUI

struct TrainPrefixGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("车次字头说明").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Text("动车组车次 · 2026 年 12 月 28 日起").font(.headline)
                LabeledContent("G、T、K", value: "高速旅客列车")
                LabeledContent("D", value: "动集旅客列车")
                LabeledContent("C", value: "城际旅客列车")
                LabeledContent("S", value: "市郊（域）旅客列车")
                Divider()
                Text("普速车次 · 2026 年 11 月 25 日起").font(.headline)
                LabeledContent("Z、N、V", value: "普速旅客列车")
                LabeledContent("Y", value: "普速旅游列车")
            }
            Text("历史运行图中的 T、K 常分别表示特快、快速。具体新旧车次对应关系请查 12306。编图时可以使用自定义车次号，字头仅供参考。")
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
