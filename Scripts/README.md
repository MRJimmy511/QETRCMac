# 常用入口

从项目根目录运行：

```sh
swift run QETRCMac
swift test
Scripts/package-app.sh
```

需要冻结 Qt 对照时，指定已安装 Qt 的前缀，建立新的参考环境：

```sh
QETRC_QT_PREFIX=/path/to/qt Scripts/build-qt-reference.sh
```

脚本先验证官方 710 项源码清单，再构建九个对照探针；输出打印新的身份清单路径。随后运行正式完整回归：

```sh
python3 -B Tests/QtReference/accept_s6_integration.py \
  --evidence-dir Local/Verification/my-regression \
  --probe-identities /path/to/new/probe-identities.json
```

参考构建和验收目录必须使用新名称，保留每次原始结果。普通 `swift test` 不强制要求本机已安装 Qt；正式入口要求九个探针身份通过校验并实际执行。
