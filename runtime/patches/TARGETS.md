# DSH 运行时补丁

Android 是唯一补丁目标。所有 `.diff` 都放在本目录顶层，在 `series` 中各列一次。补丁器严格按 `series` 的顺序应用，记录时将该顺序写入 `pins.json` 的 `targetSets.android`。

`pins.json` 按 DSH 版本记录每个文件修改前后的 SHA256。多个补丁修改同一文件时，前一项的输出摘要必须等于后一项的输入摘要。补丁器在写入前检查整条链，允许从已知中间状态继续，也可重复应用。JSONL 包的删除接缝与 `runtime/session-deletion/core.mjs` 一起安装，模块内容进入构建指纹。

用 `python3 -I runtime/lib/rtbuild.py patch-dsh --prefix <prefix> --dsh-version 0.3.0-rc.1 --target android` 应用补丁。`--out` 输出已应用的补丁名，`--target-report` 输出选择结果和输入指纹。核对上游原文件与补丁后，在未打补丁的完整 npm 前缀上追加 `--record`，按完整应用顺序重新记录摘要。
