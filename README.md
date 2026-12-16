# DSH Go

**简体中文** · [English](README.en.md) · [使用指南](docs/guide/README.md) · [架构](docs/architecture.md)

DSH Go 是 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) 的非官方开源客户端，仅支持 Android。你可以在手机上运行内置的 DSH `0.3.0-rc.1` 引擎，也可以连接电脑或服务器上的 DSH。本机引擎无需 Root 或 Termux。

<a id="download"></a>

## 安装

从 [GitHub Releases](https://github.com/ccch1mneyyy/dsh-go/releases/latest) 或[下载页](https://go.chimneys.ai/download)获取 `arm64` APK。支持 Android 8.0（API 26）及以上的 64 位 ARM 设备，提供应用内更新，不通过 Google Play 分发。

首次打开时，选择**本机**或**远程主机**，然后配置模型。安装本机运行环境建议预留约 1 GB 空间。只连接远程主机时无需安装本机环境。DSH Go 本身免费，模型请求需要联网，费用由你配置的服务商按账号计收。

## 可以做什么

- **对话与文件**。切换模型和渠道，添加图片或文件，朗读回复，查看图表和交互卡片。回复过程中可插话、排队、打断，或从时间线调整任务。支持横屏、平板、外接键盘和中英双语。
- **工作区与自动化**。浏览文件，使用终端、子代理、智能体团队、DS Bot 和定时任务。对话和工作区归各自主机管理。
- **插件、连接器与 MCP**。从插件市场安装插件，管理飞书、企业微信、钉钉、Notion 等连接器和自定义 MCP 服务器。仓库提供[插件教程](docs/plugins/README.md)和 [SDK](sdk/plugin-kit/README.md)。
- **界面与外观**。在「设置 › 界面」中选择原生界面或 DSH 网页版。可以更换主题、图标、壁纸和对话字号。

### 连接电脑

| 想做的事 | 入口和操作 |
| --- | --- |
| 使用电脑或服务器上的 DSH | 在[远程主机](docs/guide/zh/03-engine-hosts.md)里添加 SSH 主机，或用 [DSHarness Remote](https://github.com/liguobao/ds-harness-remote) 登录或扫码配对。从对话列表底部切换主机。 |
| 在手机上打开 ZCode 桌面工作区 | 进入「全部功能 › 工具 › ZCode」，扫描桌面二维码或粘贴工作区链接，核对后点**确认并连接**。 |

[ZCode 远程](docs/guide/zh/14-all-features.md#zcode-远程)支持手动双向传递文字。先点选 ZCode 消息输入框，再点**带到 ZCode**，核对最近一轮 DSH 请求和回复后填入。反向操作时，选中网页文字并点**带回 DSH**，确认后放入当前对话或新对话的草稿。两边都由你手动发送。对话不会自动同步，双方不共用会话 ID，也不传递附件、工具状态或审批。

### 手机操控与 Root Shell

[手机操控](docs/guide/zh/04-phone-control.md)需要正常模式下的本机引擎。读屏和点按需要 Android 无障碍服务。侧载安装后如无法开启，请查看系统应用信息里的「允许受限制的设置」。不打扰模式需要 Android 14 及以上和受支持的连接方式，例如 Shizuku 或自连 ADB。

[Root Shell](docs/guide/zh/04-phone-control.md#root-shell) 默认关闭，位于「设置 › 手机操控 › 更多设置 › Root shell」。它需要设备已有 Root 权限，独立于 Android Shell 和工作区终端。每条命令执行前都要在手机上单独确认，即使选择 FULL 模式或已允许其他操作也不例外。核对完整命令和参数，不确定就取消。停止命令无法撤销已做的更改。

## 常见问题

### 更新时为什么无法覆盖安装？

签名不同的安装包不能互相覆盖。早期测试包或自行编译的 debug 包可能使用了不同的签名。**卸载会清空本机对话和运行环境**，请先备份重要数据并确认备份可用，再决定是否卸载重装。

### 如何连接远程主机？

- SSH 主机需要开启 SSH 并安装 `@deepseek-ai/dsh`。App 可以管理启动，也可以连接已有实例。
- DSH Remote 支持账号登录或扫码配对，无需手动转发端口。原生对话使用端到端加密。打开[远程网页版](docs/guide/zh/03-engine-hosts.md#打开-remote-主机的网页版)时，网页隧道会解密并转发流量，这一段不提供端到端加密。

### 切到后台后引擎停止或收不到通知怎么办？

按「设置 › 后台运行」中的指引检查电池优化、常驻通知和最近任务锁定。静音音频保护和后台定位保护默认关闭，可按需开启，会增加耗电。后台定位保护不保存或发送坐标。远程连接由独立服务维持。

### 发不出消息、一直没回复，或本机引擎启动失败怎么办？

1. 查看对话列表底部的主机状态。本机可查看引擎日志，远程主机按提示重连或重新登录。在**选择模型**里检查 API Key 或添加渠道。
2. 引擎连续启动失败后，默认会进入安全模式并跳过插件。可以停用第三方插件后重启或恢复上次可用配置。**重置和卸载都会清空本机数据**，排查时先尝试其他办法。
3. 在「设置 › 诊断」导出诊断包，或点**让 AI 看诊断**。对外发送前务必人工复核并遮盖敏感信息。详见[常见问题](docs/guide/zh/11-faq.md)。

### 支持其他模型和自定义 MCP 服务器吗？

支持 DeepSeek 账号、API Key 和兼容 OpenAI 或 Anthropic 接口的渠道。在**连接器与 MCP**里可以配置服务器，也可以从 Codex 或 Claude Code 导入。详见[模型与渠道](docs/guide/zh/02-models.md)和[插件](docs/guide/zh/08-plugins.md)。

## 从源码构建

在 Linux x86_64 主机上运行以下命令。工具链脚本默认安装 JDK 17、Flutter 3.47.7 和 Android SDK/NDK。依赖与验证步骤见[贡献指南](CONTRIBUTING.md)。

```bash
git clone https://github.com/ccch1mneyyy/dsh-go.git && cd dsh-go
bash tooling/setup-toolchain.sh && source tooling/env.sh
bash runtime/build-runtime.sh arm64-v8a
bash tooling/build-apk.sh -f arm64
```

产物为 `app/build/app/outputs/flutter-apk/app-arm64-release.apk`。未配置 `app/android/key.properties` 时使用 debug 签名。为模拟器构建时，将运行时 ABI 换成 `x86_64`，APK flavor 换成 `x64`。

## 目录

| 路径 | 内容 |
| --- | --- |
| [app/](app/README.md) | Flutter 界面、Riverpod 状态与 Android Kotlin 宿主 |
| `packages/` | Dart 包 `dsh_client`、`dsh_remote` 和带补丁的 `dartssh2` |
| `runtime/` | Android 运行时组装、引擎补丁、App 桥接与媒体插件 |
| `sdk/plugin-kit/`、`examples/plugins/` | 原生插件开发工具包与示例 |
| `market/` | 插件市场目录与静态检查工具 |
| `docs/` | 双语用户指南、架构地图与插件文档 |
| `tooling/` | Android 工具链、构建与诊断脚本 |

## 隐私与风险提示

- **核验 AI 的回答与操作。** AI 可能出错，也可能受网页或文件中恶意指令的误导。重要结果请人工核验，勿单靠 AI 做医疗、法律或资金决策。
- **保留默认保护。** 命令、文件修改和手机操控可能导致数据丢失或账号、资金损失。密码、支付和系统设置等敏感操作默认交还给你。放宽应用规则或解除限制会降低防护，尤其应避免在有支付或银行信息的设备上这样做。Root Shell 可以更改系统，命令检查不能提供沙箱隔离。
- **检查数据去向。** 即使引擎运行在本机，模型请求和手机操控所需的屏幕内容仍可能发给配置的服务商。本机网页界面仅供 App 自身访问。请保管好工作区链接和二维码，传递文字前检查预览并移除隐私信息。详见[数据说明](docs/guide/zh/11-faq.md#app-会发送哪些数据)。
- **备份重要数据。** 只连接可信主机，留意第三方服务和模型费用。软件按现状提供，担保与责任限制见 [LICENSE](LICENSE) 第 15–17 条，不减损你的法定权利。

## 参与贡献

目前不接受外部 PR。请通过 [Issues](https://github.com/ccch1mneyyy/dsh-go/issues) 反馈问题和建议，详见[贡献指南](CONTRIBUTING.md)。安全问题请按[安全报告说明](SECURITY.md)私密报告。

## 授权与致谢

- 主体代码采用 [AGPL-3.0](LICENSE)，`sdk/` 和 `examples/` 采用 MIT。第三方代码、协议和素材的许可与署名见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，包括经作者授权按 MIT 使用的 Phase 代码。
- DSH Go 名称、标识和指定美术素材不在 AGPL 授权范围内。不得未经授权用于商业化套皮或收费分发。发布修改版时请使用自己的名称和素材，详见 [ASSETS.md](ASSETS.md)。
- 欢迎 fork 学习、自用与二次开发。发布衍生产品前，原作者 [ccch1mneyyy](https://github.com/ccch1mneyyy) 希望你通过 [Issues](https://github.com/ccch1mneyyy/dsh-go/issues) 提前联系，并在 README、应用内「关于」页和发布页注明[主仓库](https://github.com/ccch1mneyyy/dsh-go)和原作者。此为协作请求，不对 AGPL-3.0 追加限制。请保留必要的版权和许可声明。
- 感谢 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)、李国宝的 [DSHarness Remote](https://github.com/liguobao/ds-harness-remote) 和 [DSH-TUI](https://github.com/ccch1mneyyy/dsh-TUI)。

DSH Go 与 DeepSeek 没有关联，也不代表 DeepSeek。DeepSeek 名称与标识归其所有者所有。
