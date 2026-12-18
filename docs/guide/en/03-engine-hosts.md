# Engine and remote hosts

DSH can run right on this phone (this phone's engine), or on your computer or server with your phone connecting to it. Chats, workspaces and plugins belong to each host.

## This phone or remote

The first time you open the app, choose how to use it:

- **This phone**: installs the runtime on your phone; everything runs on this phone. The option shows the storage and memory it needs.
- **Remote host**: uses DSH on your computer or server, with nothing installed on the phone. Recommended when the phone is short on memory or storage.

To import your DeepSeek chats, connect to a host that supports imports and follow the steps in [Workspaces](17-workspaces.md).

You can add DSH to this phone anytime: tap **Install runtime** on the engine page, or tap **This phone** when switching hosts. It starts once installed.

## This phone's engine

<!-- nav: commonSettings,hubSettingsEngine -->
`Settings › Local engine` · [Open](dshgo://open/engine)

- **Start**, **Stop**, **Restart**: stopping asks first; both stopping and restarting interrupt active chats.
- If the engine fails to start, the page shows the cause and ways to fix it, such as retrying, **Start in Safe mode** or viewing logs.
- **Start when DSH Go opens**: on by default. As long as DSH is installed on this phone, opening the app starts it, even while you use a remote host. Turn it off if you don't need that.
- **Automatic Safe mode**: on by default. After two failed starts in a row, starts without plugins.
- **Start in Safe mode**: enter Safe mode by hand. Once fixed, tap **Return to normal mode**. Entering and leaving both restart the engine.
- **Logs**: the engine's live output.
- **Background running** and **Diagnostics**: see [FAQ](11-faq.md).

## Resume after restart and host notices

If a host restarted while chats were running, an **After the restart** banner appears at the top once reconnected: tap **Resume all** or **Details** to pick which interrupted chats to continue (unselected ones are left stopped). Important host notices also appear in a notice card at the top of the shell.

## Updates and installed tools

Normal engine updates replace only app-managed engine components without rebuilding your Linux system: apt tools (such as gh), default global npm packages, Python/pip packages, settings and workspaces stay. Bundled DSH, Node, pnpm and bridge directories are app-managed — do not install custom software there. After a major Node update, third-party native extensions may need rebuilding.

Upgrades verify architecture, Ubuntu version and Python before adopting an existing runtime. If compatibility cannot be confirmed, the manifest is invalid or leftover processes are running, the update stops and explains why without wiping the environment. Retry an interrupted upgrade instead of deleting recovery directories manually.

Before a base-system change, take a full external backup while the engine is stopped (diagnostics bundles and exported chat logs are not environment backups). On a compatibility warning, keep the environment intact rather than resetting or uninstalling the app.

## Workspace index recovery

<!-- nav: commonSettings,hubSettingsEngine,workspaceRecoveryEnable -->
`Settings › Local engine › Use a recovery workspace index`

If the local workspace index becomes damaged, switch to an isolated recovery index to rescue chats: enabling it restarts the local engine and rebuilds the list from existing folders without deleting the original index, chats, plugins or credentials (old custom names, order and archive state are not carried over, and empty folders may not appear). Tap **Use the original index again** anytime to switch back.

## Ubuntu directory sharing (Android)

<!-- nav: commonSettings,hubSettingsEngine,fileSharingWorkspaceTitle -->
`Settings › Local engine › Share workspace directory`

<!-- nav: commonSettings,hubSettingsEngine,fileSharingRootMaintenanceTitle -->
`Settings › Local engine › Ubuntu rootfs (maintenance mode)`

<!-- nav: commonSettings,hubSettingsEngine,fileSharingOpenFilesTitle -->
`Settings › Local engine › Open in file manager`

Shown on Android once the local runtime is unpacked. Exposes directories to external SAF file managers (such as MT Manager or Material Files); these folders do not appear over USB (MTP).

- **Share workspace directory**: lets SAF file managers read and write `/root/workspace` concurrently while the engine runs; turning it off revokes external bookmarks immediately.
- **Ubuntu rootfs (maintenance mode)**: high-risk repair switch. Stops and locks the engine so external file managers can repair system libraries or configs inside the full rootfs; turn it off when done to resume engine starts.
- **Open in file manager**: launches the system file browser, or shows manual mount instructions on ROMs without a native entry.

## Reset the runtime

<!-- nav: commonSettings,hubSettingsEngine,phoneEngineReset -->
`Settings › Local engine › Reset runtime`

Deletes data on this phone and reinstalls the runtime, to fix a runtime that won't start. In the dialog:

- **Keep interface settings and skills**: on by default.
- **Keep installed plugins and settings**: off by default.

With the defaults, chats, workspaces, plugins and settings are deleted, including custom model providers; the DeepSeek key saved in the app is filled back in. Anything else in the home folder (`/root`) goes too, including files in your workspaces, `AGENTS.md` and data that plugins store themselves, such as memories. The dialog spells out what will go; tap **Delete and reset** and the app reinstalls the runtime. A reset can't be undone, so export chats you need first with `/export` or **Export chat log** in All features.

## Uninstall the runtime

<!-- nav: commonSettings,hubSettingsEngine,localEnvUninstall -->
`Settings › Local engine › Uninstall runtime`

Frees up storage. Chats, workspaces, plugins, settings, interface settings and skills on this phone are all deleted, and nothing is reinstalled. To use this phone's engine again, tap **Install runtime** on the same page. If you only need a break, stop the engine and turn off **Start when DSH Go opens**.

## Switch hosts

Open the chat list and tap the current host's name at the bottom to open **Switch host**, then choose **This phone** or a remote host. With no remote hosts yet, tap **Connect a computer or server**; otherwise tap **Manage remote hosts**.

Tap the icon to the left of the host name for details: remote hosts show their name, connection status and current network path, with an on-demand latency measurement where supported. For this phone, it opens **Local engine**. The host name and dropdown arrow still switch hosts.

<!-- nav: remoteSwitchHost,remoteManageHosts -->
`Switch host › Manage remote hosts` · [Open](dshgo://open/remote)

It's in Settings too:

<!-- nav: commonSettings,commonRemoteHost -->
`Settings › Remote host`

On launch, the app reconnects to the host you used last. To start on this phone every time, turn off **Connect to the last host** on the remote hosts page; saved hosts stay, and you can connect to them by hand any time.

## Add an SSH host

The host needs SSH enabled and DSH installed (`npm i -g @deepseek-ai/dsh`).

1. On the remote hosts page, tap **Add SSH host**.
2. Enter the **Host** and **Username**. **Port** defaults to 22. The name is optional.
3. Sign in with a **Password** or a **Private key**. You can **Import from file**, and add a **Private key passphrase (optional)**. Passwords and keys stay on this phone.
4. **Instance management** defaults to **Managed**: **Start command** defaults to `dsh web`; if you installed DSH with nvm, enter its full path. For an instance you manage yourself, select **Attach only** and enter its **Remote DSH port** and **DSH launch token** from its launch URL. **Working directory (optional)** is where new chats start; use an absolute path in attach-only mode.
5. Tap **Test connection**. The first time, **Trust this host?** appears: check the fingerprint on the host, and tap **Trust and connect** if it matches.
6. Tap **Save**, then select the host in the list.

In managed mode, testing starts or reuses DSH on the host, and it keeps running afterwards. **Attach only** opens an SSH tunnel to the specified port on remote `127.0.0.1`. It never discovers instances, starts, stops or restarts DSH, or reads/writes managed state files. Start the instance yourself first and keep it running. If connection fails, check the port and token; the app never restarts it as a repair. The token stays in secure storage on this phone, like the SSH password and private key.

Managed mode refuses to replace a live instance whose start command differs or launch log is missing. A rejected token or refused reused port never authorizes a restart either. Check the settings or use **Attach only** first. If you really intend to replace the app-recorded instance, choose **Restart managed DSH** in the DSH section of Edit host and confirm. This may interrupt other clients and active chats; normal **Test connection** never performs it. Confirmed dead managed processes can still be started automatically.

**SSH compression** is on by default, negotiating compression after authentication. Unsupported servers continue uncompressed. Turn it off in the host form if needed; save and establish a new SSH connection to apply.

To change or delete a host, tap **Edit** next to it to open **Edit host**; **Delete this host** is at the bottom. Deleting removes only the settings, password, key and launch token saved on this phone; DSH and chats on the host stay.

## Pair a DSH Go computer

On the computer, generate and copy its pairing link in DSH Go. On the phone, open **Remote host** and tap **Pair a computer**, paste the link, check the computer name and addresses, then confirm. Pairing gives this phone access to that computer's agents; pair only your own computer.
