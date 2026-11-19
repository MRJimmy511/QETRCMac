# 私有开发仓库

本仓库保存当前 macOS 应用源码、测试工具、使用说明和最终验收摘要。

- 官方参考版本：qETRC 1.9.10 / R81，`8c83b979046224fa6152b1c45b43c61c5fedaf16`。
- 目录整理后的回归：612 通过、0 失败、0 跳过；九个 Qt 探针成功执行 304 次。
- 构建入口：`Scripts/README.md`；源码目录：`Docs/Architecture/SourceLayout.md`。
- `UPLOAD-SHA256SUMS` 记录本次上传文件的 SHA-256。

真实时刻表、原始点单、Qt/legacy 参考树、过程审计、GUI 原始证据和构建产物留在本机。Qt 正式对照测试需另备冻结参考树与对应开发环境，配置见构建入口。
