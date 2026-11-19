# S2-A：DocumentSession 单一文档所有权验收

日期：2026-10-15（Asia/Shanghai）。实施基线为 `40d94c7`，其父提交 `babd67d` 为 S1 兼容修复。开始时 Git 工作区干净。

## 范围与最小迁移方案

本批次只迁移内存中的权威文档存储，不改业务算法、文件格式、界面功能或保存/撤销策略。

| 文件 | 改动与目的 |
|---|---|
| Sources/QETRCMac/DocumentSession.swift | 新增 `@MainActor @Observable` 类，只存储一份 `DiagramDocument`，提供可观察的文档所有者 |
| Sources/QETRCMac/DiagramWorkspace.swift | 以固定的 `let session` 替换原文档存储；保留 `document` 名称与读写接口，通过 get/set/_modify 转发到 Session；初始化仍按原逻辑补充标签定义 |
| Tests/QETRCMacTests/DocumentSessionTests.swift | 新增 15 项所有权、观察通知、Binding、文件操作和历史回归测试 |
| Docs/S2AAcceptance.md | 本批次实施、验收与边界记录 |

原有文件没有搬迁；Workspace 的业务方法、界面选择、URL、脏标记、快照历史与文件面板实现均未调整。没有新增 UndoManager、事务接口、保存检查点或新的文件生命周期。

## 所有权与兼容边界

`DiagramDocument` 仍是原来的 Swift 值类型。每个 Workspace 初始化时创建自己的 Session，且该引用不可替换。Workspace 不再有储存文档的第二个属性，也没有 didSet 同步、复制回填缓存或双向同步协议。

原来的 `workspace.document` 是计算属性：读、整体赋值和借用修改均指向 `session.document`。`_modify` 直接转发借用，避免每次嵌套数组修改都通过门面取出、写回整份文档。所有现有方法仍按原顺序操作该入口，未重写算法。

Session 负责文档数据的 Observation；Workspace 的现有窗口状态继续由 Workspace 自身观察。通过门面读取文档仍会跟踪 Session 的属性；SwiftUI `Bindable` 的文档 Binding 可以直接写回 Session，无需修改 View 或 App。

历史记录、编码输入及局部运算中的值副本属于快照，不是第二份需要同步的权威文档。打开、新建、撤销和重做只替换 Session 内的文档值，Session 身份保持不变。

未提供把同一 Session 注入多个 Workspace 的构造接口，以免在本阶段形成同一文档配多套 URL/历史/脏标记的状态。两窗口使用各自的 Session 与现有历史。

## 分步验证

1. 修改前启用两个既有 Qt 探针运行完整基线：197 项通过，0 失败，无跳过，测试执行约 1.011 秒。
2. 新增 Session 后，先运行 3 项独立测试：值快照隔离、嵌套修改观察和整体替换观察，全部通过。
3. 新增 Workspace 集成测试后，在未接入 Session 的代码上确认编译被缺少 `Workspace.session` 接口拦截。新增测试夹具最初另有原始字符串分隔符错误，已修正；不将此语法错误记作所有权缺陷证据。
4. 接入计算属性 get/set 后，新增 15 项测试全部通过，约 0.025 秒。
5. 补齐 `_modify` 后，运行所有权、部分业务操作和 S1 定向回归：发现 39 项，其中 35 项执行通过、4 项因该次未设置 Qt 探针环境变量而跳过，无失败。该次结果不计为跨端验证。
6. 最后重新启用两个 Qt 探针运行完整 `swift test`：**212 项通过，0 失败，无跳过**，测试执行约 0.747 秒（增量构建约 0.43 秒）。现有测试未删除、改名、改断言或放宽条件。

212 是测试函数统计，即 197 + 15；参数化用例不重复累加。最终日志保留在临时文件 `/private/tmp/qetrc-s2a-verification.P4kT4T/full-swift-test.log`，可能被系统清理。Qt 默认配置回退和 QFont 的既有提示仍可见，不视为 GUI 验收证据。

最终完整回归命令：

```sh
QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe \
QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe \
swift test
```

这些探针为先前构建的本地临时产物，使用未变化的 upstream。临时产物不存在时，可按 `Tests/QtReference/build_type_config.sh`、`Tests/QtReference/build.sh` 重新构建并替换路径。

## 新增回归覆盖

- Session 与输入/读取快照的值隔离；嵌套编辑和整体替换发出 Observation 通知。
- Workspace 和 Session 立即读取同一当前值；门面的整体替换、嵌套集合修改和 `inout` 编辑写入同一所有者。
- Session 修改能够使 Workspace 的文档读取失效；Workspace 命令修改能够使 Session 观察失效。
- 原生 SwiftUI `Bindable(workspace).document` 的嵌套 Binding 写回，以及 Session 修改后的 Binding 读取。
- 初始化补充标签定义的既有行为；窗口筛选、缩放、检查器与选择不改变文档；两窗口文档和历史独立。
- 命令编辑、撤销重做、编辑后清除 redo 分支；历史恢复不替换 Session。
- 脏文档打开确认、成功打开清除旧历史；失败打开保留文档和历史。
- 新建文档重置 URL、脏标记及历史，但保留 Session。
- 保存使用当前 Session 文档，成功后清除脏标记且保留历史；保存失败保留文档、URL、脏标记和历史。测试仅使用独立 UUID 临时目录及其文件，保存失败通过向该目录写文件触发。
- S1 稀疏类型配置经历打开、修改、撤销重做、实际文件保存后，缺失 line_styles、未知根字段、部分单车颜色、显式零宽/NoPen 仍保留，重开有效线宽为 2.75。

本批次未启动 GUI 应用或做实际 GUI 操作。SwiftUI Binding/Observation 自动化回归与编译通过不等同于新增 GUI 验收；S1 的既有 GUI 结论保持不变。

## 范围与哈希审计

upstream 基线清单 710/710 SHA-256 一致；legacy-mac 工作区干净，本批次未写入这两个目录。

修改前后对原有 Sources、Tests 和 Package.swift 的 36 个保护文件逐项比较 SHA-256，全部一致。此集合仅排除本次允许修改的 DiagramWorkspace.swift；新增 Session 和测试不在旧文件集合中。重点文件的校验值如下：

```text
aa2c6573e5814ff3cdd9192a39465a7d0bd7e51ee1907b9d7e6a3540b6a96c53  Sources/QETRCMac/Domain.swift
2cc728e459403349ebf6191bd4fcbc968b5e086495e33ef96c405817e403bfcc  Sources/QETRCMac/TrainRailwayBinding.swift
10d8c6654b2da829e8cf4a3fe4133ddcf24f796e3b2e8fd214911dbb7e300853  Sources/QETRCMac/DiagramCanvas.swift
f8301cd4ab02f3c83e7293c55fffcc0b5cad6e4d9b2f17831cb18d9c4adc6ba1  Sources/QETRCMac/DiagramExport.swift
3f3d70ed456e829e5ea05ca1c4e392deac4614052b328524d4d97e5d63ffe75d  Sources/QETRCMac/TrainOperations.swift
79b936da6f0761bb9e5f543154a3850f4a3c0526d70e7db85d190b8d7408eb57  Sources/QETRCMac/TimetableInterpolation.swift
fbc5e51fb6a6ad412d287af56760388aa884618f0a036fbd16ed6357671bcf6e  Sources/QETRCMac/DocumentHistory.swift
3bfa09297b34a2a87c64e7284de119c32b721c5d7c9378272b30b2b6e0f790b1  Sources/QETRCMac/WorkspaceView.swift
a5c0df3d251db9b77b747111e6f1866451c6bd75d45f22e1600c3a9c169192e6  Sources/QETRCMac/QETRCMacApp.swift
0cbfb142c7fbcdc7f061b1bed69eae7702f29bd44daf43816b2963d1ec42abc5  Package.swift
```

Workspace 生产代码差异仅为文档属性与初始化入口；不存在时间、绑定、Renderer 或业务方法的改动。`git diff --check` 通过。独立本地提交包含上表列出的四个文件；提交号见交付报告和 Git 历史，不推送远端。

## 验收结论与保留风险

**S2-A 单一内存文档所有权目标满足验收标准。** 现有 UI 接口、值模型、兼容格式与业务命令保持不变，回归测试通过。

- Session 目前仅拥有文档数据，尚未接管 URL、脏标记、历史和保存生命周期；它们有意留在 Workspace，以保留现有语义。
- 低层 document 仍可直接修改，与原门面的能力一致；直接赋值不会自动记录撤销或设置脏标记。业务编辑仍应使用现有 Workspace 命令。本阶段不引入事务或强制变更入口。
- 现有撤销/重做后置脏、保存后历史仍保留等策略不变；未声称实现保存检查点或完成文档安全生命周期。
- 通过的是当前测试覆盖，未声称所有 GUI 行为或所有未知 JSON 对象都无风险。未实施专门的大型文件性能基准。
- S1 实际 Qt GUI 往返仍因缺少 SARibbonBar 依赖待验；本批次未处理，也未改变 S1 条件通过的结论。

S2-A 完成提交后立即停止，S2-B 至 S2-F 及其他修复均等待用户明确授权。
