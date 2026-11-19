<p align="center">
  <img src="Packaging/ReleaseAssets/qETRC-logo-v4-20261118.png" width="128" alt="qETRC 图标">
</p>

# qETRC for macOS

qETRC 的 macOS 原生版本，使用 Swift 和 SwiftUI 开发，用于铁路运行图的查看、编制、分析和导出。

## 主要功能

- **运行图绘制**：多线路、多页面、跨午夜运行线，以及车次、时刻和站名标注。
- **列车与时刻表编辑**：秒级到发时刻、运行线拖动、复制、拆分、合并和区间换线。
- **线路管理**：维护车站、里程、上下行方向、标尺和天窗。
- **交路与径路**：编排列车接续，设置列车经由的线路和区段。
- **排图工具**：从列车时刻提取标尺、时刻插值与修正，以及基于标尺的贪心排图。
- **查询分析**：车站事件、断面事件、区间对数、冲突诊断和运行图对比。
- **文件交换**：读取和保存 `.pyetgr`、TRC 运行图，导入 TRF 列车，以及 CSV 数据交换。
- **出图与打印**：导出 PNG、向量 PDF，支持完整页面、当前视图和分页输出。

支持 macOS 多窗口、原生菜单与快捷键、撤销重做，以及关闭和退出时的未保存提醒。

## 界面预览

![运行图界面](Docs/UserGuide/20261118/assets/界面_密集运行图.png)

## 构建与运行

需要 macOS 14 或更高版本，以及 Swift 6 工具链。

```sh
git clone https://github.com/MRJimmy511/QETRCMac.git
cd QETRCMac
swift run QETRCMac
```

构建 Release 版本：

```sh
swift build -c release
```

运行测试：

```sh
swift test
```

Qt 参考测试的环境配置见 [Tests/QtReference](Tests/QtReference/README.md)。

## 使用文档

- [使用说明书（PDF）](Docs/UserGuide/20261118/QETRCMac使用说明书.pdf)
- [教程、可编辑文档与教学 CSV](Docs/UserGuide/20261118/)
- [开发与验收记录](Docs/)

## 近期计划

- 优化大型运行图的滚动、缩放和选择性能。
- 增加修饰键＋滚轮操作，分别调整时间轴和里程轴。

## 项目来源

本项目基于 [CDK6182CHR/qETRC](https://github.com/CDK6182CHR/qETRC) 进行 macOS 原生重构，文件格式与业务逻辑参考 qETRC 1.9.10 / R81。

许可证见 [LICENSE](LICENSE)。
