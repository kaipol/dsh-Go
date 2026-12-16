# 参与贡献

[English](CONTRIBUTING.en.md) · [项目首页](README.md)

## 暂不接受外部 Pull Request

本仓库目前**不接受任何外部 Pull Request**（代码、文档、配置、模板都不接收）。

- 外部 PR 会被入口检查自动关闭，见 `.github/workflows/pr-gate.yml`。
- 请通过 [Issue](https://github.com/ccch1mneyyy/dsh-Go/issues/new/choose) 提出建议或反馈问题，写清使用场景和期望行为。
- 维护者自己（及其代理）的内部 PR 不受影响。

恢复接收外部 PR 时会更新本页。

## 欢迎参与

欢迎通过 Issue 反馈问题、改善文档和翻译、补充测试，或开发插件。影响协议、数据格式或权限行为的较大改动，先说明问题和方案，便于协调。

## 提交问题

使用仓库的 Bug 或功能建议模板。说明 App 版本、Android 版本、设备 ABI、主机连接方式和最小复现步骤。界面问题请附截图或短视频，提交前检查并遮盖隐私信息。

涉及凭据泄漏、越权访问、未授权操作或其他安全问题，请按 [SECURITY.md](SECURITY.md) 私密报告。

## 准备开发环境

本项目仅支持 Android。按[构建说明](README.md#从源码构建)准备工具链与运行时。普通 App 开发不需要维护者的签名密钥、内测通道令牌或生产部署凭据。

- 使用仓库指定的 Flutter 版本，并遵守 App 的 Dart SDK 版本要求。
- 使用 JDK 17，运行时 ABI 应与 APK flavor 匹配。
- 插件 SDK 需要 Node.js 22.19 或更新版本。请直接使用 `sdk/plugin-kit/`，该 SDK 尚未发布到 npm。

内置运行时使用 DSH `0.3.0-rc.1` 和 Node.js `24.22.3`。运行时构建与 CI 根据 `runtime/build-runtime.sh` 的 `DSH_VERSION` 选择锁文件。`runtime/locks/dsh-0.2.1-rc.4/` 和 `runtime/locks/dsh-0.2.2-rc.1/` 保留作旧主机兼容测试基线。

## Android 功能验证

- [Root Shell](docs/guide/zh/04-phone-control.md#root-shell) 默认关闭。验证时应确认每条命令执行前都要在手机上单独批准，即使在 FULL 模式下也一样。测试取消操作时，确认命令没有执行。停止命令不能撤销已经产生的更改。
- [ZCode 远程](docs/guide/zh/14-all-features.md#zcode-远程)由用户手动双向传递文字。使用虚构内容，分别验证将最近一轮 DSH 文字填入已聚焦的 ZCode 编辑器、将网页选区带回 DSH 草稿。两端都要手动发送，不自动同步对话，也不共用会话 ID。测试材料中不要放入真实链接或二维码。

## 修改范围

每个内部 PR 只处理一个可以独立审阅的问题。修复时说明原来的行为、触发条件和改后的行为，避免夹带无关重命名、格式化和目录调整。

- UI 文案按现有中英文结构维护，优先使用项目已有组件和图标。
- 对行为改动补充能覆盖问题的测试。仅改文字或布局时，给出相应检查或截图即可。
- 修改客户端、桥接或插件协议时，同时检查兼容性和另一端的调用方。
- 不手工编辑生成文件。修改其源文件，并运行对应生成器。
- 文档与注释保持精简。不提交一次性过程报告、进度日记或单补丁合同文档。行为不变量写入回归测试与 PR 说明。代码注释交代原因、边界和易错点，避免复述代码、施工波次号或过期链接。
- 新增或移植第三方内容时，说明项目、版本或提交、源文件和许可证，并保留必要的署名、许可及修改说明。确认来源条款与目标目录许可兼容。移动文件不会自动改变许可。

## 常用检查

以下命令从仓库根目录运行。按改动范围选择，在 PR 中写明实际执行的命令和结果。缺少设备、资源或依赖时，明确写明“未运行”和原因。

[CI](.github/workflows/ci.yml) 在 PR 上运行通用检查及本次改动涉及的检查，合入 `main` 后运行全量检查。结果看 `CI OK`。CI 不使用真机和真实账号，这部分仍要单独验证。

PR 上的 Flutter 测试按目录打包运行（`app/tool/bundle_tests.py`）。同一目录编译一次、共用一个进程，每个文件开始前复位共用状态。包内失败的文件由 CI 单独重跑，以单独运行结果为准。仅在包内失败的文件会出现在 CI 警告里，请将它加入 `app/test/bundle_solo.txt`。`main` 仍逐文件运行。

**Flutter 应用**

```bash
(cd app && flutter pub get && flutter analyze && flutter test)
```

**真机热重载**

`tooling/dev-run.sh` 使用 `adb install -r` 将 debug 包覆盖安装到已有的 release 版，再运行 `flutter attach`，按 `r` 即可热重载。请确认 `app/android/key.properties` 使用与设备上已安装版本相同的签名密钥。直接使用 `flutter run` 时，安装失败可能触发卸载并清空应用数据。请用 debug 包检查布局、尺寸与颜色，用 release 包评估流畅度。

**Android 定向检查**

```bash
(cd app && flutter test test/phone/root_shell_channel_test.dart test/phone/root_shell_page_test.dart test/zcode/)
(cd app/android && gradle :app:testArm64DebugUnitTest --tests '*RootShell*' --tests '*ZCode*')
```

**Dart 包**

```bash
(cd packages/dsh_client && dart pub get && dart analyze && dart test)
(cd packages/dsh_remote && dart pub get && dart analyze && dart test)
```

**引擎桥接与补丁**

```bash
node --test runtime/tests/*.test.mjs
python3 -I runtime/tests/test_patch_dsh.py
```

**插件 SDK**

```bash
(cd sdk/plugin-kit && npm install && npm test)
```

SDK 类型检查依赖 TypeScript。未安装时会跳过相关测试。请核对输出，不要将跳过写成通过。生成与同步顺序见 [SDK 维护说明](sdk/plugin-kit/README.md)。

**界面文案**

修改 `app/lib/l10n/parts/` 的中英文 ARB 后，生成并检查文案。

```bash
python3 app/tool/l10n_merge.py
python3 app/tool/l10n_merge.py --check
```

**用户指南**

修改 `docs/guide/` 后，同步 App 内置的教学技能。

```bash
python3 app/tool/guide_sync.py
python3 app/tool/guide_sync.py --check
```

**界面配置技能**

修改 `app/tool/ui_skill/` 下的说明、校验器、示例或 schema 后，重新生成并检查内置技能。

```bash
python3 app/tool/ui_skill_sync.py
python3 app/tool/ui_skill_sync.py --check
```

**插件教学技能**

修改 `sdk/plugin-kit/skill/` 或 SDK 对应输入后运行同步命令。

```bash
node sdk/plugin-kit/scripts/sync-skill.mjs
node sdk/plugin-kit/scripts/sync-skill.mjs --check
```

**文档卫生检查**

改动文档、架构地图或源码中的文档链接后运行以下检查。

```bash
python3 tooling/check_docs_hygiene.py
```

需要 APK 验证时，使用 README 中的构建入口。涉及 Android 进程、PRoot、直接启动、手机操控（含 Root Shell）或更新安装的改动，应说明测试的 ABI、Android 版本、启动方式和设备。桌面测试结果不能替代真机结果。

线上检查、部署和发布脚本不属于常规贡献检查。修改配套服务时，先确认测试目标是自己的本地环境。不要用生产凭据运行示例。

## 提交内部 PR

用中文或英文填写默认 PR 模板，涵盖以下内容。

1. 问题是什么，为什么需要改，以及改后的行为。
2. 关联 Issue、主要受影响模块与兼容性影响。
3. 实际运行的检查、结果和未验证范围。
4. UI 改动的前后截图或录屏，使用测试数据并遮盖个人内容。
5. 新引入内容的来源、许可证和必须同步的声明。

提交前检查差异，排除密钥、个人配置、真实对话、设备序列号、构建缓存与私有运维资料。请人工检查诊断包和日志，不要把自动打码当成保证。

评论请围绕问题、证据和实现，尊重不同使用环境。使用 AI 辅助的改动也需要由提交者读懂、验证并承担维护责任。
