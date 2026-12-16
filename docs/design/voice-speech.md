# Android 回复朗读

`app/lib/speech/read_aloud.dart` 让同一时刻只有一条回复在朗读。再次点朗读、发送新消息或离开对话都会停止播放。`app/lib/speech/speech_out.dart` 负责文本分片与播放。

- 在 `app/lib/ui/speech/speech_voice_page.dart` 选择 DeepSeek、系统朗读、预设、OpenAI 兼容或自定义服务。来源和音色由 `app/lib/speech/speech_voice_source.dart` 定义。使用网络服务会把需要合成的文字发送到所选服务。
- `app/lib/speech/deepseek_speech.dart` 根据可用的账号和配置选择直连或 `POST /dsh-go/v1/speech`。通过主机账号合成时，凭据保留在主机。Bridge 入口为 `runtime/bridge/dsh-go-bridge/lib/speech.js`。
- Android 的 `dsh/speech` 通道负责 PCM 播放，`dsh/speech_voice` 负责系统朗读和音频片段。原生代码位于 `app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/speech/`。播放无需麦克风权限。

## 验证

```bash
(cd app && flutter test test/speech/)
node --test runtime/tests/*speech*.test.mjs
```

真机上分别检查系统朗读、网络合成、切换对话中止和播放错误提示。
