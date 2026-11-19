# S1-GUI-01 官方 Qt 参考环境可用性验证

日期：2026-10-19（Asia/Shanghai）。主项目 HEAD：ffcd778c3018982f89c89d23c55043e8a57e8ba8。

## 限定结论

**GitHub 官方冻结版本 qETRC 1.9.10 / R81 的 Qt GUI 参考环境已具备实际打开、编辑、保存、关闭及重开能力。**

本结论仅适用于本文记录的独立临时构建环境及样例流程，不代表完整软件无缺陷、可发布或可移植部署。**Qt→Mac→Qt 与 Mac→Qt→Mac 双向兼容验收仍未完成。** 本轮未运行 SwiftUI GUI、未修改 Swift 生产代码、未提交或推送，完成后停止。

## 正式基准与来源确认

macOS 重构的功能、业务算法、文件格式以及后续 S3–S6 对齐，以明确冻结的 GitHub 官方 [CDK6182CHR/qETRC](https://github.com/CDK6182CHR/qETRC) 源码为主要基准。本机 1.7.11 只作历史兼容参考，不得替代该基准。

- 官方默认分支：master；本轮网络查询 HEAD 为 **8c83b979046224fa6152b1c45b43c61c5fedaf16**，提交主题 `Release v1.9.10 R81`，日期 2026-09-05。
- S0 原件无 .git，过去无法证明来源；本轮在独立目录克隆官方历史后，完成全部文件的内容和清单核对。
- S0 的 **710 个文件与上述官方提交的全部 710 个普通文件逐一 SHA-256 一致**，路径清单没有增删差异。官方另有一个 gitlink：external/SARibbon，不是 S0 的普通文件。
- 因此现已建立 S0 内容与该官方提交之间的可核验证据；不是仅凭版本字符串推定来源。原 S0 清单未更改，未替换 upstream，未向原目录添加 Git 元数据。
- 当前官方 HEAD 与该内容匹配提交一致，本轮没有新版同步或基线升级。
- 版本声明：1.9.10、RELEASE_CODE 81、DATE 20260905；真实 About 截图也显示这组值。

证据：official-remote.log、official-commit.log、official-tree.log、s0-versus-official.log（710 项）、s0-inventory-diff.log（空差异）及 gui-version.png，均位于 [S1GUI01 证据目录](Evidence/S1GUI01/)。

## 依赖定位与上轮阻塞原因

优先级应为精确 gitlink 和实际 API，而不是过时文档或猜测版本。

| 依赖 | 精确身份及结果 |
| --- | --- |
| SARibbon v2.0.3（前轮已尝试） | 577bb64d367392eb0b5f8daa6a99ae99e36aab58；主题枚举是 SARibbonMainWindow::RibbonTheme，缺少当前源码使用的全局 SARibbonTheme；旧 target 导出还需要 alias，不能作为本轮正确依赖 |
| SARibbon v2.1.0（只检查 API，未构建尝试） | annotated tag 6870774bdf10519771d1a9293df6898028b59554，实际 commit d14e766b58465a59ea12387ab39aff5a656671b2；SARibbonGlobal.h 已声明 enum class SARibbonTheme（含六个主题），但仍有 SARibbonPannel 旧接口拼写；不能仅凭主题枚举存在就推断全项目兼容 |
| **SARibbon v2.5.7（本轮使用）** | **23695715cc5db7310fffb2902ac896d87c8ba5fe**，正是官方 qETRC 提交的 submodule 锁定值；提供 SARibbonTheme、当前 SARibbonPanel 等 API，导出 SARibbonBar::SARibbonBar；完整编译成功 |
| ADS v5.1.1 | **023ce95934fecfd4cf5c672c9c404fabe0f54923**，与官方 CMake 的 GIT_TAG 一致；复用前轮已有临时 checkout，没有重新下载或修改源码 |
| Qt | **6.7.3**，现有 Anaconda osx-arm64 qtbase build **hb2d0045_0**；不是旧 1.7.11 应用携带的 Qt 6.5.3。包来源、包 SHA 和动态库摘要分别见 qt-package.json / dependency-binaries.sha256 |

upstream/doc/build.md 的 v2.0.3 文字落后于当前 gitlink。无需无限试版本，本轮只构建官方锁定 v2.5.7 组合；无需上轮 CMake target alias，也无需补丁修改 qETRC 业务代码。

## 构建与临时适配

构建目录：`/private/tmp/qetrc-s1gui01.ueDrSq`。source 为 S0 原样副本；official 为独立官方 Git checkout。所有依赖、输出与测试文件均在临时目录。没有安装到系统或改动现有 Qt 环境。

工具链和宿主：macOS 27.0.1 (26A434)、Apple clang 21 / Xcode-beta、CMake 3.31.6；实际选择已有 MacOSX14.0.sdk（前轮默认 SDK 缺 AGL 链接 stub）。详细环境见 environment.log。

实际配置与构建命令（路径完整保留以便重现；并非可移植安装脚本）：

```sh
cmake -S /private/tmp/qetrc-s1gui01.ueDrSq/SARibbon257 \
  -B /private/tmp/qetrc-s1gui01.ueDrSq/saribbon-build \
  -DCMAKE_PREFIX_PATH=/Users/jim/miniconda3 \
  -DCMAKE_INSTALL_PREFIX=/private/tmp/qetrc-s1gui01.ueDrSq/deps \
  -DSARIBBON_BUILD_EXAMPLES=OFF -DSARIBBON_USE_FRAMELESS_LIB=OFF \
  -DSARIBBON_INSTALL_IN_CURRENT_DIR=OFF -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_SYSROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX14.0.sdk \
  '-DCMAKE_CXX_FLAGS=-include arm_acle.h'
cmake --build /private/tmp/qetrc-s1gui01.ueDrSq/saribbon-build -j6
cmake --install /private/tmp/qetrc-s1gui01.ueDrSq/saribbon-build

cmake -S /private/tmp/qetrc-s1gui01.ueDrSq/source \
  -B /private/tmp/qetrc-s1gui01.ueDrSq/build \
  '-DCMAKE_PREFIX_PATH=/private/tmp/qetrc-s1gui01.ueDrSq/deps;/Users/jim/miniconda3' \
  -DFETCHCONTENT_SOURCE_DIR_ADS=/private/tmp/qetrc-s1gui.CRNlYw/ADS \
  -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
  -DAUTO_INSTALL_SARibbon=OFF -DAUTO_INSTALL_QWK=OFF \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_SYSROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX14.0.sdk \
  '-DCMAKE_CXX_FLAGS=-include arm_acle.h'
cmake --build /private/tmp/qetrc-s1gui01.ueDrSq/build --target qETRC -j6
```

saribbon-configure/build/install.log、qetrc-configure/build.log 为原始日志。qETRC 构建退出 0，含 `[100%] Built target qETRC`；build-source-audit.log 确认副本全部 710 个原文件仍一致。

适配边界：

1. SDK 路径、arm_acle.h 编译参数、依赖搜索路径不改业务语义。
2. SARIBBON_USE_FRAMELESS_LIB=OFF 是库提供的配置，影响窗口框架外观，没有删除 qETRC 业务功能。
3. SARibbon CMake 自动生成的版本头只有 CRLF→LF 差异，忽略行尾空白后的 Git diff 为空，记录为构建生成变化，不伪称依赖 checkout 每个字节都未变化。
4. 为准确隔离测试进程，将构建结果复制到 `QETRCOfficialS1.app/Contents/MacOS/QETRCOfficialS1`，增加独立 bundle 元数据并作本地 ad-hoc 签名。没有运行旧版客户端，没有替换业务代码，也没有移除隔离属性。Packaging/Info.plist 归档了包元数据。

### Cocoa 插件的真实处理

首启失败：找不到 Cocoa；显式指向原安装目录仍失败，失败日志没有删除。

只读诊断证明：原插件文件存在、可读、元数据正确、QPluginLoader 显式 load 成功，但 `QDir::Files` 不列出它，加入 Hidden/System 后能列出；`ls -lO@` 确认该安装的插件带 **hidden 文件显示标志**。这不是缺失 dylib，也不是已证实的 qETRC 数据算法缺陷。

只将 `libqcocoa.dylib` 复制到临时 plugins/platforms，对**临时副本**执行 `chflags nohidden`；没有改原 Qt 安装、访问权限或安全策略，没有删除 quarantine/provenance。plugin-hashes.log 证实原件与副本内容 SHA-256 一致；plugin-flags-before/after.log、plugin-final-flags.log 保留文件标志与 provenance 记录。原安装仍保持 hidden。

本环境因而是**有明确运行适配的临时参考环境**，不是声称“未改动的系统 Qt 环境”。PluginDiagnostic/ 仅是只读 CLI 取证工具，绝不是参考 GUI 或 GUI 验收替代品。

启动需要现有 Qt 动态库和临时依赖仍在原路径：

```sh
QT_QPA_PLATFORM_PLUGIN_PATH=/private/tmp/qetrc-s1gui01.ueDrSq/plugins/platforms \
QT_PLUGIN_PATH=/private/tmp/qetrc-s1gui01.ueDrSq/plugins \
 /private/tmp/qetrc-s1gui01.ueDrSq/QETRCOfficialS1.app/Contents/MacOS/QETRCOfficialS1 \
 /private/tmp/qetrc-s1gui01.ueDrSq/files/gui-working.pyetgr
```

启动工作目录为临时 run/。这不是自包含发布包；临时目录被系统清除后需按记录恢复，不保证任意机器直接运行。

## 真实 GUI 操作闭环

仅操作独立测试进程 QETRCOfficialS1；使用经批准的原生菜单、快捷键、辅助功能和专属窗口截图，没有强制结束、修改用户文件或模拟状态机回调。

| 操作 | 真实结果与证据 |
| --- | --- |
| 打开原始样例副本 | 官方 sample.pyetgr 复制为 input-original / gui-working；真实窗口显示路径，About 显示 1.9.10、R81 20260905；gui-open.png、gui-version.png |
| 一次业务编辑（前轮已完成，本轮未重做） | Qt 原生 Cmd-Shift-C 执行“新建车次”，出现“列车编辑 - 新车次”且文档标题出现 *；gui-add-train.log、gui-edited.png |
| GUI 保存（前轮已完成，本轮未重做） | 将焦点明确置于主窗口后 Cmd-S；* 消失。磁盘版本 1.9.10/R81、列车 14→15，包含新车次；gui-save.log、gui-saved-fields.json、gui-saved.png |
| 正常关闭 | 前轮第一次 Quit 只关闭浮动编辑窗口，第二次才退出；保留两次记录，不把第一次当作成功退出。本轮 final-normal-quit 及最后 cleanup 均从应用自己的 Quit 菜单发起，对应运行会话实际返回 exit 0 |
| 正常重启并从磁盘打开 | 本轮恢复时原测试进程已不在运行，没有推断其消失原因；随后以相同可执行文件、相同文件 URL 启动并验证。另完成一轮明确的正常 Quit(exit 0)→重启，不依赖中断期间的未知状态 |
| GUI 读回新增记录 | Cmd-F → 精确输入“新车次”→Tab；真实组合框标题 `新车次 (->)`，确认后速览显示该车次。最终新进程 PID 50026，主窗口 13628、搜索窗口 13634；gui-confirmed-reopen-result.log 与两张 gui-confirmed-*.png |
| 数量与未变内容 | 磁盘为 **15 趟列车、20 个车站**，站点数组成员与原样例完全一致，见 gui-final-disk-verification.json。本轮 GUI 明确核实新增记录；数量依据保存文件逐项解析核对，没有伪称从不可读导航控件得到 GUI 总数 |
| 结束测试 | 最后从测试应用自己的 Quit 菜单正常退出，运行会话 exit 0；未留下继续执行的 GUI 测试任务 |

本轮曾只读尝试显示导航，辅助功能没有提供可信的总数证据；相关日志保留，不将其计为 GUI 数量验收。新增列车是 Qt 正式命令产生的合法空时刻表列车，验证的是真实业务数据新增与持久化，不声称已经测试时刻编辑或完整字段兼容。

日志中仍有字体“黑体”不可用、翻译缺失、默认 config 回退、SVG 标题栏图标和输入法警告。Cocoa 只作最小路径配置，其余安装插件未作完整部署；这些限制保留，不宣称 UI 外观、所有编辑功能、打印或插件全部验证通过。

## 精确产物和输入输出身份

源码：8c83b979046224fa6152b1c45b43c61c5fedaf16；SARibbon：23695715cc5db7310fffb2902ac896d87c8ba5fe；ADS：023ce95934fecfd4cf5c672c9c404fabe0f54923。

- 原构建可执行文件 SHA-256：`4a48d4eb5dd2934e6fbfa344d82deea187b683bb980d519d985106a071b00614`。
- 临时 app 内实际运行文件（签名后）SHA-256：`a9a086b331f58a88e9da8b112075cc0de88a2a8ef1702cdce374996434b0a4ea`。
- 原样例 SHA-256：`c11ecf2c110e5ca8d9207b47937504d69b6be97786b8547c300d5a30bc91ca33`。
- Qt GUI 实际保存输出 SHA-256：`7f150b9594501f06d741702b6a26e99ab7c7a5e08ff7ddbcfbb7519879d91067`。
- 实际文件 URL：`file:///private/tmp/qetrc-s1gui01.ueDrSq/files/gui-working.pyetgr`。

Files/ 保留原始输入及实际 Qt 保存输出；没有用自行编码结果冒充 GUI 保存。签名前后文件哈希不同来自本地签名，明确区分，不拿未签名文件冒充实际运行文件。

## 回归保留与审计

- upstream：710/710 SHA-256 一致；原 S0 哈希清单未改。
- 既有保护文件：78/78 一致。
- 前轮 S1-GUI 证据清单：72/72 一致；测试与夹具清单：10/10 一致。既有未提交成果完整保留。
- 本轮不改 Swift 生产/测试源码，无需重新构建或重复完整 Swift 测试；保留最近有效结果 **426 通过、0 失败、0 跳过，两个 Qt 探针启用**，没有将它计为本轮重新执行。
- git diff --check 通过；原始日志按原样保存（可能含原工具输出的行尾空白），不清洗或重写失败证据。
- legacy-mac 原有未跟踪 .DS_Store 保持原状。没有清理、重置、推送、覆盖用户运行图或把 app/依赖源码/构建缓存纳入仓库。

本轮新增仅本文与 Evidence/S1GUI01/；前轮 S1GUIAcceptance.md 保留其历史“受阻”记录，本报告补充的是新近建立的**参考环境**，不将其改写为 S1-GUI 整阶段通过。

## 停止边界

本专项已完成限定可用性验证，未创建提交。下一步实际 Qt→Mac→Qt、Mac→Qt→Mac，以及字段差分与业务语义验收均等待用户新授权。不得自动进入这些操作或 S3–S6。
