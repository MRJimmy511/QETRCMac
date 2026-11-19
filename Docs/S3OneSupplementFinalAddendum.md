# S3-1 补充验收最终记录：完整输入闭合

日期：2026-10-20（Asia/Shanghai）。**本轮授权的验收条件已补齐，具备最终签收条件，等待负责人确认。** 未发现需要修改生产实现的缺陷；没有启动 S3-2、提交或推送。

本文件是 `S3OneSupplementAcceptance.md` 的最终补充。该报告中的边界测试、修改范围、官方依据、负向预检、环境失败及脚本失败说明仍然有效；其中 `08-full-final` 的105项输入清单及“最终”标记由本文件的 `09-full-complete-inputs` 取代。两次原始结果均保留，不改写前次报告和证据。

## 完整输入补充及重新运行理由

08完成后只读审计发现：原有 `importsRealLegacySampleWhenAvailable` 测试在 `Tests/` 之外读取 `legacy-mac/sample.pyetgr`。此前105项清单覆盖全部Sources、Tests及Package，但没有列入这个既有外部样例。

正式入口现明确要求该样例存在，并加入同次运行的输入清单，避免既有测试在样例缺失时提前返回而掩盖未验证状态。只读取、计算样例哈希，没有改动legacy-mac或原有测试。此改动只涉及验收脚本；为使最终日志与完整输入严格对应，重新执行一次完整回归。并非重复修复或业务迁移。

样例SHA-256：`c11ecf2c110e5ca8d9207b47937504d69b6be97786b8547c300d5a30bc91ca33`。

## 最终实际结果

- 证据目录：`Docs/Evidence/S3OneSupplement/09-full-complete-inputs/`。
- 实际命令：`swift test`，由 `Tests/QtReference/accept_s3_one.py --mode full` 发起；完整环境和包装器目标见该目录 `command.txt`、`result.json` 及 `wrappers/`。
- 测试开始UTC：`2026-10-20T12:58:07.391465+00:00`；结束：`2026-10-20T12:58:24.041509+00:00`。北京时间20:58:07至20:58:24。
- 子进程退出码0，正式验收入口退出码0；框架摘要 **465项通过、0失败、0跳过**。原有448项+S3-1原9项+本轮8项，未删除、跳过或放宽原有测试。
- 源码/测试输入清单 **106/106**，包含只读legacy样例；验收前后清单逐字节一致，归档后再次校验仍匹配当前文件。
- 冻结官方提交仍为 `8c83b979046224fa6152b1c45b43c61c5fedaf16`；upstream **710/710**，S1最终保护输入 **94/94** 均在运行前后匹配。
- 本次运行记录的 **1386份既有Docs文件** 在执行过程中及归档复核时全部匹配；包含之前的S3报告、S1历史证据和本轮先前报告。新建本文件不改动它们。
- `Sources/` 与本轮最初快照完全一致；时刻类型和兼容解析器的生产实现均未修改。
- HEAD `ffcd778c3018982f89c89d23c55043e8a57e8ba8`；暂存区为空；原有七个tracked差异与最初快照一致。`git diff --check`退出0。legacy-mac仅保留原有`?? .DS_Store`。

五个真实探针均先校验SHA-256，再执行并记录输入/输出：

| 探针 | 成功执行次数 |
| --- | ---: |
| config | 7 |
| type config | 38 |
| compatibility semantics | 79 |
| endpoint | 21 |
| train time | 1（19组输入） |

总计146次进程执行，全部退出0。实际二进制路径及全部SHA-256在本次 `result.json` 中，身份与固定 `s3_one_probe_identities.json` 一致。`invocations/` 包含每次JSON记录和原始stdin/stdout/stderr；没有把“存在”或“设置环境变量”当作实际执行证据。

关键证据哈希：

| 文件（相对最终目录） | SHA-256 |
| --- | --- |
| `full.log` | `9cf04454c3c224d9d2f7eed28149889382cd08a8c5e75135f40d858e6a805433` |
| `result.json` | `30213520953b9900133232ca61074dec16d4b193c6a2c0c9b10cf49651b5d43e` |
| `source-test-inputs.sha256`及`source-test-inputs-after.sha256` | `8aea8a34968bfbf269475665e4d9d201a9c4d80971a1af90bdedad09f8c62f42` |

最终归档后审计见 `Docs/Evidence/S3OneSupplement/final-complete-inputs-audit.json`。早先 `index.sha256` 和 `final-audit.json` 对应08阶段原始快照，保留原样；最终证据索引为 `final-index.sha256`。

## Astra问题及签收建议

八类边界已由新增八项测试覆盖：非法/溢出周期、合法上界及HMS中间溢出、归一化加法溢出、负显式周期、周期P±1边界、周期内前向差成功/拒绝、内部Codable往返及非ASCII拒绝。首次真正执行时全部在现有生产实现上通过，没有人为制造失败或修改实现。

正式入口已经强制要求五个参考身份、零跳过和实际执行记录；日常可选机制保留。时间探针构建前固定校验S0清单身份和710项内容，并拒绝覆盖已有产物。未找回历史457项完整原始日志，因此使用本轮真实重跑的465项材料，而非补造历史证据。

当前无 S3-1 收尾阻塞项，建议负责人审查并决定最终签收。范围仍限基础值模型、窄ASCII适配及官方基础时间运算。既有时刻表仍为分钟/秒双字段，未知原文、交换格式异常政策、Unicode、编辑UI、绑定、算法和Renderer等未被本轮迁移或验收。本轮没有新增GUI操作，也不以探针通过替代未来GUI验收。合同D2–D4与S3-2必须另外审批。

本轮工作到此停止，等待负责人决定。
