# DSH Go

[简体中文](README.md) · **English** · [User guide](docs/guide/README.md) · [Architecture](docs/architecture.md)

DSH Go is an unofficial, open-source [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) client for Android only. Run the bundled DSH `0.3.0-rc.1` engine on your phone or connect to DSH on a computer or server. The local engine runs without root or Termux.

<a id="download"></a>

## Install

Download the `arm64` APK from [GitHub Releases](https://github.com/ccch1mneyyy/dsh-go/releases/latest) or the [download page](https://go.chimneys.ai/download). DSH Go supports 64-bit ARM devices running Android 8.0 (API 26) or later. It offers in-app updates and is distributed outside Google Play.

On first launch, choose **This phone** or **Remote host**, then configure your model. Allow about 1 GB of free space for the local runtime. A remote-only setup skips that installation. DSH Go is free. Model requests require a network connection and are billed by your configured provider.

## Features

- **Chat and files.** Switch models and providers, attach images or files, listen to replies and use interactive charts and cards. Steer, queue or interrupt a reply, or adjust tasks from the timeline. The interface supports landscape, tablets, hardware keyboards, Chinese and English.
- **Workspaces and automation.** Browse files, open a terminal, work with subagents and agent teams, use DS Bot and schedule tasks. Each host manages its own conversations and workspaces.
- **Plugins, connectors and MCP.** Install plugins from the market and manage connectors for Feishu, WeCom, DingTalk and Notion alongside custom MCP servers. The repository includes [plugin guides](docs/plugins/en/README.md) and an [SDK](sdk/plugin-kit/README.en.md).
- **Interface and appearance.** Choose the native interface or DSH Web under **Settings › Interface**. Customize themes, icons, wallpaper and chat text size.

### Connect to a computer

| Goal | How to start |
| --- | --- |
| Use DSH on a computer or server | In [Remote host](docs/guide/en/03-engine-hosts.md), add an SSH host or sign in or pair by QR code with [DSHarness Remote](https://github.com/liguobao/ds-harness-remote). Switch hosts at the bottom of the chat list. |
| Open a ZCode desktop workspace on your phone | Go to **All features › Tools › ZCode**, scan the desktop QR code or paste the workspace link, check the destination and tap **Confirm and connect**. |

[ZCode Remote](docs/guide/en/14-all-features.md#zcode-remote) lets you move text manually in either direction. Focus the ZCode message editor, tap **Continue in ZCode**, then review and insert your latest DSH request and reply. To bring a passage back, select text on the page and tap **Continue in DSH**. Confirm it as a draft in the current chat or a new one. You send each message yourself. Conversations never sync automatically. The apps do not share session IDs or transfer attachments, tool state or approvals.

### Phone control and Root Shell

[Phone control](docs/guide/en/04-phone-control.md) requires the local engine running outside Safe mode. Screen reading and tapping use Android Accessibility. If Android blocks the switch after sideloading, check **Allow restricted settings** in the system app info screen. Non-disruptive mode needs Android 14 or later and a supported connection such as Shizuku or self-ADB.

[Root Shell](docs/guide/en/04-phone-control.md#root-shell) is off by default under **Settings › Phone control › More settings › Root shell**. It requires a device with root access and is separate from Android Shell and the workspace terminal. Your phone prompts you before every command, even in FULL mode or after approving other actions. Check the entire command and its arguments. Cancel if unsure. Stopping a command cannot undo changes already made.

## FAQ

### Why won’t an update install over my current build?

Android requires matching signatures. Early test builds or local debug builds may use a different key. **Uninstalling erases local chats and the runtime.** Back up important data and verify the backup before deciding whether to reinstall.

### How do I connect to a remote host?

- Enable SSH and install `@deepseek-ai/dsh` on the host. DSH Go can manage startup or connect to an existing instance.
- DSH Remote supports account sign-in or QR pairing without manual port forwarding. Native chats use end-to-end encryption. When you open [DSH Web on a Remote host](docs/guide/en/03-engine-hosts.md#open-dsh-web-on-a-remote-host), the web tunnel decrypts and forwards traffic. That part of the connection lacks end-to-end encryption.

### What if the engine stops in the background or notifications don’t arrive?

Follow **Settings › Background running** to check battery optimization, the persistent notification and locking the app in Recents. Silent audio and background location protection are off by default and can increase battery use. Location protection never stores or sends coordinates. A separate service maintains remote connections.

### What if messages won’t send, replies stall or the engine fails to start?

1. Check the host status at the bottom of the chat list. Inspect local engine logs or follow the prompts to reconnect or sign in to a remote host. Check your API key or add a provider under **Choose model**.
2. After repeated startup failures, the default behavior is to enter Safe mode and skip plugins. Try disabling third-party plugins and restarting, or restore the last working configuration. **Reset and uninstall both erase local data.** Try other steps first.
3. Export a diagnostics bundle from **Settings › Diagnostics** or tap **Let the AI read diagnostics**. Manually review and redact sensitive information before sending anything to others. See [Troubleshooting](docs/guide/en/11-faq.md).

### Can I use other models and custom MCP servers?

You can use a DeepSeek account, an API key or an OpenAI- or Anthropic-compatible provider. In **Connectors & MCP**, configure servers or import them from Codex or Claude Code. See [Models and providers](docs/guide/en/02-models.md) and [Plugins](docs/guide/en/08-plugins.md).

## Build from source

Run these commands on Linux x86_64. The toolchain script installs JDK 17, Flutter 3.47.7 and the Android SDK/NDK by default. See [Contributing](CONTRIBUTING.en.md) for dependencies and verification steps.

```bash
git clone https://github.com/ccch1mneyyy/dsh-go.git && cd dsh-go
bash tooling/setup-toolchain.sh && source tooling/env.sh
bash runtime/build-runtime.sh arm64-v8a
bash tooling/build-apk.sh -f arm64
```

The APK is written to `app/build/app/outputs/flutter-apk/app-arm64-release.apk`. Without `app/android/key.properties`, the build uses debug signing. For an emulator, use the `x86_64` runtime ABI and the `x64` APK flavor.

## Repository layout

| Path | Contents |
| --- | --- |
| [app/](app/README.md) | Flutter UI, Riverpod state and the Android Kotlin host |
| `packages/` | Dart packages `dsh_client`, `dsh_remote` and a patched `dartssh2` |
| `runtime/` | Android runtime assembly, engine patches, app bridge and media plugin |
| `sdk/plugin-kit/`, `examples/plugins/` | Native plugin authoring kit and examples |
| `market/` | Plugin market catalog and static checks |
| `docs/` | Bilingual user guide, architecture map and plugin documentation |
| `tooling/` | Android toolchain, build and diagnostic scripts |

## Privacy and risks

- **Verify AI answers and actions.** AI can make mistakes or follow misleading instructions in web pages or files. Check important results yourself and seek qualified advice for medical, legal or financial decisions.
- **Keep default protections.** Commands, file changes and phone control can cause data loss or compromise accounts or funds. The app hands passwords, payments and system settings back to you by default. Relaxing app rules or lifting limits reduces protection. Avoid doing so on devices with payment or banking access. Root Shell can change the system, and its command checks provide no sandbox isolation.
- **Check where data goes.** Even with a local engine, model requests and screen content needed for phone control may go to the configured provider. The local web interface accepts access only from the app. Keep workspace links and QR codes private. Remove sensitive details from text previews before transferring them. See [What the app sends](docs/guide/en/11-faq.md#what-the-app-sends).
- **Back up important data.** Connect only to trusted hosts and monitor third-party service and model fees. The software is provided as is under sections 15–17 of the [license](LICENSE), without limiting your statutory rights.

## Contribute

External pull requests are currently closed. Use [Issues](https://github.com/ccch1mneyyy/dsh-go/issues) for bug reports and suggestions. See [Contributing](CONTRIBUTING.en.md). Report security issues privately through the [security policy](SECURITY.en.md).

## License and acknowledgments

- The core code uses [AGPL-3.0](LICENSE). The SDK and examples use MIT. [Third-party notices](THIRD_PARTY_NOTICES.md) cover code, protocols and assets, including Phase-derived code used under MIT with permission.
- The DSH Go name, logo and designated artwork are outside the AGPL license. Unauthorized commercial reskins and paid distribution using those assets are prohibited. Use your own name and artwork when publishing a modified build. See [ASSETS.md](ASSETS.md).
- You are welcome to fork the project for study, personal use or further development. Before publishing a derivative, the original author [ccch1mneyyy](https://github.com/ccch1mneyyy) asks that you get in touch via [Issues](https://github.com/ccch1mneyyy/dsh-go/issues) and credit the [main repository](https://github.com/ccch1mneyyy/dsh-go) and author in the README, in-app About screen and release page. These requests add no restrictions to AGPL-3.0. Preserve required copyright and license notices.
- Thanks to [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), Li Guobao’s [DSHarness Remote](https://github.com/liguobao/ds-harness-remote) and [DSH-TUI](https://github.com/ccch1mneyyy/dsh-TUI).

DSH Go is unaffiliated with DeepSeek and does not represent it. DeepSeek names and marks belong to their respective owners.
