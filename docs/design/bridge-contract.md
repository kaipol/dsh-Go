# 桥 HTTP 契约：错误与能力协商

桥继续使用 `/dsh-go/v1`。认证通过后，`GET /dsh-go/v1/capabilities` 返回协议主版本、桥实现版本和已实现的路由家族；`HEAD` 返回相同响应元数据而不带正文。客户端按 `v` 比较可解析的协议；`bridge` 只供诊断，不能按它推断权限或资源是否存在。

## 响应

```json
{
  "v": 1,
  "bridge": "0.4.0",
  "capabilities": [
    "inventory", "occupancy", "native-ui", "native-stream",
    "native-media", "native-files", "plugin-config", "session-deletion",
    "speech", "exec-hosts"
  ]
}
```

`bridge` 由桥的 package.json 提供，示例值不是兼容门槛。既有协议族是当前实现的固定声明；`host-terminal` 仅在桥的执行依赖与有效终端配置就绪时追加。新增名字可以被旧客户端忽略，已有名字不改变含义。缺少协议响应与 `capabilities: []` 不同：前者是旧桥或无法协商，后者明确没有宣告能力。

| 能力 | 已实现的路由家族 |
|---|---|
| `inventory` | GET/HEAD `/inventory` |
| `occupancy` | POST `/occupancy` |
| `native-ui` | `/contributions`、`/views/...`、`/invoke`、`/assets/...` |
| `native-stream` | WS `/stream`；仍需当前连接 hello/welcome 协商 |
| `native-media` | `/media/...`；仍需有效媒体 lease |
| `native-files` | `/files/{request}/upload`、`/complete`；仍需当前文件选择请求 |
| `plugin-config` | `/plugin-config`、`/plugin-config/{entryId}` |
| `session-deletion` | `/sessions/deletion`、`/sessions/delete` |
| `speech` | GET `/speech`、POST `/speech/tts` |
| `exec-hosts` | GET/HEAD `/exec-hosts`；WS `/exec-hosts/channel` 还要求本机 App 通道已启用 |
| `agent-backends` | GET/HEAD `/agent-backends`、`/agent-backends/sessions`、`/agent-backends/image`；WS `/agent-backends/channel`；正式 Remote `agentBackends/call`、`agentBackends/watch`、`agentBackends/image` |
| `host-terminal` | 桥的 `hostTerminal/*` Gateway 端点；仅当前 Host 池可用时声明，见[主机终端](#主机终端) |

能力只说明协议代码存在。删除前必须重新读取 `/sessions/deletion` 并取得 `supported: true`；媒体与文件继续检查其既有运行状态、用户同意、归属和当前代次。固定列表既不授权删除，也不表示已经启用任何插件。GET 与 HEAD 都走已有 Connection 认证和 Host/Origin 守卫，响应 `Cache-Control: no-store`；其他方法是 405 `method-not-allowed`。

## 主机终端

桥的 `hostTerminal/*` 创建由 Host 持有的终端，不创建 DSH 会话或激活 Agent。会话终端仍走引擎的 `terminal/*`，两者配额互不相干。Host 池的上限是当前 terminalController 有效配置里的 `maxTerminals`（只读），空闲回收沿用同一套 TerminalRetention 规则。

终端的屏幕、回收和 shell 解析（BrowserTerminal、TerminalRetention、resolveShell、discoverShells）在运行时从本机引擎加载：`profileContext.installAnchor` 经 `createRequire` 解析 `@deepseek-ai/dsh-api-terminal-controller/src/*`，桥里不带引擎代码（`lib/terminals/engine.js`）。这个包只以 TypeScript 发布这几个导出，Node 不对 node_modules 里的文件去类型，所以导入期间挂一个只认该包 `src/` 目录的 load 钩子，用 `stripTypeScriptTypes` 转译，导完即撤。加载失败或导出不全时不发布 Host 池，能力就是关闭的；这个判断只在 `terminals/mount.js` 一处。引擎的 subprocess 公开声明 `pty:false`（OHOS）时同样不报能力。独立 agent-host 不挂这套服务。

### 能力发现

- 直连 HTTP：`GET /dsh-go/v1/capabilities` 的 `capabilities` 数组里有字符串 `host-terminal` 才可用；它随运行状态增减，不是固定声明。
- Relay：调 unary `hostTerminal/capabilities`，得到 `{"hostTerminal":true}` 或 `{"hostTerminal":false}`。旧 Host 没放行这个端点时会得到 `METHOD_NOT_ALLOWED` / `gateway/invocation-unavailable`，按不支持处理。
- Relay 需要放行的十个端点：`hostTerminal/capabilities`、`environment`、`list`、`create`、`write`、`resize`、`rename`、`close` 是 unary；`hostTerminal/retain`、`hostTerminal/follow` 是 stream。

能力为真不保证某个目录、shell 或 PTY 一定能分配，create 时的 I/O 错误照常返回。

### 端点

所有端点都要求当前 invocation 的 peer 是未撤销的 owner，否则 `owner-required`；请求里的身份字段不算数。参数形状与对应的 `terminal/*` 相同、去掉会话参数；只有 create 包在 `request` 里。池不可用时，除 capabilities 外都返回 `terminal/unavailable`。

| 端点 | 请求 args | 成功结果 |
|---|---|---|
| `hostTerminal/capabilities` | `{}` | `{"hostTerminal":true}` |
| `hostTerminal/environment` | `{}` | `{"cwd":"/home/user","maxInputBytes":65536,"maxBufferedBytes":2097152,"maxCols":500,"maxRows":200,"scrollback":1000}` |
| `hostTerminal/list` | `{}` | info 数组，空池为 `[]` |
| `hostTerminal/create` | `{"request":{"id":"host-1","cols":80,"rows":24,"cwd":"/home/user/My Project","initialInput":"claude --resume"}}` | info |
| `hostTerminal/retain`（流） | `{"id":"host-1"}` | 首帧 `{"type":"retained"}`，之后保持到取消或终端关闭 |
| `hostTerminal/follow`（流） | `{"id":"host-1","attachmentId":"window-1"}` | snapshot，然后 output / state 帧 |
| `hostTerminal/write` | `{"id":"host-1","attachmentId":"window-1","data":"ls\r"}` | 无值；终端确认收下后才返回 |
| `hostTerminal/resize` | `{"id":"host-1","attachmentId":"window-1","cols":100,"rows":30}` | 无值；尺寸改好后才返回 |
| `hostTerminal/rename` | `{"id":"host-1","title":"构建"}` | 无值 |
| `hostTerminal/close` | `{"id":"host-1"}` | 无值；进程结束、清理完才返回 |

info：

```json
{
  "id": "host-1",
  "shell": {"path": "/bin/bash", "name": "bash", "args": []},
  "title": "bash",
  "cwd": "/home/user/My Project",
  "cols": 80, "rows": 24,
  "state": "running", "exitCode": null,
  "origin": "user", "control": "user"
}
```

`state` 是 `running`、`exited` 或 `failed`；分配到 PTY 后初始化失败的记录以 `failed` 和 `error` 字段留在 list 里，直到清理完成。

create 的参数：

- `id` 必填，`^[\w-]{1,128}$`，由客户端生成。同一个 id 的终端还在时再次 create 返回同一个终端的 info，不新开 shell，也不再投送 initialInput。已经 close 的 id 在桥的这次生命周期里不能再用（`terminal/unavailable`）。
- `cols` 2～`maxCols`、`rows` 1～`maxRows`，整数。
- `cwd` 可省略，省略时用 workingDirectory 的默认目录；相对路径以默认目录为基准。不存在或不是目录返回 `bad-request`，不分配 PTY，同一 id 之后可以再试。
- `initialInput` 可省略，只能是一行：含 `\r` 或 `\n` 返回 `bad-request`，UTF-8 超过 `maxInputBytes` 也是 `bad-request`。
- `shellPath` 可省略，须是主机 shell 列表里的一项，否则 `bad-request`。不接受自定义环境变量。

initialInput 的投送：create 在 PTY 分配好后就返回，不等预填。终端出现第一段非空输出（通常是提示符）并画到屏幕上之后，桥把 initialInput 原样写入一次，不补回车，所以它停在命令行上等用户按回车。终端一直没有输出就一直不投送，没有超时补投。一旦开始写，无论成败都不会再写第二次：重连、新的 follow、同 id 的 create 都不会重发；写失败只记日志。用户在预填之前打的字照常写入；预填开始之后的输入排在它后面。

### follow 的帧

每次 follow 先收到一帧完整 snapshot：

```json
{
  "type": "snapshot",
  "sequence": 0,
  "screen": "",
  "writable": true,
  "info": {"id": "host-1", "...": "...", "controllerId": "window-1"}
}
```

之后是：

- `{"type":"output","sequence":1,"data":"$ "}`：`sequence` 在这条流里递增，`data` 是原始终端字节（含转义序列）。
- `{"type":"state","writable":false,"info":{...}}`：控制权或进程状态变化时发出，没有 `sequence`。

`attachmentId` 由客户端生成，`^[\w:-]{1,256}$`，代表一个窗口；同一个 attachmentId 已有活动的 follow 时再开返回 `bad-request`。最新的 follow 拿到输入控制：它的 snapshot/state 里 `writable` 为 true，`info.controllerId` 等于它自己的 attachmentId；旧的 follow 收到 `writable:false` 的 state 帧（不带 controllerId），继续收输出。write/resize 必须带当前有控制权的 attachmentId。进程结束时会收到 `info.state` 为 `exited`、带 `exitCode` 的 state 帧；close 后流正常结束。

write/resize 按 attachment 依次交给终端，终端确认后 unary 才返回；确认不作为帧转发。错误：

- `terminal/control-unavailable`，`details.reason` 为 `read-only`（不是当前控制者）或 `not-running`（进程已结束）。
- `bad-request`：`data` 超过 `maxInputBytes`、尺寸越界，或这个 attachment 未确认的输入超过 `maxBufferedBytes`（此时该 follow 也会被结束）。
- `terminal/unavailable`：attachment 在确认前断开。输入可能已经执行，也可能没有；客户端不能自动重发，应重新 follow 看屏幕。

follow 断开只结束这个观察者，终端继续存在；新的 attachmentId 不会重开 shell，也不会再投送 initialInput。

### 池与回收

满额时 create 返回：

```json
{"code": "terminal/limit-reached", "message": "Host terminal limit reached", "details": {"limit": 8}}
```

在途分配和清理失败的终端都占名额，清理成功才归还。有 follow 或 retain 时不回收；都没有时按引擎的 `unattendedTimeoutMs` 和连续空闲观察回收，`0` 表示不自动回收。依赖或配置失效时撤下能力；旧池清理没成功时不会发布新的空池。

## 外部 Agent 的 Remote 通道

`AgentBackendsApi` 与 `AgentChannel` 在 HTTP 载体上走桥路由，在 Remote 载体上走下面三个 Gateway 端点。三者都只认 `ctx.invocation.peer` 为未撤销的 owner，请求里的身份字段不算数；HTTP、WebSocket 与 Remote 共用插件生命周期内的同一个 hub（`agents/remote.js`）。

| 端点 | wire args | 返回值与副作用 | Dart 分类 |
|---|---|---|---|
| `agentBackends/call` | `{request:{op,...}}` | `{ok:true,result}` 或 `{ok:false,error:{code,message}}`；open、submit、cancel、权限/问题答复及会话控制 | 一次调用；混合读写，不重放 |
| `agentBackends/watch` | `{request:{key}}` | 首项 `{op:"attached",...snapshot,capabilities}`，之后为 `events` / `closed`；只 attach 已存在会话 | 流，不重放 |
| `agentBackends/image` | `{request:{key,id}}` | `{base64}`；只读会话已登记的图片 | 只读；Host 报 `RESPONSE_TOO_LARGE` 后可经 transfer 重读 |

命令校验在 `agents/commands.js`，与 WS 共用（含 `sessions` 与 `close`；`attach` 在 call 上只返回一次快照）。create 缺省目录是主机 home，`~` / `~/...` 由主机展开。Remote 客户端的 open 只执行一次，返回 key 后开 watch，以 watch 首快照作为 `AgentAttachment`，所以 open 与订阅之间的事件也在日志里；watch 失败时会话仍在主机上，之后 attach 即可，不再 open。close 先释放本客户端对该 key 的订阅，其他观察者仍收到 `closed`。断线不重发输入、不换后端。WS 的 `install-progress` 不变；Remote 的 install 只返回最终结果。

每个 watch 未消费的缓冲上限 4MiB，超出以 `watch-overflow` 结束该观察者，会话不受影响，客户端重新 attach。图片沿用 25MiB 原始字节上限，HTTP 与 Remote 共用读取函数；Dart 端在解码前后都核对上限。

`canReachAgentBackends` 只表示本地载体会路由，不表示远端已放行。外部 `ds-harness-remote` Host 要把这三个端点加入 allowlist（watch 归为流），旧 Host 的拒绝原样上抛。

## 外部 Agent 资源设置

owner 通过 WS 命令或 Remote `agentBackends/call` 发送 `{op:'settings'}`，返回 `{idleMinutes, maxLive, phone}`。写入时可带 `idleMinutes`（0、5、10、30、60）和 / 或 `maxLive`（1–8 的整数）；省略的字段保留，非法值返回 `bad-request`，不会部分写入另一字段。设置操作不检测后端，也不起 agent。

两个数值保存在该 host 数据目录的 `session-settings.json`，串行合并部分更新并在文件替换成功后生效；保存失败返回错误且保留旧策略。`phone` 由当前宿主启动标记计算，不写入配置。没有保存值时，手机默认 10 分钟 / 2 个会话，电脑默认 30 分钟 / 4 个会话。

新开会话在容量检查前加载保存的设置；调低 `maxLive` 不直接终止已有忙会话，后续打开仍按现有容量与空闲淘汰规则处理。非零空闲阈值用于既有每 60 秒一次的回收扫描；有观察者、运行中或等待动作的会话不因此被回收。

`idleMinutes:0` 表示会话一空闲且无人观察就关闭：保存该设置、新会话发布、后端事件或输入结算、最后一个观察者离开时立即应用，不等待扫描。尚未有观察者接入的会话也算无人观察；因此初始即空闲的会话会在第一次 attach 前关闭，该次 `open` 返回 `not-live`。异步能力读取期间，以及 unary open 与 Remote watch 之间，也不保留额外宽限；已关闭时沿用 `not-live`，不会自动重新打开或重发输入。关闭开始后立即从 live 列表移除，后端和暂存资源清理完成前仍占用容量。

## 外部 Agent 会话目录缓存

WS channel 的 `{op:'sessions',backend,cwd?,cached:true}` 按后端与 cwd 读取主机内存中最近一次成功的目录。命中时立即回 `{sessions}`，当前目录能力可读时同时在后台刷新；刷新成功后，向该请求所在的通道推送 `{op:'sessions',backend,cwd,sessions}`，推送一定在该请求的旧值回包之后。未给 cwd 或空字符串都表示所有项目，推送的 cwd 为 `null`；其他 cwd 保留请求原值，不做路径归一化。各后端、各 cwd 的缓存互不混用。

未命中时等待一次现读，只返回该结果；同一范围正在进行的缓存请求共用这次读取。命中后的并发刷新也共用正在进行的读取。刷新失败保留已有成功值，不发送成功推送；较早开始的查询晚于较新的成功查询结束时，不覆盖较新成功值。缓存只在当前 hub 生命周期内保留；删除自定义后端、变更 API Key、登录成功或安装结束会使该后端目录失效，失效前尚未完成的查询不能重新填回旧目录。后台查询也纳入 hub 的关闭等待；通道关闭只解除它对刷新结果的观察，不取消其他观察者共用的查询。

ACP 重新检测期间可能暂时没有 catalog。此时 cached 请求仍回同一范围的最近成功值，但不启动刷新、不等待全局检测，也不因能力恢复自动重试；之后的新请求可以重新刷新。若该范围从未有成功值，仍沿用无 catalog 时返回空数组的既有行为，不将该空数组写成一次成功缓存；这个结果不能证明真实历史为空。

省略 `cached` 仍每次现读。HTTP GET `/agent-backends/sessions` 与 Remote `agentBackends/call` 的 `sessions` 目前也保持现读；Remote watch 仍只接受已有 live key，不提供目录缓存推送。当前 Dart 客户端继续使用现有现读入口，WS 缓存字段不表示客户端已经接入刷新通知。

#### 不启动 agent 的历史预览

`{op:'preview',backend,sessionId,cwd?,limit?}` 从磁盘读一个已保存会话最近的历史：不启动 agent，不占活会话名额，也不进计费、回合状态和实时去重。`limit` 是正整数的事件预算，省略时由后端取 200；为了从一个完整回合开头给起，返回的事件可能略多于 `limit`。

```json
{"id":7,"op":"preview","backend":"claude","sessionId":"0b1c…","cwd":"/work/app","limit":200}
{"id":7,"ok":true,"result":{"events":[{"type":"user.message","id":"u1","text":"…"}],"hasEarlier":true}}
```

- 有内容：`{events,hasEarlier}`。事件和 attach 快照里的历史同一口径，图片只带描述（`id`、宽高、类型），预览期间取不到图片本体。预览只含主线，子代理的事件不在里面。
- 确认是空历史：`{"events":[],"hasEarlier":false}`。
- 这个会话读不出来（文件不在、过大、格式不认识）：`"result":null`。和空历史是两回事，客户端此时应直接恢复会话。
- 后端没有预览（ACP、DSH）：`unsupported`。`sessionId` 缺失、`limit` 不是正整数：`bad-request`。读文件出错：`failed`。

客户端拿到真正恢复出来的历史后，整体替换预览，不做合并。

## App 执行主机通道

本机 profile 启用上游 `@deepseek-ai/dsh-client-ui-exec-host` 套件，并将桥配置 `appExecHosts` 设为 `true`，才会把 App 保存的 SSH 电脑登记进上游 `execHosts`。桥默认不开启此通道；远程 DSH 仍沿用上游 SSH config provider。App 使用 `localConnectionProvider` 的 HTTP carrier，目标必须是 loopback；不会随当前选中的远程 DSH 连接发送手机主机列表。Android 与 OHOS 由 `app/lib/app.dart` 自动订阅 `app/lib/state/exec_host_bridge_state.dart` 的通道，iOS 不自动启用。通道随前台生命周期工作：进入 hidden/paused/detached 时关闭 WS 并收尾 App 持有的 SSH 作业，回前台重新握手、同步主机清单，不重放旧命令。OHOS 既有远程连接后台服务不为该通道保活；关闭 SSH 通道不证明远端进程已经退出。

`GET /dsh-go/v1/exec-hosts` 返回 `{v:1,enabled,available,connected,hosts}`。`enabled` 是本机通道配置，`available` 表示本机通道开启且上游注册表服务存在，`connected` 表示 App 通道在线；三者都不表示某台电脑已经连通。每台主机只包含 `id,name,host,port,user,hostKeyType,hostKeyFingerprint,handle`，以及已有的 `phase,error`。执行主机句柄为 `app-ssh-<saved-id>`。原有 `execHostOption/*` 接口负责选择电脑、浏览目录和写入会话工作目录，不增加另一套业务 RPC。

WS `/dsh-go/v1/exec-hosts/channel` 同时要求 Host owner 与 loopback TCP 来源，沿用当前 carrier 认证，不接受 query token。owner 被撤销、桥卸载或通道换代时关闭旧连接。服务器首先发送 `{v:1,type:"ready"}`；App 随后以 `{v:1,type:"hosts",hosts:[...]}` 发送上述七个保存字段，不发送密码、私钥、口令或 attach token。缺少已确认指纹的主机可出现在列表里，但连接前必须回到 App 确认；握手指纹改变时拒绝连接，不自动接受新指纹。

| 消息 | 方向 | 字段与语义 |
|---|---|---|
| `open` / `opened` | 桥→App / App→桥 | `id,hostId,command` / `id`；一个 id 对应一条 SSH exec 通道 |
| `stdin` / `stdout` / `stderr` | stdin 桥→App，其余反向 | `id,seq,data`；data 为 base64，每帧最多 32 KiB 原始字节，各流 seq 从 0 递增 |
| `ack` | 接收方→发送方 | `id,stream,seq`；每流只有一帧未确认，数据进入受背压约束的消费管道后确认 |
| `eof` / `cancel` | 桥→App | `id`；排空已接收输入后关闭 stdin / 取消当前通道，不重放命令 |
| `exit` | App→桥 | `id,code,signal`；stdout、stderr 排空及 SSH session 完成后报告；未知退出码为 null |
| `error` | App→桥 | `id,code,message`；只返回稳定代码与中性文字，不传原始凭据异常 |
| `status` | 桥→App | `hostId,phase,error?`；区分 connecting 与 preparing；SSH exec 打开不等于 daemon 已 ready |

stdin 的 ACK 允许早于整帧发完；发送方逐帧等待 ACK，使 SSH 上传与待处理输入保持有界。ACK 不表示远端进程已经读取。SSH EOF 在排空所有输入后发送，不消耗数据窗口额度。App 报告 SSH 原始退出信号名，桥在官方 subprocess 接缝将标准信号统一成 Node 的 `SIGTERM` 等名字，未知扩展信号保留为 null。

保存地址、用户、端口、指纹变化或删除主机时回收旧通道；断线、应用进入后台及 owner 撤销同样回收。重连只同步主机列表，不重放 open。取消只承诺回收 App 管理的 SSH 通道；不承诺远端自行脱离的后代进程终止。没有收到可观察的结束结果时调用失败，不能伪造 exit 0。上游 SSH provider 的受管 Node、daemon、协议与 hash 校验继续使用官方实现；桥只在该 provider 的公开 subprocess 服务作用域内提供 App 字节传输。

单纯修改显示名不取消正在运行的命令。rc.1 的注册表没有公开的原位改名接口，已有注册的名称在下次 App 通道或注册表服务重挂时刷新；保存列表仍立即使用新名称。更新密码或私钥沿用 App 既有 SSH 语义：下一次认证读取新凭据，已认证连接不因全局账号或模型设置变更而中断。

传输错误码为 `EXEC_HOST_APP_OFFLINE`、`EXEC_HOST_SSH_CONNECT_FAILED`、`EXEC_HOST_SSH_AUTH_FAILED`、`EXEC_HOST_SSH_HOST_KEY_UNTRUSTED`、`EXEC_HOST_SSH_HOST_KEY_CHANGED`、`EXEC_HOST_SSH_CHANNEL_CLOSED`、`EXEC_HOST_SSH_HOST_REMOVED`。上游引导阶段保留自己的错误码。App 的 `execHostBridgeStatusProvider` 按 saved SSH id 提供阶段；最终选择或浏览是否成功仍以上游 RPC 结果为准。

## 错误形状


客户端先读嵌套 `error`，再兼容旧平铺 `{code,message}`。文本或 HTML 仍映射到 `dsh-go/http-<status>`，不直接把 HTML 当作显示消息。

通用认证拒绝保留原传输形状。桥自身 HTTP 和 stream upgrade 只接受 Host owner；新宿主沿用 WebServer 传入的已认证 Peer。使用公开 `connection.admit()` 且已移除旧 `requestRejection()` 的宿主由 WebServer 执行路由认证，inventory 的 `routeGuardMode` 为 `native`；旧宿主继续使用补丁或桥的路由守卫。`routeGuard` 仍由无凭据探针测量。上游 webserver 可在桥之前拒绝，`zzzz-plugin-config-readability.diff` 仍可回答旧平铺的 `host-unavailable` 503；桥自身的 unavailable 响应为嵌套形式。不能把“业务错误统一”解读为反向代理或上游守卫的每个响应都必定具有 `error`。

## 客户端入口与 404

`DshGoApi.readDshGoBridgeCapabilities()` 返回 `DshGoBridgeCapabilities?`。只有无机器码或 `route-not-found` 的 404 返回 null（旧桥/未协商）。非 404、其他机器码、错误 JSON/字段、未知协议主版本都抛出，不缓存成“不支持”。未知整数主版本产生 `dsh-go/unsupported-version`；缺少或不合法的 `v` 是协议错误。未知能力名允许保留，调用方只识别自己使用的名字。

`readDshGoContributions` 的成功 200 校验显式 `v:1`；`previous` 应来自同一桥、同一组 caps 的先前成功读取，304 直接返回该对象，不重复检查已经解析过的主版本。成功不先发能力查询，桥实现版本较高或较低也不改变 v1 的解析。

| contributions 结果 | 行为 |
|---|---|
| 200，`v:1` | 正常返回，无额外协商 |
| 304，已有先前成功读取的 previous | 返回同一 previous 对象，无额外协商 |
| 404，嵌套或平铺的资源码 | 原码抛出，无额外协商 |
| 404，`route-not-found` | 返回 null，无额外协商 |
| 404，无码；能力响应 v1 包含 native-ui | 抛原 HTTP 404，不隐藏实现不一致 |
| 404，无码；能力响应 v1 不含 native-ui | 返回 null，明确未宣告 |
| 404，无码；协商端点也无路由 | 返回 null，保持旧桥降级，含义仍是未协商 |
| 协商中 401/403/5xx、其他结构化404、网络异常、未知主版本 | 实际错误向上传播 |

`ClientInventoryApi.readBridgeInventory()` 对 404 使用同样的顺序，检查的能力名为 `inventory`：先读嵌套错误，再兼容平铺错误；资源码抛为 `client-inventory/<code>`，保留消息、path 和 status；`route-not-found` 直接返回 null；只有无码404才调用上述协商入口。协商明确有 inventory 时抛 `client-inventory/http-404`，无此能力或旧桥未协商时才返回 null。协商自身的错误保持 `dsh-go/...` 或协议/传输异常，不改写成 inventory 不支持。

inventory 成功仍只发一个请求，成功模型保持原有读取方式；其非404 HTTP错误仍是 `client-inventory/http-<status>`。`readClientInventory()` 是尽力聚合接口，boot 与 bridge 这两个可选部分失败时仍降低 tier；它没有把失败保存成“桥不支持”。需要区分资源错误的调用方使用 `readBridgeInventory()`。

占位表的 `bootRev` 是上报页面的 graph，`currentRev` 是桥读取 inventory 时的 graph。合法的插件变更或仍打开的旧页面可以使两者不同；桥保留旧表，同时返回 `occupancy.stale: true`。Dart 的 `BridgeInventory.occupancyStale` 保留该信号；聚合时即使独立的 `GET /` 失败、尚未完成或取得的仍是旧 graph，也不能把它改判为新鲜表。`stale: false` 不覆盖客户端已有的缺表、缺 `bootRev` 或与页面版本不同的判断；旧桥缺省该字段时沿用这些旧判据。该标记只描述这次桥响应的快照，不保证两次 HTTP 读取原子一致，也不增加协商或重试请求。

每次需要探测时重新读取，没有进程级缓存或第二套连接状态机。`timeout` 是每个 HTTP 请求的超时，不是整个方法的共享预算；无码404时最多再做一次能力请求，网络等待最坏接近两倍 `timeout`（默认约16秒）。成功、资源错误与明确路由缺失不增加请求。显式 `route-not-found` 是当前请求的直接路由缺失证据，当前 API 不接收调用方缓存的协商对象。持有其他代次声明的调用方不应据旧声明覆盖当前结果。

## 新旧双向兼容

| 组合 | 行为 |
|---|---|
| 支持嵌套和平铺错误的旧客户端 + 新桥 | 成功体与既有路由保持兼容；新增协商端点不影响旧调用 |
| 新客户端 + 未实现协商端点的 v1 桥 | contributions 的 v1 成功照常；协商端点旧404返回 null；旧平铺错误仍可读取 |
| 新 App + 新桥 | v决定可解析性，列表决定实现是否宣告；资源404不再泛化成旧桥 |
| 新 App + 无桥 Host | 业务端点与协商端点均旧式404时仍可降级；认证/服务器错误不会误报无桥 |
| 新 App + 未支持的主版本 | 抛 `dsh-go/unsupported-version`，不套用v1默认值 |
| 非 HTTP carrier | 原生 API 沿用 `dsh-go/unsupported`，inventory 沿用 `client-inventory/unsupported`；不创建旁路连接 |

contributions 的 HTTP 成功体必须显式携带 `v`；缺少或不合法的值是协议错误。`DshGoContributions.fromJson` 是宽松模型读取器，缺省值不改变 HTTP 合同。plugin-config 客户端先读嵌套 `error`，再兼容平铺字段；服务端无需重复输出平铺别名。

## 缓存与契约验证

协商入口不缓存结果。调用方若缓存协商对象，必须按当前 Host/mux generation 管理失效；不得永久缓存 null，也不得把旧代次的声明用于新连接。

`bridge-http-errors.test.mjs` 使用 loopback HTTP 与模拟 Cordis/Connection，验证能力列表、GET/HEAD 元数据一致、HEAD 无正文、动态权限接口独立以及401/403/503入口。`route-guard.mjs`、`native-bridge.mjs` 覆盖实际 Host 路由契约。Dart fake Host 覆盖旧桥、空能力列表、未知能力、资源404、协商失败、主版本检查和成功读取的请求次数。

## 外部 Agent 清单与指令文件

三个 owner 通道操作都使用 live 会话的 `key`：

| op | 参数 | result |
|---|---|---|
| `inventory` | `{key}` | `{mcpServers,skills,subagents,instructionFiles}` |
| `instruction-file` | `{key,path}` | `{path,text}` |
| `instruction-file-save` | `{key,path,text}` | `{path}` |

`mcpServers` 为 `[{name,status,toolCount?,scope}]`，status 为 `connected|failed|pending|needs-auth|disabled`，scope 为 `project|user|local|null`；`skills` 为 `[{name,description,scope}]`；`subagents` 为 `[{name,description}]`；`instructionFiles` 为 `[{path,scope:'project'|'user',exists}]`。主机原样转发 dsh-TUI 给出的清单，不从事件或文件名猜测内容。

Hub 调用 bundled dsh-TUI 导出的 `inventory(session)`，只接受当前 live 会话，已关闭的 key 返回 `not-live`。Claude 列实时 MCP 状态、当前 query 的技能/子代理名称和 `CLAUDE.md`（项目、存在时的 `.claude/CLAUDE.md`、配置目录）；Codex 列该 thread 的 MCP、技能和 `AGENTS.md`（会话目录、Codex home），子代理为空；ACP（含 agy）只列启动时传入的 MCP（`pending`、无工具数），其余为空。

最近一次清单按主机**成功完成并发布**的顺序确定，每次完整替换该 live 实例的路径名单。失败保留上次成功名单，成功的空名单撤销全部路径；并行调用按完成顺序更新。关闭后同 key 重开是新实例，旧查询的晚结果以 `not-live` 失败。同一 live 的重连、detach、resume 去重保留名单。

读写只接受名单里逐字列出的 path，未取得清单或未列出的路径报 `bad-request`，不自动查询清单；同一文件的其他写法不会互相授权。`exists` 是清单的观察值，不决定是否允许新建。

文件按 UTF-8 读写，空正文与空白原样保留。缺文件读取作为 I/O 失败返回，不能冒充空文档。save 在已有父目录创建本次临时文件，写完后 rename；父目录不存在则失败，不建目录。许可检查与文件操作在同一同步执行段，关闭或清单更新不能插入检查与提交之间。I/O 失败沿既有 command 回执返回 `failed`，不改变名单。正文沿通道消息预算校验，超过通道大小的文件不因此获得额外传输能力。

## 外部 Agent 交接包

owner 在 `/dsh-go/v1/agent-backends/channel` 发送 `{id,op:"handoff",key}`，成功仍使用 `{id,ok:true,result}`。这是只读操作：从该 live session **当前保留**的事件日志提取结构化事实，不读取主机文件、私人记忆或其他会话，不调用模型，不自动新建目标会话，不自动 submit。调用方应展示包、让用户确认后，自行将确认内容作为目标后端新会话的首条输入。sessionId 不跨后端恢复。

结果固定为 `v:1`、`scope:"retained-session-log"`，`source` 含 `key,backendId,sessionId,eventCount`，以及下表中的数组字段；缺失信息保持空数组。日志可能已经压缩或裁剪，scope 不承诺完整历史。每条事实的 `source` 含保留日志从 0 开始的 `eventIndex`、事件 `type`、存在时的 `seq`；数组内条目再带 `itemIndex`。该索引仅定位本次保留快照，不是永久历史编号。

| 字段 | 提取依据与界限 |
|---|---|
| `goals` | 最新有效 `goal.change.goal` 的 `id,objective,phase,blockedReason?`。`clear` 清除，`round` 不替换目标。不会把用户普通文字猜成目标。 |
| `completed` / `todo` | 最新 `todo.write` 完整快照，保留 `kind:"todo-status",text,status`；completed 状态进前者，其余进后者。这是后端报告的计划状态，不是验证通过。 |
| `decisions` / `constraints` / `userLimits` | 当前中立合同没有一般语义的对应字段，均为空。权限结果、自然语言和工具名不会自动变成目标后端的决策或授权。 |
| `files` | 非 error 的结果 presentation：read.path、files 的明确交付、search 的结果路径、diff 的路径与移动目标。保留类型和出处，路径按报告值复制，不检查文件当前存在或内容。 |
| `changes` | 非 error 的 `tool.result.presentation.card:"diff"`。只复制合同内的 diff 字段；`oldText:null` 保持未知，不解释成空文件。调用阶段的拟议 diff、失败结果都不构成已报告改动。 |
| `verifications` | `kind:"terminal-result"`，保留真实 `exitCode,signal,isError,output`，未知值为 null。只报告进程结算；exitCode 0 不自动等于测试通过。标题与 cwd 可来自精确匹配的前置 terminal call，并以 `callSource` 指出来源。 |
| `userMessages` | 仅 `user.message.source:"user"` 的 text 原文及出处，作为待确认的用户陈述。不会把“测试通过”等用户文字变为验证事实。 |

tool call/result 只按同一 parentCallId、turn、step 和 callId 关联；若调用已不在保留日志内，不补猜标题或 cwd。`session.reset` 清除当前 goal/todo 状态和待关联调用；此前已记录的用户陈述、文件与结算结果仍以各自出处保留，不能据此推断重置后的文件现状。每个数组按原日志与条目顺序输出，不添加当前时间或随机数，不作生成式归纳；同一来源标识和同一日志序列产生相同输出。

injected、system.prompt、compaction 文本、任意 custom/native 数据和未结算流片段不进入包。即使包中包含命令输出或用户原话，它们也只是待确认的源材料；包本身不授予目标后端执行权限。

成功回执按现有通道 **4 MiB UTF-8** 消息上限检查，包括 id 与信封；超限返回 `handoff-too-large`，不暗中截断、不换协议、不发送到其他后端。key 不属于 live session 返回既有 `not-live`。本协议只交付结构化包，不声称客户端的确认界面已实现。

## 自定义 ACP 后端

owner 在 Agent channel 使用以下操作，回执仍为 `{id,ok,result|error}`：

| op | 输入 | result |
|---|---|---|
| `custom-agents` | 无 | `{agents:[{id,label,command,args}]}` |
| `custom-agent-add` | `agent:{label,command,args:string[]}` | `{id,label,command,args}` |
| `custom-agent-remove` | `backend:<自定义后端id>` | `{}` |

id 由主机分配为 `acp:custom-<uuid>`，重启后不变，不能用此接口改写预设。label、command 不可为空，字符串不得含 NUL；参数数组原样交给 ACP 工厂，桥不拼 shell 命令。只存这三个字段，env、凭据、MCP 设置不经此接口。

注册仅保存配置；`custom-agents` 仅读配置。常规后端列表会像预设一样探测命令，并给自定义行带 `custom:true`。检测和新建会话仍执行主机上的外部程序；没有自动提交、协议切换或输入重试。App 编辑界面由调用方实现。

配置保存在 Agent 数据目录的 `custom-acp.json`，中枢串行读写，写临时文件后替换；文件损坏报 `custom-agents-invalid`，不会被空列表覆盖。外部手工编辑在重启后生效。

删除只撤销注册，已运行会话仍可按原 key attach，或以原 sessionId resume 到同一个活进程；不会关闭进程、删除历史或重发输入。之后新建该后端进程报 `unknown-backend`；要结束原会话仍显式使用 `close`。删除不存在或预设 id 报 `unknown-custom-agent`。
