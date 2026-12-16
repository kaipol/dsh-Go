# Settings

Tap the gear at the bottom of the chat list to open Settings; touch and hold it to search right away. The round button beside it opens All features, which ends with shortcuts to common settings. In Web mode, tap the app logo and choose **App settings**.

<!-- nav: commonSettings -->
`Settings` · [Open](dshgo://open/settings)

Settings are grouped into six areas: AI, Capabilities, Appearance, General, Hosts, and Help and about. Rows that open a page show their current state on the right.

## Search

Tap **Search settings** at the top and type a name or everyday phrase in English or Chinese ("dark", "keep alive", "don't ask", "api key"). Renamed settings match their old names too. Tap a result to jump straight to that row; when nothing matches, you can send the question to the AI in a new chat.

## Top card

The top card shows your DeepSeek account or API key and balance; tap it to open your account ([Open](dshgo://open/account)). The bottom line shows the local engine state and opens its page. If no local runtime is installed, you aren't signed in, and a remote host is active, the card shows that host instead.

## AI

- **Models** ([Open](dshgo://open/models)): manage providers and default models; see [Models and providers](02-models.md).
- **Permissions** ([Open](dshgo://open/permission)): control how chats run commands and edit files; see Permissions below.
- **Personalization** ([Open](dshgo://open/personalization)):
  - **Personal preferences** (local engine only): standing instructions for new chats; clear and save to remove them.
  - **Visual replies** (local engine only): on by default, letting the AI reply with charts (line, bar, scatter, radar, gauge, heatmap, Gantt, funnel, waterfall, box plot, candlestick and more), function plots, comparison cards and tappable options, hand you a small calculator, quiz, timer (it alerts you even with the app in the background) or checklist you can drag and tap that works out results on the spot, or build a small web app you can use right in the chat. Cards fill in while they are written, charts and tables open full screen to zoom, and a long press on a card or chart lets you save an image or copy its data. Tap **Restart now** after changing it.
  - **Agent presets** ([Open](dshgo://open/agent-presets)): pick the default working preset for new chats, or create, copy and edit presets. Coding presets such as **Standard mode** and **PTC mode** include `bash`, `run_code` and other tools; pure persona presets may carry no tools at all.

## Capabilities

- **Phone control** ([Open](dshgo://open/phone)) includes the floating bar, app rules and phone skills. [Root Shell](04-phone-control.md#root-shell) is off by default and prompts you before every command.
- **Web search** ([Open](dshgo://open/web-search)): set the current host's search API key or switch to **New search API**.
- **Plugins** ([Open](dshgo://open/plugins)): see [Plugins](08-plugins.md); some plugins add rows below.
- **Images and video** ([Open](dshgo://open/media)): manage the current host's media providers, API keys and default models. Image and video services for the same provider and origin can share one key (consumers are listed in details). Enter the API root URL rather than a full generation endpoint; changing origin or reusing a key across origins asks for confirmation. **Check saved configuration** validates local settings only and does not check keys, balance or model permissions online. If the plugin is missing, tap **Install on this host**; see [Chat](01-chat.md) for usage.

## Appearance

- **Theme** ([Open](dshgo://open/appearance)), **Chat text size** and **Collapse steps when done**: see [Appearance](09-appearance.md).

## General

- **Interface** ([Open](dshgo://open/interface)):
  - Under **Home**, choose **Native** or **Web**. You can also open Web just once. See [Web mode](05-web.md).
  - Chat and shortcuts: toggle new-chat **Chat suggestions**, **Send with hardware Enter**, **Table tint**, and configure **Swipe-left shortcuts** (see [Chat](01-chat.md)).
  - **Sounds & haptics**: **Haptic feedback**, **Haptics while replying**, **UI sounds** and **Launch sound** are on by default. Completion, approval prompts, questions and errors each have distinct rhythms and cues. Sounds follow media volume and stay silent on silent or vibrate; system touch vibration settings can also disable app haptics.
- **Language**: **System**, **简体中文** or **English**.
- **Notifications** ([Open](dshgo://open/notifications)): turn on **Allow notifications**, then choose **Turn complete**, **Error or stopped**, **Needs approval** and **Questions for you**. Remote-host alerts require the app running and connected; sound, banners and lock-screen visibility are managed in system settings.
- In **Read aloud** ([Open](dshgo://open/voice)), choose a [reading voice](dshgo://open/voice-reading). Use a system voice or configure a provider and API key.
- **Performance** ([Open](dshgo://open/performance)): choose **Auto**, **Full** or **Light**, adjust glass blur, interface motion, fluid motion and **Motion details** (when animations are on, toggle **Progressive edge blur**, **Thinking text shimmer**, **Text scramble reveal** and **Dynamic toolbar motion** individually), plus **Refresh rate** (Auto / Max / System).
- **Background running** ([Open](dshgo://open/background)): see [Troubleshooting](11-faq.md). Shows when setup is still needed.
- **System permissions** ([Open](dshgo://open/system-permissions)): review the system permissions each feature uses.
- [Privacy and sharing](dshgo://open/privacy) explains how **Text recognition** handles data. If the current host supports it, you can also set **Upload chat logs to DeepSeek**. See [Troubleshooting](11-faq.md).

## Hosts

- **Local engine** ([Open](dshgo://open/engine)) and **Remote host** ([Open](dshgo://open/remote)): see [Engine and remote hosts](03-engine-hosts.md).
- **Engine parameters** ([Open](dshgo://open/engine-settings)): **Runtime** (**Subagent**, **Agent loop**, **Command execution**) and **Plugins** (**Plugin inventory** and plugin-specific settings).

## Help and about

- **Help**: starts a new chat asking what the app can do so the AI answers from this guide (hidden in Web mode).
- **Diagnostics** ([Open](dshgo://open/diagnostics)): inspect the environment, export a diagnostics bundle, **Let the AI read diagnostics**, or turn on **Automatic failure analysis** (off by default); see [Troubleshooting](11-faq.md).
- **About DSH Go** ([Open](dshgo://open/about)):
  - **Version** shows your version and the build number in parentheses. When an update is available, the Settings page shows **Update available**.
  - Tap **Check for updates** to read **What’s new** or skip a version.
  - **Check automatically**: on by default, checking on launch or resume at most once per 24 hours after a successful check; skipped versions aren't offered again and nothing installs automatically.
  - Tap **Open-source licenses** to view the licenses. **Original author of DSH Go** lists the author’s website and social profiles.

## Permissions

<!-- nav: commonSettings,featuresPermissions -->
`Settings › Permissions` · [Open](dshgo://open/permission)

- **Current chat**: shown when a chat is open; changes that chat only.
- **Default for new chats**: **Read only**, **Workspace write** or **Full access**. Selecting **Full access** asks **Turn on Full access?** first; on the local engine, native new chats and automations run commands and edit files without asking (remote hosts, Web mode, Safe mode and existing chats aren't affected). Switching back leaves already-created chats unchanged. Root Shell still prompts before every command.
- **Access phone files** (local engine only): grants storage access so phone files appear under `/sdcard` in Linux for the AI to read and write. Toggling restarts a running engine and interrupts active replies.
- **Phone control confirmation**: opens **Confirmation** on the Phone control page; see [Phone control](04-phone-control.md).
