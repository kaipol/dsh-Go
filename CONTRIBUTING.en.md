# Contributing

[中文](CONTRIBUTING.md) · [Project overview](README.en.md)

## No external pull requests for now

This repository currently **does not accept any external pull requests** (code, docs, configuration or templates).

- External PRs are closed automatically by the intake check, see `.github/workflows/pr-gate.yml`.
- For feature ideas, improvements or bug reports, please [open an issue](https://github.com/ccch1mneyyy/dsh-Go/issues/new/choose) with the use case and expected behavior.
- Internal PRs by the maintainer (and maintainer agents) are unaffected.

This page will be updated when external PRs reopen.

## Welcome

Contributions through issues are welcome — bug reports, documentation and translation improvements, tests, or plugin work. For larger changes to protocols, data formats or permissions, explain the problem and proposed approach before implementation so work can be coordinated.

## Report an issue

Use the repository's bug report or feature request template. Include the app version, Android version, device ABI, host connection type and minimal repeatable steps. Add a screenshot or short recording for interface issues, after reviewing and redacting private information.

For credential exposure, unauthorized access or actions, and other security issues, follow [SECURITY.en.md](SECURITY.en.md) for private reporting.

## Set up development

The app supports Android only. Follow the [build instructions](README.en.md#build-from-source) to prepare the toolchain and runtime. Ordinary app development does not require the maintainer's signing key, beta-channel token or production deployment credentials.

- Use the repository’s Flutter version and meet the app’s Dart SDK requirement.
- Use JDK 17 and match the runtime ABI to the APK flavor.
- The plugin SDK requires Node.js 22.19 or later. Use `sdk/plugin-kit/` directly. The SDK is unavailable on npm.

The bundled runtime uses DSH `0.3.0-rc.1` and Node.js `24.22.3`. Builds and CI select the lockfile using `DSH_VERSION` in `runtime/build-runtime.sh`. The `runtime/locks/dsh-0.2.1-rc.4/` and `runtime/locks/dsh-0.2.2-rc.1/` directories provide baselines for compatibility tests against older hosts.

## Verify Android behavior

- [Root Shell](docs/guide/en/04-phone-control.md#root-shell) is off by default. Verify that the phone prompts before every command, including in FULL mode, and that cancelling the prompt prevents execution. Stopping a command cannot undo changes already made.
- [ZCode Remote](docs/guide/en/14-all-features.md#zcode-remote) supports manual text transfer in both directions. Use fictional content to check insertion of the latest DSH turn into the focused ZCode editor and return of selected workspace text to a DSH draft. Sending is manual in both apps. They do not automatically sync conversations or share session IDs. Keep real links and QR codes out of test materials.

## Keep changes focused

Each internal PR should address one independently reviewable problem. Explain the old behavior, its trigger and the resulting behavior. Keep unrelated renames, formatting and directory moves out of the change.

- Maintain interface text in the existing Chinese and English structure. Prefer existing components and icons.
- Add tests that cover behavior changes. For text or layout-only changes, provide relevant checks or screenshots.
- When changing a client, bridge or plugin protocol, check compatibility and the callers on the other side.
- Edit generator inputs, then regenerate their outputs.
- Keep documentation and comments concise. Omit one-off process logs, progress diaries and per-patch contract documents. Record behavioral invariants in regression tests and PR notes. Explain reasons, boundaries and pitfalls in comments. Avoid restating code, adding phase numbers or linking to obsolete documents.
- For new or adapted third-party content, record the project, version or commit, source files and license. Keep required attribution, license text and modification notices. Check compatibility with the destination directory's license. Moving a file does not change its license.

## Common checks

Run these commands from the repository root. Select checks relevant to your change and record the commands and actual results in the PR. If a device, asset or dependency is unavailable, say what was not run and why.

[CI](.github/workflows/ci.yml) runs general checks and those affected by each PR. Pushes to `main` run the full suite. Look for `CI OK`. CI uses no physical devices or real accounts, so verify those separately.

For PRs, `app/tool/bundle_tests.py` compiles each directory of Flutter tests once. Test files in the bundle use one process and reset common state before each file. CI reruns failed files individually and uses that result. If a file fails only in the bundle, CI names it in a warning. Add it to `app/test/bundle_solo.txt`. On `main`, CI runs each file individually.

**Flutter app**

```bash
(cd app && flutter pub get && flutter analyze && flutter test)
```

**Hot reload on a physical device**

`tooling/dev-run.sh` uses `adb install -r` to install the debug build over the existing release build, then runs `flutter attach`. Press `r` to reload. The signing key in `app/android/key.properties` must match the installed build. A failed `flutter run` installation may uninstall the app and erase its data. Check layout, sizes and colors in debug mode and assess smoothness on a release build.

**Targeted Android checks**

```bash
(cd app && flutter test test/phone/root_shell_channel_test.dart test/phone/root_shell_page_test.dart test/zcode/)
(cd app/android && gradle :app:testArm64DebugUnitTest --tests '*RootShell*' --tests '*ZCode*')
```

**Dart packages**

```bash
(cd packages/dsh_client && dart pub get && dart analyze && dart test)
(cd packages/dsh_remote && dart pub get && dart analyze && dart test)
```

**Engine bridge and patches**

```bash
node --test runtime/tests/*.test.mjs
python3 -I runtime/tests/test_patch_dsh.py
```

**Plugin SDK**

```bash
(cd sdk/plugin-kit && npm install && npm test)
```

The SDK type check requires its TypeScript development dependency. That test is skipped when TypeScript is not installed. Review the output and distinguish a skip from a pass. See [SDK maintenance](sdk/plugin-kit/README.en.md) for generator and synchronization steps.

**Interface text**

After editing the Chinese and English ARB files in `app/lib/l10n/parts/`, regenerate the text and check it.

```bash
python3 app/tool/l10n_merge.py
python3 app/tool/l10n_merge.py --check
```

**User guide**

After editing `docs/guide/`, synchronize the app’s bundled guide skill.

```bash
python3 app/tool/guide_sync.py
python3 app/tool/guide_sync.py --check
```

**UI configuration skill**

After editing instructions, the checker, examples or the schema in `app/tool/ui_skill/`, regenerate and check the bundled skill.

```bash
python3 app/tool/ui_skill_sync.py
python3 app/tool/ui_skill_sync.py --check
```

**Plugin authoring skill**

After editing `sdk/plugin-kit/skill/` or the relevant SDK inputs, run both synchronization commands.

```bash
node sdk/plugin-kit/scripts/sync-skill.mjs
node sdk/plugin-kit/scripts/sync-skill.mjs --check
```

**Documentation hygiene**

Run this check after editing documentation, the architecture map or documentation links in source comments.

```bash
python3 tooling/check_docs_hygiene.py
```

For APK validation, use the build entry point in the README. For changes to Android processes, PRoot, direct startup, phone control (including Root Shell) or update installation, record the ABI, Android version, startup mode and device used. Desktop test results do not establish device behavior.

Routine contribution checks exclude online checks, deployments and publishing scripts. When changing a service, verify that tests target your own local environment. Never run examples with production credentials.

## Open an internal PR

Use the default PR template in Chinese or English and include the following information.

1. The problem, why the change is needed and the resulting behavior.
2. Related issues, affected modules and compatibility effects.
3. Checks actually run, their results and remaining verification gaps.
4. Before-and-after screenshots or recordings for UI changes, using test data with private content removed.
5. Sources and licenses of new content, and any notices that must be updated.

Review the diff for credentials, personal configuration, real conversations, device serial numbers, build caches and private operations notes. Manually inspect diagnostics and logs as automatic redaction can miss sensitive content.

Keep discussion focused on problems, evidence and implementation, and respect different user environments. Contributors remain responsible for understanding, validating and maintaining AI-assisted changes.
