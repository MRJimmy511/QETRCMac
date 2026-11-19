# S2-E6 最终限定验收报告

日期：2026-10-19（Asia/Shanghai）。实施与归档前基线：`2fb8f84`。

## 最终结论

**S2-E6：限定范围验收通过，保留已知风险。S2-A/B/C/D及S2-E0–E6已按各自授权的限定范围完成。**

项目负责人在本轮明确接受历史未归因事件、保守拒写策略、跨进程/文件系统边界、NSTableView警告及有限测试覆盖。风险接受仅适用于S2限定验收，**不是产品发布验收，不代表缺陷已修复或整个软件无缺陷**。

E6-GUI-001最终状态：**同名窗口疑点已解释；历史 externalChange 原因未归因；有限复测未发现可复现误拒写。**不认定为已证实的Registry重复登记缺陷，不标记为“技术修复完成”。

本轮仅归档此前完成的E6测试、两轮调查及最后限定取证证据，更新验收/风险记录并办理独立本地提交。没有修改生产源码或既有测试，没有新增GUI操作，没有推送远端。提交号以本批次Git提交记录及最终交付为准。

## 阶段状态

| 阶段 | 已有提交 / 结果 | 限定边界 |
| --- | --- | --- |
| S2-A 单一文档所有权 | ea0f231，通过 | Session唯一权威文档，Workspace兼容门面 |
| S2-B 事务及Undo/Redo | d40e4b9，通过 | 不宣称所有旧业务操作均已事务化 |
| S2-C 保存服务 | 6b2cfdf，通过 | 同步MainActor FIFO、真实磁盘确认及检查点，不是完整跨进程协调 |
| S2-D WindowState | 880c141，通过 | 临时窗口状态与文档状态分离，既有持久化业务属性不变 |
| E0 AppKit桥 | 1e72328，通过 | 自动化及真实GUI证据，非模拟回调代替GUI |
| E1 离开文档状态机 | 57bb8a5，通过 | 复用Session/保存服务，不新增权威文档或撤销系统 |
| E2 导入诊断/来源保护 | 245d04a，通过 | 安全元数据与当前活动文件登记分别保留 |
| E3 全局文件登记 | 37c52d6，通过 | 重复打开、跨Session写入许可，外部竞争仍有边界 |
| E4 原生关闭/替换 | e70d431，通过 | 真正保存/放弃/取消，保留修订和一次性授权检查 |
| E5 多文档退出 | 2fb8f84，通过 | 收集决定、最后统一复核，不提前关闭窗口 |
| E6 综合集成 | 本次归档，**限定通过** | 424项回归、真实GUI集成及版本比较取证，负责人明确接受残余风险 |

历史报告：[S2-A](S2AAcceptance.md)、[S2-B](S2BAcceptance.md)、[S2-C](S2CAcceptance.md)、[S2-D](S2DAcceptance.md)、[E0](E0Acceptance.md)、[E1](E1Acceptance.md)、[E2](E2Acceptance.md)、[E3](E3Acceptance.md)、[E4](E4Acceptance.md)、[E5](E5Acceptance.md)。

**未完成且未启动：S1实际Qt GUI双向往返、S3–S6，以及整应用发布验收。**本报告不扩大Qt/Windows全功能对齐或系统版本覆盖结论。

## 测试与源码对应核对

| 阶段 | 通过 / 失败 / 跳过 | 证据 |
| --- | --- | --- |
| E6前基线 | 410 / 0 / 0 | [baseline.log](Evidence/E6/baseline.log) |
| E6首次定向 | 6 / 1 / 0（4条断言失败，保留） | [initial-fifo-failure.log](Evidence/E6/initial-fifo-failure.log) |
| E6最终集成 | 418 / 0 / 0 | [full.log](Evidence/E6/full.log) |
| 首轮专项调查 | 421 / 0 / 0 | [Investigation/full.log](Evidence/E6/Investigation/full.log) |
| 最后限定取证 / 最终完整回归 | **424 / 0 / 0** | [FinalTrace/full.log](Evidence/E6/FinalTrace/full.log) |

新增测试全部保留，共3文件、14个测试函数（包含参数化用例和8个稀疏配置遍历，不把函数数混同于展开用例数）：

- `DocumentSystemIntegrationTests.swift`：8函数，编辑—保存—重开、导入—来源保护—跨窗写入、关闭—退出交错、稀疏配置等。
- `SaveAsInvestigationTests.swift`：3函数，当前占用与原始来源分离、取消/失败保留登记、冒号名称与实际目标区分。
- `ExternalChangeEvidenceTests.swift`：3函数，内容/资源/mtime变化拒写、预约后变化拒写、无外部变化的固定连续保存。

最后424项日志来自**未改生产实现的主项目**，两个Qt探针实际启用；临时诊断副本的定向测试另外记录，未混作主项目完整测试或GUI。最终执行命令：

```sh
QETRC_QT_TYPE_CONFIG_PROBE=/private/tmp/qetrc-type-reference.DcqTTT/qetrc_type_config_probe \
QETRC_QT_CONFIG_PROBE=/private/tmp/qetrc-qt-reference.MeXSjZ/qetrc_config_probe \
swift test
```

两个探针分别核对TypeManager/稀疏样式与config/扩展时间语义；日志有实际探针输出和对应测试通过记录，无环境缺失跳过。不冒充S1实际Qt应用GUI往返。

最终原始日志SHA-256为 `007363598c1bd9b8bf31c3cac7b948007e8623c382ed8a76e9fafdce470426d4`；临时原始日志仍可核验。归档日志只机械去除行末空白，没有删警告、失败或测试结果。

归档前确认：

1. 所有既有Sources、Tests/夹具、Package和Packaging共75项仍匹配冻结清单。
2. 3个新增测试的哈希均与最后完整回归之前冻结的临时测试副本相同，修改时间早于最终日志；未发生影响结果的后续代码变化。
3. 本轮只改文档/证据配置，故引用有效424项结果，不无意义重复测试。
4. 归档时另冻结 [code-baseline.sha256](Evidence/E6/FinalArchive/code-baseline.sha256)，这是当前源码核查清单，**不是伪称历史日志原来就附带的清单**。

## 真实GUI与调查结论

完整步骤、预期/实际、测试文件、窗口ID、事件和截图见 [GUIRecord.md](Evidence/E6/GUIRecord.md)。本轮未重新操作GUI。

已实际验证的集成链包括：编辑/Undo/Redo后保存重开、两个脏窗口退出取消而不提前关闭、跨窗覆盖拒写后继续编辑、损失性导入安全另存及禁止回写原来源、同文件重复打开保留修改、保存后同窗替换、最小化退出取消及已有Sheet真实边界、OS文档冷启动不产生额外窗口。没有将未触发父窗事件的Sheet行为算作父窗关闭判断。

专项证据：

- [初始失败与缺陷记录](Evidence/E6/Defects.md)：保留首次FIFO测试失败和最初GUI疑点。
- [Investigation/Report.md](Evidence/E6/Investigation/Report.md)：面板返回URL、sourceURL、文件身份及同名窗口来源映射。脚本误存到新的冒号文件，不是已证实的同文件双登记。
- [FinalTrace/Report.md](Evidence/E6/FinalTrace/Report.md)：55条实际版本比较，安排的外部变化均正确拒写；无变化的固定矩阵未发现误拒写。真实外部C未被覆盖，本地编辑安全另存到D。
- 原始历史拒写缺少当时expected/actual，仍无法归因。没有伪造历史数据，没有关闭或放宽externalChange检查，没有强制覆盖。

E4已修复的Inspector失效索引和重复默认名绘图崩溃，在本轮所测链未重现；名称业务歧义和NSTableView警告不宣称已消除。

## 风险接受与后续边界

项目负责人本轮明确接受的6类边界及其他既有阶段限制，逐项列于 [RiskAcceptance.md](Evidence/E6/FinalArchive/RiskAcceptance.md)，包含证据和后续建议。

核心残余风险：历史externalChange未归因；资源/mtime变化可能造成保守拒写；跨进程TOCTOU及文件协调、云盘/网络盘未完全解决；NSTableView重入警告；有限系统/GUI覆盖。旧非事务操作、直接写入的撤销边界及自定义writer收据前重入也按原子阶段限定保留。不以风险接受替代技术修复。

## 审计与提交范围

- upstream **710/710**、E6既有保护 **75/75**、E5原保护 **69/69** 均一致，最新审计在 `Evidence/E6/FinalArchive/*audit.log`。
- 生产源码、既有测试、upstream及legacy-mac未改；legacy-mac原有未跟踪 `.DS_Store` 保持原状。
- 拟提交仅上述3个新增测试、本文、`Docs/Evidence/E6/` 的测试/调查/GUI证据和限定日志排除配置。
- 不包含.app、可执行探针/二进制、构建目录、缓存、真实用户文件或无关修改。Docs中的运行图均为明确生成的测试副本；原误存测试文件仅保存调查物证副本，没有纳入其他真实用户运行图。
- 文稿目录原误存文件本轮未打开写入、删除或移动；仅继续保留已归档调查记录。
- 首次失败、原始事件/trace、两轮取证、历史未签收版本和当时的证据清单均保留；历史“未提交/待接受”文字是当时状态，**以本报告最终限定通过结论为准**。
- 当前证据由 `Evidence/E6/evidence.sha256` 校验；`*-before.sha256` 用于历史快照，不当作当前文件清单。

**最终停止条件：完成独立本地归档提交后立即停止，不推送，不进入S1 Qt GUI往返、S3–S6或其他开发。**
