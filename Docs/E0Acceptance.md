# E0：AppKit 原生生命周期桥可行性验证

日期：2026-10-16（Asia/Shanghai）。基线 `880c141`，开始时工作区干净。结论：**本机、当前 SwiftUI/AppKit 版本下，E0 限定的原生关闭/退出事件桥接通过真实 GUI 验收。** 正式文档保存/放弃/取消、退出队列及文件登记均尚未接入；普通启动仍默认放行关闭和退出。

## 文件与所有权

| 文件 | 变更 |
|---|---|
| Sources/QETRCMac/Platform/WindowLifecycleBridge.swift | 新增窗口 delegate 桥、原 delegate 转发、解绑恢复和 NSViewRepresentable 附着 |
| Sources/QETRCMac/Platform/ApplicationLifecycleBridge.swift | 新增 NSApplicationDelegateAdaptor 使用的退出事件适配器 |
| Sources/QETRCMac/Platform/E0LifecycleProbe.swift | 显式环境变量开启的 E0 验证菜单、按窗口的一次性放行和 JSONL 事件记录 |
| Sources/QETRCMac/QETRCMacApp.swift | 10 行差异：窗口附着、App delegate、探针命令及原先缺失的标准关闭菜单/Command-W |
| Tests/QETRCMacTests/LifecycleBridgeTests.swift | 新增 8 项定向测试 |
| Docs/E0Acceptance.md | 本记录 |
| Docs/Evidence/E0/ | 保留最终事件、早期失败事件和两张实际窗口截图 |

WindowGroup 和 DiagramWindow 仍创建并持有原 Workspace；Session 仍唯一持有文档。窗口桥只持有弱窗口、弱原 delegate 和判断/事件闭包，没有文档、历史、检查点或保存服务。App 退出桥默认 terminateNow，E0 探针开启后按受控开关返回 terminateCancel/terminateNow。没有实现 terminateLater 协调或正式文档保护。

没有修改 Session、WindowState、Workspace、保存服务、事务、Domain、Renderer、绑定、业务算法、既有测试、Package.swift 或正式应用 plist。未改 upstream/legacy-mac，未处理 S1 Qt GUI 依赖。

## 与 SwiftUI delegate 共存的实证

最初在 viewDidMoveToWindow 立即安装时，窗口原 delegate 为 nil。首轮 PID 71132 的真实红钮操作关闭了窗口，未进入 windowShouldClose。该失败没有被算成通过；早期日志见 Evidence/E0/early-attachment-failure.jsonl。

第二轮改为首次激活后安装，真实捕获到 SwiftUI 的 AppKitWindowController，红钮能被拒绝。随后复核发现首次激活前还有保护缺口：先新增后台安装测试，复现 3 个失败断言，再做最小修正。

最终实现等待原 delegate 已存在，通过公开的 NSWindow.didUpdateNotification / didBecomeKeyNotification 及 View 更新安装，不要求窗口先成为 key。最终 PID 72601 在 application-launched 前已记录 attached，原 delegate=AppKitWindowController；System Events 实测未激活窗口红钮，操作前后 frontmost 均为 false，窗口仍保留，事件 3–4 为 close-request/close-denied。

桥的 windowShouldClose 先执行受控判断，放行时继续调用原 delegate 的 windowShouldClose；windowWillClose 继续转发。其他可选回调通过公开 NSObject.responds/forwardingTarget 的普通 Cocoa 消息转发保留，单元测试实际验证 windowDidResize 的可选方法转发。这里没有修改任何方法实现，没有私有 selector、swizzling 或运行时注入。

若后续发现 delegate 已被替换，桥记录 delegate-conflict，不擅自夺回；解绑只在自己仍是 delegate 时恢复原 delegate，避免覆盖他方替换。最终 GUI 日志没有 delegate-conflict。

现有菜单原本缺少“关闭窗口”，Command-W 没有窗口关闭动作。E0 增加标准命令，使用 NSApp.sendAction(NSWindow.performClose) 走 responder chain。源码没有直接调用 NSWindow.close()。红钮及授权后的关闭均真实进入 windowShouldClose，再收到 windowWillClose。

## 实际 GUI 环境、目标和权限

- 操作者：Codex；实际使用获命令审核批准的 macOS System Events/osascript。辅助功能读取返回 true；没有更换规避权限的操作方式。
- 主机：macOS 27.0.1（26A434），arm64；Swift Package 最低系统仍为 macOS 14。构建使用本机 Xcode-beta 工具链；本结论不冒充 macOS 14 真机结果。
- 临时应用：`/private/tmp/qetrc-e0-gui.zvV7Le/QETRCE0Probe.app`，独立 executable=QETRCE0Probe，bundle ID=org.qetrc.e0probe，版本 0.1.0-E0。
- 最终可执行文件 SHA-256：`dbd37f492ef9ac551276580b84b625eb02a90d55e41059fdba194d3b54f5a33b`，与最终 .build 产物一致。
- 测试模式只有同时提供 QETRC_E0_PROBE=1 和 QETRC_E0_EVENT_LOG 才开启；普通模式无 E0 菜单，不产生探针事件文件。放行开关仅为试验，不检查文档脏状态。
- 临时输入 fixture.pyetgr / fixture.json 来自 Tests/Fixtures/Compatibility/qt-type-config.pyetgr 的副本；SHA-256 为 `3b0380c8254715f595a0db590ff96cc577863dbc37193e6ddf06a2d542397f9a`。中间候选通过真实文件面板成功打开，窗口标题变为“兼容基线”。没有保存或覆盖任何真实运行图。
- 所有 GUI 脚本均限定已知临时 PID；截图使用指定测试窗口号的 screencapture -l，未截取其他应用。没有关闭其他应用或非测试窗口。

最终候选 PID 72601（21:23:17–21:25:22）；最终普通模式 PID 72935。更早候选 PID 71132、71419、71630，普通模式 PID 72147。全部由原生关闭/退出流程正常结束，相应启动会话退出码均为 0，未使用 kill 或直接窗口 close 清场。

## 原生操作验收矩阵

以下事件序号来自保留的最终 Evidence/E0/events.jsonl，时间字段为 UTC（换算本地加 8 小时）。截图已实际打开查看。

| 验证项 | 实际操作和预期 | 实际结果/证据 | 结论 |
|---|---|---|---|
| 后台红钮 | 尚未激活时点测试窗口 10223 红钮；应拒绝且保留窗口 | frontmost=false → false；事件 3–4，目标 10223 | 通过 |
| Command-W | 前台窗口实际键入；应进入关闭桥并拒绝 | 事件 5–6；全屏重复 29–32 | 通过 |
| 菜单关闭 | File→关闭窗口；应进入同一桥 | 事件 7–8；授权后事件 42–45 | 通过 |
| Command-Q | 实际键入；应进入应用退出桥并拒绝 | 事件 9；重复 33–34；最后授权事件 47–50 正常退出 | 通过 |
| 菜单退出 | 应用菜单→Quit QETRC E0 Probe | 最终事件 10 拒绝；前一候选 PID 71630 的 53–55 授权/允许/退出已实际验证，保留在 activation-candidate-events.jsonl；该轮与最终应用退出桥代码相同 | 通过 |
| 拒绝后可用 | 拒绝后新建窗口、打开/完成分析 Sheet、最小化和全屏 | 最终事件 11 新窗口；截图 sheet.png；完成后继续操作成功 | 通过 |
| 授权关闭 | 探针菜单只授权下一次；再用原生入口关闭 | 10228 Command-W：16、19–21；10223 红钮：37–40；10244 菜单：42–45 | 通过 |
| 多窗口隔离 | 仅授权 10228，实际点未获授权的 10223 红钮 | 16 授权 10228；17–18 拒绝 10223，两窗口仍在；随后 19–21 只关闭 10228 | 通过 |
| 重复请求 | 重复 Command-W、Command-Q | 29–32 两次关闭均拒绝；33–34 两次退出均拒绝；窗口仍在，未重复关闭其他窗口 | 通过 |
| Sheet | 分析 Sheet 呈现时 Command-W、Command-Q | sheet.png 确认真实呈现；父窗口红钮禁用；W 未进入父窗口关闭桥，父窗口保留；Q 进入退出桥并拒绝，事件 22 | 通过（事件边界） |
| 最小化 | 窗口最小化时退出，随后恢复 | AXMinimized=true，事件 23；25 拒绝退出；恢复后仍可进入全屏并继续请求 | 通过 |
| 全屏 | AXFullScreen=true 时重复关闭和退出 | 26 记录 fullscreen=true；29–34 拒绝；fullscreen-denied.png；35 恢复普通状态 | 通过 |
| 普通启动 | 不带探针环境变量启动最终产物 | PID 72935 无 E0 菜单；Command-W 关闭窗口，Command-Q 退出，进程退出码 0 | 通过 |

Sheet 的注意事项：动画期间曾读取到 AX sheet 数量为 0、画面暂时收起，随后 Sheet 仍可呈现；最终通过真实“完成”按钮结束。不能据瞬时 AX 数量宣称 Sheet 草稿已保留或丢失。本轮没有编辑草稿，也没有验证所有 Sheet 类型；正式关闭/退出与草稿的协调留在后续授权阶段。原生 Sheet 禁用父窗口关闭按钮、把 Command-W 留给 Sheet/responder chain 时，没有父窗口 windowShouldClose 日志是预期边界，不伪造一次被桥拒绝的父窗口事件。

GUI 自动化重试也如实保留：打开面板初次按回车未提交，后按准确 Open 按钮成功；“完成”按钮初次层级定位错误，读取 AX 树后通过 button 1/group 1/sheet 1 正确操作；全屏切换动画中有一次 AX window 1 不可见，稳定后窗口及 delegate 复核正常。这些脚本定位失败没有被计作应用功能失败，也没有被算作已执行成功操作。

## 自动化、证据和哈希

- 修改前完整回归：269 项通过，两个 Qt 探针启用。
- 先建立桥接测试，原基线因缺少桥接类型不能编译；实现后 6 项通过。
- 增加窗口创建/激活时机测试后 7 项通过；后台安装缺口先复现 1 个测试/3 个失败断言，修正后最终 **8 项定向测试通过**。
- 最终完整 swift test：**277 项通过，0 失败，0 跳过**。两个 Qt 探针均实际启用，s1ActualQtTypeManagerRoundTrip 和 matchesOriginalQtConfigGeometryFixtures 通过。原 Qt QFont/TypeManager 异常夹具警告保留，不是测试失败。
- 最终测试日志 `/private/tmp/qetrc-e0-final-full.log`，约 1.024 秒执行测试；定向日志 `/private/tmp/qetrc-e0-targeted-final.log`；后台缺口复现 `/private/tmp/qetrc-e0-background-before.log`。
- 自动测试验证代理方法、原代理否决、可选回调转发、解绑不覆盖他方代理、窗口隔离、默认行为和安装时机；这些均与上表真实 GUI 验证分开，不将模拟通知算成原生操作。
- upstream **710/710 SHA-256 一致**；legacy-mac 工作区干净。
- 修改前记录的 47 个既有 Sources/Tests/Package/Packaging 文件中，仅允许修改的 App 入口变化，其余 **46 个保护文件全部一致**。所有既有 269 项测试源码均未修改。
- git diff --check 通过。不修改领域、保存、事务及窗口状态语义，没有第二份文档所有权。

保留在仓库的证据（临时目录其余脚本/日志可能被系统清理）：

| 路径（相对本文件所在 Docs） | SHA-256 |
|---|---|
| Evidence/E0/events.jsonl | 65de5be3d130dfc5608c3ae77434be1a6473f9e3cf040eb412229bd1c251b490 |
| Evidence/E0/activation-candidate-events.jsonl | 01b8aef3740515bd6d2e5d0704cf2ae6f2321d2d4899515e51ac78c724835cbb |
| Evidence/E0/early-attachment-failure.jsonl | 4a3b210c715698e28b8013742d2f35bb851a6212746f3b0959561f13e8a5b701 |
| Evidence/E0/sheet.png | 92bed8936086fd48e136836ac04a0976c4b6bde82c0384e00f721b8a2cfa5532 |
| Evidence/E0/fullscreen-denied.png | a3c960ce67cc7c759f3e08fe8c7b30c0dbd81a50d607bae9276dbec95ee4b41e |

## 验收结论和剩余风险

E0 的公开 AppKit 桥接可行性在本机通过，保留最小桥接、探针及证据，建立独立本地提交，不推送远端。

这不是正式未保存文档保护：默认模式仍允许关闭/退出；E0 单次授权没有绑定 DocumentStateID/generation，也没有保存、放弃、取消状态机。没有实现 terminateLater、文件冲突处理、诊断保存策略或系统注销实验。S1 实际 Qt GUI 往返仍待验。

SwiftUI 的具体 delegate 管理仍有系统版本依赖；当前捕获到的类名仅作为观察结果，不用它判断安装。未来 delegate 替换可能绕过桥，本轮记录冲突、不自动争抢；macOS 14 和其他系统版本未做真实 GUI 验证。Sheet 的所有草稿及退出副作用未覆盖。上述限制必须在后续正式生命周期接入前保留，不能据 E0 声称已防止文档丢失。

E0 提交后立即停止，不进入 E1–E6。
