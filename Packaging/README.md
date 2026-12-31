# 应用打包

- `Info.plist`：应用基础信息。
- `Assets/qETRC.icns`：当前应用图标。
- `Assets/Logo.png`：README 使用的图标。
- `build_app.py`：构建 Release 应用、复制资源并执行本机 ad-hoc 签名。

在项目根目录运行：

```sh
Scripts/package-app.sh
# 或指定一个尚不存在的输出路径
Scripts/package-app.sh --output dist/my-build/qETRC.app
```

输出使用独立目录；已存在的应用不会被覆盖。该入口默认生成当前机器架构的 `.app`，可用 `--arch arm64` 或 `--arch x86_64` 指定对应架构，不执行公证或创建 DMG。已有 DMG 保留在 `dist/`。

图标设计过程和旧资源在本机 `Local/Archives/Branding/`。`ReleaseAssets` 链接仅用于兼容历史记录。

## 原生 CP-SAT 求解器

打包自动校验并下载官方固定版本 OR-Tools v9.15 C++ SDK（Apple Silicon / Intel 两套独立构建），构建匹配架构的 `Contents/Helpers/qetrc-cpsat-helper` 和实际动态库闭包 `Contents/Frameworks/CP-SAT/`，并完成嵌套代码签名和相对运行路径处理。终端用户不必安装 Python、OR-Tools 或 SDK。需要开发机已有 CMake、Python3 和 Xcode 工具；SDK缓存默认 `.build/cpsat-sdk`，可由 `--cpsat-cache` 指定已有缓存。缺少求解器时不能生成声称具备自动排图的完整应用。SDK、编译产物不提交 Git。第三方许可证、通知和来源清单置于 `Contents/Resources/CP-SAT-Licenses/`，正式外部分发前按 `Packaging/CPSAT/THIRD-PARTY.md` 完成许可审查、双架构兼容及签名公证。

```sh
Scripts/package-app.sh --arch arm64 --output dist/arm64/qETRC.app
Scripts/package-app.sh --arch x86_64 --output dist/x86_64/qETRC.app
```
