# QETRCMac — 私有开发快照

macOS 原生 SwiftUI 运行图项目，最低声明 macOS 14，使用 Swift 6。本仓库按负责人要求保持 Private，暂不公开；未创建公开Pages、公开Release或更改其他仓库可见性。

## 当前实现

包含当前工作区全部Swift生产源码、测试和夹具，覆盖文件兼容、秒级时间、文档事务/保存与多窗口安全、统一绑定、算法、Renderer、交互及输出等限定实现。

历史正式S6回归为612通过、0失败、0跳过；不是本次上传重新执行的结果，不代表全部Windows功能等价或发布级无缺陷。

## 构建

```sh
swift build -c release
swift run QETRCMac
swift test
```

普通测试与正式Qt对照验收不同。Qt参考探针需要冻结官方源码、依赖和已校验探针环境；缺失探针时的可选测试不能冒充完整零跳过验收。原始探针脚本保留了一些本机路径，其他机器需按环境适配，不能仅复制旧/tmp二进制。

## 官方基准

CDK6182CHR/qETRC，1.9.10 / R81，commit `8c83b979046224fa6152b1c45b43c61c5fedaf16`。官方普通文件的710项校验清单位于`Docs/Baselines/upstream-s0.sha256`。外部upstream树没有提交，可从固定提交取得源码并按清单核验；不能以本地父仓库的git rev-parse结果冒充upstream身份。

```sh
git clone https://github.com/CDK6182CHR/qETRC.git upstream
git -C upstream checkout --detach 8c83b979046224fa6152b1c45b43c61c5fedaf16
python3 Tests/QtReference/verify_frozen_reference.py
```

参考环境并非只靠一次普通swift test就可重建，相关CMake/对照脚本和历史限制保留于Tests/QtReference及Docs。

## 文档

- 使用说明书：`Docs/UserGuide/20261118/`，含PDF、HTML、Word、Markdown和虚构教学CSV。
- 各阶段最终验收/Astra审查/已知问题：`Docs/`。
- 最后完整回归摘要与输入清单：`Docs/Evidence/S6Integration/60-full-composite-viewport-20261118/`。
- 过程证据仅保留必要参考源代码与精选记录；完整原始证据仍在本地，不声称本仓库含完整历史证据链。

## 已披露限制

修饰键＋滚轮分别缩放两轴尚未实现；约200条以上运行线卡顿待性能专项；部分原生另存面板焦点流程待验。Intel实体机、所有macOS版本、云盘/网络盘、全部字体/打印硬件未全面验证。测试分发应用无Developer ID和公证，不等同于正式发布。

## 快照与历史

这是包含大量已验收未提交成果的独立上传快照，不从旧HEAD重建。原始本地仓库、历史Git/Codex引用及原始资料全部保留。未上传map中的私人原件、构建缓存、DMG、巨大恢复归档或凭据。详见`PRIVATE_UPLOAD.md`。

## 许可与来源

保留上游GPLv3许可证及已有第三方声明，见LICENSE。仓库当前私有，不代表移除既有第三方许可。
