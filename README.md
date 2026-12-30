<p align="center">
  <img src="Packaging/Assets/Logo.png" width="128" alt="qETRC 图标">
</p>

# qETRC macOS

qETRC 的 macOS 原生版本，使用 Swift 和 SwiftUI 开发，用于铁路运行图的查看、编制、分析和导出。

## 下载与安装

**最新版本为 1.2.0。** 新增统一的列车创建与自动排图入口，可指定发车时刻或发车范围、起讫站和停车计划。贪心排图可选择原图优先或新列车优先，共用车站与追踪间隔、会让和越行约束，联合求解整体平移及多站停车时间，以总调整量作为主要选优依据。可预览、确定或撤销调整方案，不自动删除任何既有运行线。保留 1.1.2 的智能标尺推定与查看功能。

[下载 1.2.0 安装包](https://github.com/MRJimmy511/QETRCMac/releases/download/1.2.0/qETRC-macOS-1.2.0.dmg) · [1.2.0 发布说明](https://github.com/MRJimmy511/QETRCMac/releases/tag/1.2.0)

打开 DMG，将 qETRC 拖入“应用程序”。支持 macOS 14 及以上，安装包包含 Apple Silicon 和 Intel 两种架构。当前安装包尚未经过 Apple 公证；如被系统拦截，请按系统“隐私与安全性”提示处理。

[更新记录](CHANGELOG.md)

## 主要功能

- **运行图绘制**：多线路、多页面、跨午夜运行线，以及车次、时刻和站名标注。
- **列车与时刻表编辑**：秒级到发时刻、运行线拖动、复制、拆分、合并和区间换线。
- **线路管理**：维护车站、里程、上下行方向、标尺和天窗。
- **交路与径路**：编排列车接续，设置列车经由的线路和区段。
- **排图工具**：从列车时刻分组推定标尺，按上下行标尺插值，支持时刻修正和贪心排图。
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

Qt 参考测试的构建和完整回归入口见 [Scripts](Scripts/README.md)。

## 使用文档

- [使用说明书（PDF）](Docs/UserGuide/20261118/QETRCMac使用说明书.pdf)
- [教程与可编辑文档](Docs/UserGuide/)
- [教学 CSV 示例](Data/Examples/)
- [开发文档与项目结构](Docs/README.md)

## 项目目录

|目录|内容|
|---|---|
|`Sources/`|Swift 应用与业务代码|
|`Tests/`|自动化测试、回归夹具和 Qt 对照工具|
|`Packaging/`|应用打包配置和图标|
|`Data/`|教学示例及本机原始资料|
|`Docs/`|使用说明、设计依据和最终验收摘要|
|`Scripts/`|构建、打包和验证入口|

## 常用视图操作

- 普通滚轮纵向滚动，Shift＋滚轮横向滚动。
- 点击运行图空白处或按 Command＋Shift＋D 聚焦画布。方向键移动视图，Shift＋左右切换列车，Shift＋上下切换时刻点。
- 在「列车 → 车次字头说明」查看 2026 版客运、货运和路用列车的字头说明。
- Command＋滚轮调整时间轴，Option＋滚轮调整车站轴。
- 触控板捏合整体缩放；工具栏可精确设置比例。

密集运行图的连续交互仍有优化空间。

## 项目来源

本项目基于 [CDK6182CHR/qETRC](https://github.com/CDK6182CHR/qETRC) 进行 macOS 原生重构，文件格式与业务逻辑参考 qETRC 1.9.10 / R81。

本项目以 [GNU GPLv3](LICENSE) 开源，保留原 qETRC 项目的来源与许可声明。

## 作者联系

macOS 版维护者：MRJimmy511

邮箱：[jimdeng511@outlook.com](mailto:jimdeng511@outlook.com)

问题与建议可提交至 [Issues](https://github.com/MRJimmy511/QETRCMac/issues)。
