# DSH Go for Android

[简体中文](#android-应用) · [English](#android-app)

## Android 应用

DSH Go 仅支持 Android。[lib/](lib/) 包含 Flutter 界面与 Riverpod 状态，[android/](android/) 是 Kotlin 原生宿主。本机引擎运行时无需 Root。开发入口见[架构地图](../docs/architecture.md)、[构建说明](../README.md#从源码构建)和[贡献指南](../CONTRIBUTING.md)。

- [Root Shell](../docs/guide/zh/04-phone-control.md#root-shell) 默认关闭，与 Android Shell 和工作区终端分别管理。设备需要已有 Root 权限，每条命令执行前都要在手机上单独确认。停止命令不能撤销已做的更改。

## Android app

DSH Go runs on Android only. [lib/](lib/) contains the Flutter UI and Riverpod state. [android/](android/) contains the Kotlin host. The local engine runs without root. See the [architecture map](../docs/architecture.md), [build instructions](../README.en.md#build-from-source) and [contribution guide](../CONTRIBUTING.en.md).

- [Root Shell](../docs/guide/en/04-phone-control.md#root-shell) is off by default and independent of Android Shell and the workspace terminal. It requires root access and a separate prompt on the phone for every command. Stopping a command cannot undo earlier changes.

## 常用检查 / Common checks

在仓库根目录运行以下命令。Run these commands from the repository root.

```sh
(cd app && flutter pub get && flutter analyze && flutter test)
python3 app/tool/l10n_merge.py --check
python3 app/tool/guide_sync.py --check
python3 app/tool/ui_skill_sync.py --check
```

手机操控、Root Shell、PRoot、直接启动和应用更新需在 Android 真机验证。诊断包发出前请人工检查。详见[安全报告说明](../SECURITY.md)。

Verify phone control, Root Shell, PRoot, direct startup and app updates on a physical Android device. Review diagnostic exports manually before sending them. See the [security policy](../SECURITY.en.md).
