# E3：应用级文件登记、重复打开与跨 Session 写入保护

日期：2026-10-17（Asia/Shanghai）。基线 `245d04a`，主仓库开始时干净。结论：**E3 限定的文件登记与写入安全专项验收通过**。实际窗口重复打开、别名激活、关闭释放、冷启动及 GUI 跨窗口另存拒写已验证。另发现且在基线复现 Inspector Undo 崩溃，单独列为未修复 GUI 风险，不声称整应用 GUI 或 Undo/Redo 全部通过。没有进入 E4–E6。

## 修改清单

以下源文件路径相对于 Sources/QETRCMac/：

| 文件 | 用途 |
|---|---|
| Application/FileIdentity.swift（新增） | 路径槽、当前资源身份、卷大小写规则、明确身份解析/比较结果及磁盘版本摘要 |
| Application/OpenDocumentRegistry.swift（新增） | 应用共享登记、弱 Session/窗口回调、打开预约、写入许可、冲突与释放 |
| Application/ApplicationFileOpenRouter.swift（新增） | 原生文件打开、冷启动待处理队列、别名合并、新窗口交接；仅扩展 App delegate 的公开文件打开方法 |
| Platform/RegistryWindowAttachment.swift（新增） | 准确附着宿主窗口，激活/恢复最小化窗口，监听真实 willClose，不替换 Delegate |
| DocumentSession.swift | 自动加入共享 Registry；保留可注入实例用于隔离测试；sourceURL 变化刷新登记 |
| Application/DocumentSaveService.swift | 编码前预约、实际写前复核、写后刷新、完成回调之后精确释放 |
| DiagramWorkspace.swift | 打开前查重，解码前预约，成功提交前复核；共享导出边界取得许可 |
| Application/DocumentLifecycleCoordinator.swift | 仅将默认 hasConflictingOperation 依赖转发 Registry；状态机转换规则不变 |
| QETRCMacApp.swift | 附着窗口登记；提供独立 OpenWindowAction；关闭 SwiftUI 的重复外部场景创建 |

新增测试 `Tests/QETRCMacTests/OpenDocumentRegistryTests.swift`；新增本文档、`Docs/Evidence/E3/GUIRecord.md`、两张指定窗口截图及 `protected.sha256`。未移动已有文件，所有旧测试保持原样。

## 身份与磁盘版本

FileIdentity 对本地 URL 标准化并解析符号链接，保存原请求 URL 用于实际写前重新解析，避免只检查已缓存的解析路径。采样的资源身份为卷号、文件号和创建日期；另保存已存在父目录的身份、目标名及文件系统报告的大小写规则。既有文件的资源身份识别硬链接；父目录身份与名称槽识别尚不存在的目标，以及原子保存更换资源后的同一路径。

名称不统一转小写：大小写敏感卷精确比较，大小写不敏感卷按 caseInsensitive 比较并做规范化 Unicode 表示。身份解析明确返回 identified/unavailable；比较返回 same/different/uncertain，无法可靠识别时抛错而不是默认放行。未知卷能力、不可访问身份、非普通写入目标等保守拒绝。不是永久 inode 字典：每次操作重新采样，成功原子保存后更新活动来源和排队保存的版本预期；保留采样资源只是辅助别名/移动检测。

FileDiskVersion 包含资源身份、修改时间和 SHA-256 内容摘要。打开预约采样，解码完成提交前复核；保存对活动来源和目标预约分别进行有限版本检查。外部原地修改、同内容原子替换、删除，以及编码期间变化，均有确定性测试返回 externalChange。成功保存新副本可恢复，不错误清空脏状态或历史。

这不是文件监视、NSFileCoordinator 或跨进程锁。采样/读取/比较与实际写盘间仍有外部竞争；资源标识、创建日期及大小写规则受文件系统提供能力限制，不能声称对所有网络/虚拟卷绝对可靠。

## 登记与许可生命周期

DocumentSession 默认使用唯一 OpenDocumentRegistry.shared。Registry 不保存 DiagramDocument、快照、历史或 isDirty，只持有文件元数据、弱 Session、窗口身份及弱窗口激活闭包。Session 替换文档使 sourceURL 清空、移除旧活动来源声明；源安全元数据仍按 E2 替换规则处理。窗口真实 willClose 后关闭登记，不因 shouldClose 被拒绝而释放。Session 释放后弱条目及孤立预约在下一次操作清理。

许可包含独立 UUID、Session registryID、documentID、requestID、operation 和 FileIdentity。save 在编码前取得许可，并一直持有到队列等待、真实写入、状态确认和完成回调结束。实际写前重新检查原请求 URL、文档身份、所有占用和磁盘版本。只有同一 Session/同一 documentID 的 save 请求可以共享目标，继续由 S2-C 同步 MainActor FIFO 写盘；不同 Session 或 export/open 冲突明确拒绝，不伪装后台并发队列。

编码/写入失败会释放其许可；另存取消尚未发起保存，不产生预约。旧回调只能释放完整匹配的旧 token，不会删除后续预约。文档替换或窗口关闭不会提前丢掉仍在执行/准备中的写入许可：旧请求随后失效并退出时精确释放；否则同步重入可能趁旧操作尚未结束抢写文件。没有死锁等待或随机延时。

成功写盘仍先保留 S2-C 磁盘凭据与确认事实，再刷新身份。写后身份读取异常不会把真实成功改成“没写过”，而会将后续写入保守阻止。没有修改 generation、stateID、savedStateID、checkpoint、FIFO 顺序或 Undo/Redo 语义。

## 打开路由与窗口边界

- Workspace.requestOpen 先查活动来源/在途预约，再沿用既有脏文档替换确认；重复文件只激活原窗口，不重复解码，不覆盖任一内存文档或 WindowState。
- Workspace.open 在解码之前取得打开预约；失败释放；提交前检查版本。同一目标的其他打开/保存被拒绝或由应用路由合并，不能产生第二个独立可写副本。
- 系统文件事件统一进入 ApplicationFileOpenRouter，公开实现 application:openURLs: 和 application:openFiles:。已登记文件激活原窗口；新文件先以应用级 incoming-open 身份预约，待新 WindowGroup 窗口出现后同步交给 Workspace 的 Session 预约。两个冷启动别名请求会合并，编码/保存也不能覆盖这类尚无 Session 的在途打开目标。
- 未知新文件使用新窗口，不强行替换现有脏文档，因此不依赖 E4 的正式离开 Sheet。取消/失败只清理对应 incoming ID。原生系统打开失败信息保留在 lastFailure/Workspace.status，本轮没有新增统一错误 Sheet。
- SwiftUI 不再同时用 onOpenURL 创建另一条路由；WindowGroup 使用 handlesExternalEvents(matching: []) 禁止重复外部场景。正常新建仍走 openWindow(id: diagram)，没有引入 DocumentGroup/NSDocument 或全面替换 WindowGroup。
- 与 Apple 公开 [Scene 外部事件 API](https://developer.apple.com/documentation/swiftui/scene/handlesexternalevents(matching:)) 相符：本轮原生文件路由显式创建目标，SwiftUI 不再额外处理外部场景创建。仅设置 [View 事件偏好](https://developer.apple.com/documentation/swiftui/view/handlesexternalevents(preferring:allowing:)) 的早期候选经实际 GUI 验证不足，未保留该候选。
- CSV/TRF 等合并导入没有被登记为独立完整文档打开；现有 TRC 完整替换打开仍走原 Workspace.open 和强制另存规则，不把 CSV 合并等同完整运行图打开。

sourceURL 仍保留旧公开写接口用于兼容：外部代码直接赋值会产生来源声明；如造成重复声明，实际写边界会拒绝冲突，而不是让两者都能写。不能通过任意内部代码伪造 Registry/注入不共享实例来声称应用级保护有效；正式 App 所有 Session 使用共享实例，隔离实例仅供明确依赖注入测试。

## 保存、导出和 E2

普通保存、另存与直接 saveService.save 都走相同许可；A 不能覆盖 B 的活动文件，两 Session 不能预约同一新路径。别名在预约及真实写前重新检查。共享 writeExport 同样预约并校验，不能覆盖任何活动完整文档或 E2 受保护原始来源，包括确认的硬链接/符号链接。

E2 的 ImportedDocumentSource/ImportSafetyPolicy 没有另建副本或降低规则。Registry 调用各活动 Session 的原有 validateWriteTarget：A 另存后即使原文件不再是其活动保存 URL，B 也不能趁机覆盖 A 仍保护的原始来源。A 关闭/释放或替换文档后相应会话级保护不再作为全局占用；这符合来源元数据生命周期，不是永久文件封禁。

导出不调用完整保存确认，不改变 sourceURL、检查点或 Undo/Redo。E1 默认冲突钩子现在能看到真实文件预约，但仍未接入正式关闭/退出 GUI；E0 关闭/退出代码字节未变。

## 测试与失败记录

先建立三项只使用原接口的复现：重复打开会替换第二窗口文档、直接保存覆盖另一 Session、导出覆盖另一 Session。修改前 **3 项测试共 5 个失败断言**，见 `/private/tmp/qetrc-e3-before.log`；实现后通过。

首轮完整回归还暴露“已删除来源父目录阻止所有无关文件”，没有改旧测试：将明确不存在的当前来源与权限/身份未知分开处理，保留其采样声明，但不对无关目标读取不存在父目录。修复后原完整回归通过，再新增独立回归覆盖存活 Session 的来源父目录被删除场景。

最终新增 **25 个测试函数**，参数化输入不重复计数，覆盖：

- 原路径/规范化路径/符号及硬链接重复打开，激活且不再解码坏掉的磁盘文件，不弹另一窗口的丢弃确认。
- 打开预约合并/拒绝、失败重试、incoming 冷启动队列、旧取消不释放新预约、每个文件仅请求一个窗口。
- 未存在目标、同名不同大小写、原子保存身份更新、确认不同目标可正常保存。
- 直接服务及 encoder/writer/completion 重入跨 Session 拒绝；编码失败、写入失败及另存取消释放。
- 同文档 FIFO（既有 S2-C 测试继续通过）、旧请求与新 documentID、关闭期间许可保持、真实别名在编码时重定向。
- 窗口关闭/替换/Session 释放清理，非 Delegate 附着及 E1 默认冲突检查。
- E2 原始来源在另存后仍全局保护，导出边界保护。
- 外部原地修改/替换/删除/编码期间修改拒写；Session、修订、历史和 WindowState 不变。

最终完整 **352 项通过，0 失败、0 跳过**（327 + 25），约 1.486 秒。所有旧测试保留。两个 Qt 探针实际启用：

```
QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe
QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe
```

s1ActualQtTypeManagerRoundTrip、matchesOriginalQtConfigGeometryFixtures 实际通过。S1 稀疏/部分画笔、S2-A/B/C/D、E0–E2 回归继续通过，探针不是实际 Qt GUI 往返。

大小写敏感性不只做模拟：独立临时 HFSX 卷上的 `registryVolumeCaseAwareReservations` 实际通过 1 项，Case/case 分别预约并写成不同文件；普通完整回归则验证本机原卷大小写规则。临时卷已正常卸载。

日志：baseline `/private/tmp/qetrc-e3-baseline.log`；复现 `qetrc-e3-before.log`；首轮失败 `qetrc-e3-regression-first.log`；修复后 `qetrc-e3-regression-second.log`；定向 `qetrc-e3-targeted-router-final.log`（该次 24 项，随后追加大小写卷测试）；卷实测 `qetrc-e3-case-volume.log`；最终完整 `/private/tmp/qetrc-e3-final-full.log`（含全部 25 项）。临时日志可能被系统清理。

## GUI、哈希和结论

实际步骤、观察结果、早期失败、测试 PID、截图和已证明存在于 245d04a 的 Inspector 崩溃详见 [GUIRecord.md](Evidence/E3/GUIRecord.md)。本轮限定文件安全 GUI 通过，不代表 Inspector Undo 崩溃通过。文件来源副本始终未被覆盖；未修改真实用户数据。

upstream **710/710 SHA-256 一致**。修改前记录 64 个既有源码/测试/Package/Packaging 文件；只修改上表 5 个既有源码文件，其余 **59/59 保护文件一致**，可运行 `shasum -a 256 -c Docs/Evidence/E3/protected.sha256` 重核。包括全部旧测试、Domain、时间/绑定、Renderer/Canvas/Export、WindowState、E2 兼容层、E0 两桥/探针及事务/历史/检查点实现。legacy-mac 仅有原先未跟踪 .DS_Store，未删除或提交。git diff --check 通过。

E3 的自动化与文件安全 GUI 专项达到限定验收门槛，建立独立本地 Git 提交，不推送。仍须明确保留：

1. Inspector 新增选中列车后 Undo 的数组越界：已在未改基线相同位置复现，本批次不修；整应用不能被称为无 bug。该 GUI Undo/Redo 项失败，与 Registry 的身份/历史自动化验证分开。
2. 外部进程 TOCTOU、文件系统身份重用及特殊卷能力边界；没有 NSFileCoordinator、后台监听或跨进程锁。
3. macOS 14 和其他系统版本未做真实 GUI；未直接操作 Finder 双击、所有多文件/恢复/Sheet 组合，不冒称 E6 系统集成验收。
4. 正式关闭/替换保存确认和多文档退出尚未实现；E0 默认仍允许离开未保存文档，不能把 Registry 当成 E4/E5 关闭保护。
5. S1 实际 Qt GUI 往返依赖问题仍待验；不在本轮处理。

## 中断后的收尾复核

2026-10-17 仅恢复收尾：HEAD 仍为实施基线 `245d04a`，没有重复实施 E3。最终完整日志仍可读取，确认 352 项通过、0 失败、0 跳过及两个 Qt 探针通过；源码、测试、Package 和 Packaging 均未在最终日志之后修改，因此不重复运行完整测试。日志 SHA-256 为 `9b824ecad00ca6fd71bf2f8d4e0aa2c35b101014a6970df3c671770bd1a776c9`。

重新执行 upstream 与保护清单审计，分别为 710/710 和 59/59 一致；两张 GUI 截图哈希与 GUIRecord 一致，git diff --check 通过。已在基线复现的 `WorkspaceView.swift:361` 崩溃列为独立遗留缺陷 **UI-UNDO-001**，本次未修改其代码或将失败改判通过。只将 E3 源码、测试、文档及证据加入本地提交；legacy-mac 未跟踪 .DS_Store 保持不动。

提交号见 Git 历史及交付报告。完成后停止，不进入 E4–E6，不启动 S1 GUI 验收，不修复其他业务问题。
