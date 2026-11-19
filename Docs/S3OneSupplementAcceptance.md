# S3-1 补充验收：边界测试与强制参考执行

日期：2026-10-20，Asia/Shanghai。结论：**已补齐本次授权的验收条件，具备 S3-1 最终签收条件，等待负责人确认。** 没有发现需要修改生产实现的缺陷。本轮不代表 S3-2 获准启动。

原 `S3OneAcceptance.md`、合同、S1 签收材料及历史失败证据保持原样。原报告的 457 项是历史运行记录；本次新增测试后的最终数字为 **465 项通过、0 失败、0 跳过**，不得混用两个版本的数字。

## 1. 基准、现状与修改边界

- HEAD：`ffcd778c3018982f89c89d23c55043e8a57e8ba8`；暂存区为空；原有七个 tracked 差异完整保留，与本次初始工作区差异一致。无 commit、push、reset、clean。
- 官方 Qt：`8c83b979046224fa6152b1c45b43c61c5fedaf16`，1.9.10 / R81。实际读取 `/private/tmp/qetrc-s1gui01.ueDrSq/official` 的 HEAD，与该值相同。
- upstream 清单 SHA-256：`9bb7b513110984a31e3986afaf2620342857748f85748fcc9a02ae0a09303b6e`；710 项在验收前后均匹配。
- S1 最终源码/输入保护清单 94/94 在验收前后均匹配，清单身份仍为 `d9b257373a4187e94b96667a3226eec913076d2d8ec7812d6c21463ac44a10c8`。
- 本轮未修改任何 `Sources/` 文件。`TrainTime.swift` 与 `QETRCTimeCompatibility.swift` 保持独立审查时身份；时刻表、编解码、业务算法、Renderer、Session、Registry 和保存生命周期均未迁移。
- legacy-mac 仍仅报告其原有 `?? .DS_Store`，没有处理它。
- 实际运行环境：macOS 27.0.1 / 26A434，Apple Swift 6.4，arm64。

本轮文件：

| 文件 | 变化与用途 |
| --- | --- |
| `Tests/QETRCMacTests/TrainTimeValueTests.swift` | 保留原九项，新增八项边界测试；官方对照输入由14组扩为19组 |
| `Tests/QtReference/build_train_time.sh` | 构建前校验冻结清单；拒绝覆盖已有探针二进制 |
| `Tests/QtReference/verify_frozen_reference.py` | 固定 S0 清单自身 SHA-256、710项内容和对应官方基准标识 |
| `Tests/QtReference/s3_one_probe_identities.json` | 五个已验明的参考二进制路径及 SHA-256；可经环境变量改变路径，但必须保持已批准的二进制身份 |
| `Tests/QtReference/accept_s3_one.py` | 独立强制验收入口、真实探针执行记录、原始日志和输入清单 |
| `Docs/Evidence/S3OneSupplement/`、本文 | 新增快照、预期拒绝、环境失败、脚本失败及最终通过证据；全部使用新目录 |

本轮没有重新编译或覆盖任何历史 Qt 探针。构建脚本加固是源码修改与冻结校验实测；没有把它表述为本轮完成了新的 Qt 编译。

## 2. Astra 审查项的处理

### 原始457项证据

检索了工作区 `Docs`、已有 evidence 目录、`/private/tmp/qetrc-s3-1.wooUem`、时间探针目录，以及相关临时测试日志目录；没有找到与最终457项输入严格匹配的完整原始 stdout/stderr 和同次输入清单。没有仅凭报告断言文件不存在，也不宣称已经穷尽整块磁盘。

因此本轮补充测试后重新执行完整回归。最终采用新证据 `08-full-final/`，不追补或伪造历史457项日志。

### 探针可跳过或使用旧版本

日常 `swift test` 的可选机制未改。正式入口默认 `--mode full`，测试前要求五个指定参考程序全部存在、可执行且 SHA-256 与固定清单一致。缺少环境变量时使用清单内明确配置的路径，而不是让测试缺失参考后跳过。

每个探针经过只记录执行的包装器启动。包装器再次核验二进制身份，原样转发参数、stdin及程序输出，记录开始/结束、退出码、真实目标、二进制哈希、输入/输出文件与摘要。最终入口要求五类探针各至少一次成功执行、测试摘要成功、零跳过、零失败以及源文件清单前后一致；仅有路径存在不能满足条件。

入口的 `preflight` 状态是 `preflight_only`，`snapshot` 是 `snapshot_only`，均不代表测试通过。`targeted` 只验收选中的 S3 测试，记录四个未调用探针的计数为0；完整阶段必须五个都实际运行。

缺失路径及 `/usr/bin/true` 错误二进制的两次负向预检都以退出1拒绝，未启动 Swift 测试。保留 `03-reject-missing-probe/` 和 `04-reject-wrong-probe/` 的原始结果。

## 3. 八项补充边界测试

本轮先增加断言，再实际运行；生产实现未改，八项首次真正执行即通过。无法构造一个符合合同且在当前实现上失败的用例，所以没有人为破坏实现制造红灯。

| 测试函数（均以 `s3Boundary` 开头） | 期望及依据 |
| --- | --- |
| `RejectsNonpositiveAndOverflowingPeriods` | -1、0、Int.max周期被拒绝；非周期差/展开数学仍可使用。依据合同 checked policy，未运行Qt未定义取模/溢出 |
| `ClockUpperLimitAndHMSIntermediateOverflow` | Int32.max可构造、格式为596523:14:07；超上界及小时/分钟乘法、分量求和溢出均失败。合法上界另由真实Qt解析对照 |
| `NormalizedShiftChecksAdditionBeforeModulo` | 1+Int64.max拒绝；0+Int64.min是可表示值，归一化24小时余数为30592；负偏移不夹断。极值是Swift安全政策测试，不称Qt支持任意64位偏移 |
| `NegativeExplicitPeriodsRemainSigned` | d+nP；10→20，n=-2、H=36得到-259190，且同值n=-1得到-86400。依据官方utilfunc.cpp的secsToStrict，第一例有真实Qt对照 |
| `PeriodEdgesPreserveRecordedClocks` | 对24/36/48小时分别验证P-1、P、P+1：读取值不取模、周期有效性有边界、显式归一化分别正确 |
| `ForwardWithinPeriodSuccessAndRejection` | 有效首末值双向差86399与1、同值0；任一越界或未知均拒绝。依据一次补周期与合同业务前置条件 |
| `CodableRoundTripsUnknownMidnightAndLimit` | null、0、2147483647编码及解码往返保持值和未知/午夜区别；这只是内部类型编码，不是Qt JSON字段格式 |
| `NonASCIIIsExplicitlyUnsupported` | 全角/阿拉伯数字、带非ASCII字符输入返回.invalid，无可用时刻。依据已披露ASCII适配范围，不声称与Qt Unicode数字解析等价 |

原九项测试保留；官方探针增加负显式周期、Int32上界及24小时的P-1/P/P+1输入，共19组。Qt探针源码本轮未改，仍直接调用官方 `TrainTime` 与 `qeutil::secsToStrict`，不是Swift期望值生成器。

## 4. 实际执行结果与证据索引

证据根目录：`Docs/Evidence/S3OneSupplement/`。

| 目录 | 实际结果 |
| --- | --- |
| `01-before-tests` | 修改测试前的工作区、完整源码/输入和历史文档快照；不是测试结果 |
| `02-preflight` | 五个参考身份及710/94项保护校验通过；没有执行测试 |
| `03-reject-missing-probe` | 预期拒绝：探针不存在，退出1；没有执行测试 |
| `04-reject-wrong-probe` | 预期拒绝：可执行文件哈希不符，退出1；没有执行测试 |
| `05-targeted` | 环境失败：SwiftPM编译清单时无法写Clang缓存，退出1；没有进入测试，不能记为测试失败或通过 |
| `06-targeted-authorized` | Swift实际17项通过、时间探针实际执行；验收脚本未识别摘要中的“in 0 suites”，导致入口退出1。保留原始失败。随后仅修正脚本摘要正则 |
| `07-targeted-final` | 修正后的正式入口实际17项通过、0失败、0跳过；时间探针成功执行1次，其他四个为未执行 |
| `08-full-final` | 正式完整入口退出0；465项通过、0失败、0跳过；五个探针全部实际执行 |

首次写入在磁盘仅余约101MiB时被自动审批初始化拒绝，未执行任何补丁；只读确认没有部分写入。负责人回复继续后确认约16GiB可用，按正常工具及审批恢复。沙盒运行05遇到已有Clang缓存权限限制，06、07、08经正常授权执行，没有绕过审批。

正式完整运行开始：2026-10-20 20:53:12（Asia/Shanghai）；测试子进程开始UTC `2026-10-20T12:53:12.857521+00:00`、结束 `12:53:30.283342+00:00`。实际框架摘要：`Test run with 465 tests in 0 suites passed`，框架计时14.937秒；进程与审计墙钟包含编译和文件检查。

框架按测试声明计数；参数化测试内部用例数不额外凑数。448项原有测试+S3-1原9项+本轮8项=465。

| 参考程序 | 完整回归中成功执行次数 |
| --- | ---: |
| config | 7 |
| type config | 38 |
| compatibility semantics | 79 |
| endpoint | 21 |
| train time | 1（一次输入19组） |

共146份实际执行记录，全部退出0。`invocations/*.json`及对应`.stdin/.stdout/.stderr`可逐个复核；不能把19组时间输入算为19次进程执行。

## 5. 可复核身份与使用方式

`08-full-final/`包含：

- `command.txt`：真实swift命令与显式设置的环境变量；包装器文件保留真实程序调用参数。
- `stdout.log`、`stderr.log`、`full.log`：完整原始输出及合并日志，含逐项Swift Testing结果。
- `result.json`：HEAD、开始/结束、退出码、计数、五个目标路径/哈希及实际调用数。
- `source-test-inputs.sha256`及`source-test-inputs-after.sha256`：105项，覆盖全部Sources、Tests和Package输入，前后一致；官方710项另由固定S0清单校验。
- `historical-documents.sha256`：1385个既有Docs文件，执行过程中全部保持一致。
- `git-status-before/after.txt`、`staged-before.diff`、`working-before.diff`、`diff-check.txt`：原有未提交成果和暂存区身份。
- `endpoints/`、`closure/`：本次运行重新生成的端点与配置输入输出；使用新路径，没有覆盖历史证据。

关键归档哈希：

| 文件 | SHA-256 |
| --- | --- |
| `08-full-final/full.log` | `12711eb1dbd956408c966e16ded7bf59578c86388565a6b28be4f7bd998e7f80` |
| `08-full-final/result.json` | `7f6bd1bd4cef4667f0f06a099378853f55367966c0c15c0b7464ab42162b78f6` |
| `08-full-final/source-test-inputs.sha256` | `3ac58b50fa766ab1fe6bc797d5376131fe9ffd598ada1b680c18cab1de5651d1` |

正式复跑示例（必须使用一个尚不存在的新目录）：

```sh
env QT_PLUGIN_PATH=/private/tmp/qetrc-s1gui01.ueDrSq/plugins \
    QT_QPA_PLATFORM_PLUGIN_PATH=/private/tmp/qetrc-s1gui01.ueDrSq/plugins/platforms \
    python3 -B Tests/QtReference/accept_s3_one.py \
    --mode full --evidence-dir Docs/Evidence/S3OneSupplement/NEW-RUN
```

参考清单内的路径是本机现存产物。临时环境将来丢失时必须恢复可追溯参考，身份不符会拒绝；不能随意把新编译出的未知二进制填为正式参考。新构建产物需要另行验证和记录身份来源。

## 6. 结论和剩余边界

Astra指出的边界覆盖、原始日志不足及探针可跳过/旧产物风险，已经在本轮授权范围内补齐。生产源码未变，没有新增数据正确性阻塞，建议负责人进行 S3-1 最终签收审查。

本轮仅有自动化和实际Qt核心探针对照，没有新增真实GUI验收；基础类型尚未接入既有时刻表。分钟/秒双字段仍存在，未知原文保留、异常交换格式政策、Unicode解析、UI草稿和消费者迁移仍属于合同D2–D4及后续独立授权。checked算术的安全结果不等于复刻C++未定义行为。内部Codable的数值/null表示不能直接替换Qt文件中的时刻字符串。

没有提交或推送，没有关闭S3-1，没有启动S3-2。等待负责人审查决定。
