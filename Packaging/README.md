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

输出使用独立目录；已存在的应用不会被覆盖。该入口生成当前机器架构的 `.app`，不执行公证或创建 DMG。已有 DMG 保留在 `dist/`。

图标设计过程和旧资源在本机 `Local/Archives/Branding/`。`ReleaseAssets` 链接仅用于兼容历史记录。
