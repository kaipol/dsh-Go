package io.github.ccch1mneyyy.dsh_app.phone

/**
 * Root-shell command catalogue. The catalogue is deliberately independent from PhoneCore so its
 * revision and settings can change without changing the MCP tool schema.
 */
object ShellCommands {
    const val REVISION = 2

    val groupCatalog: List<Map<String, String>> = listOf(
        linkedMapOf("id" to "read", "title" to "只读命令", "desc" to "只看不改：读文件、看进程和系统状态"),
        linkedMapOf("id" to "file", "title" to "文件操作", "desc" to "复制、移动、删除；只能碰 Download、tmp、App 私有目录"),
        linkedMapOf("id" to "system", "title" to "系统操作", "desc" to "安卓层面的开关：启动应用、模拟输入、改设置"),
        linkedMapOf("id" to "network", "title" to "网络", "desc" to "联网请求、测速、查 DNS"),
        linkedMapOf("id" to "packages", "title" to "包管理", "desc" to "apt / pip / npm / git；需要联网下载"),
        linkedMapOf("id" to "script", "title" to "脚本执行", "desc" to "把整段脚本交给解释器；内容不受命令白名单约束"),
    )

    data class Command(val name: String, val group: String, val description: String) {
        val program: String get() = name
        val writes: Boolean get() = name in ShellCommands.writeCommands
        val packageAction: PackageAction? get() = when (name) {
            "pm", "cmd" -> PackageAction.READ_OR_CHANGE
            else -> null
        }

        fun toMap(safeAllowed: Boolean, fullAllowed: Boolean) = linkedMapOf<String, Any?>(
            "id" to name, "name" to name, "program" to program, "group" to group, "description" to description, "desc" to description,
            "safe" to safe, "safeAllowed" to safeAllowed, "fullAllowed" to fullAllowed,
        )

        val id: String get() = name
        val safe: Boolean get() = group !in ShellCommands.safeLockedGroups
        val fullDefault: Boolean get() = group != "packages"
    }

    enum class PackageAction { READ_OR_CHANGE }

    private fun c(name: String, group: String, desc: String) = Command(name, group, desc)

    val commands: List<Command> = listOf(
        c("cd", "read", "切当前目录（只在同一条命令里有效）"),
        c("pwd", "read", "打印当前目录"), c("echo", "read", "打印一段文字"),
        c("ls", "read", "列出目录内容"), c("cat", "read", "输出文件内容"),
        c("head", "read", "看文件开头几行"), c("tail", "read", "看文件结尾几行"),
        c("grep", "read", "在文件或输出里搜文字"), c("wc", "read", "数行数、字数"),
        c("sort", "system", "排序（带 -o 会写文件）"), c("uniq", "read", "去重"),
        c("cut", "read", "按列截取"), c("find", "read", "按名字或时间找文件"),
        c("stat", "read", "看文件大小、权限、时间"), c("file", "read", "判断文件类型"),
        c("du", "read", "看目录占用空间"), c("df", "read", "看分区剩余空间"),
        c("free", "read", "看内存占用"), c("ps", "read", "看正在运行的进程"),
        c("top", "read", "看 CPU 占用"), c("uptime", "read", "看开机时间和负载"),
        c("id", "read", "看当前用户和权限"), c("whoami", "read", "看当前用户名"),
        c("getprop", "read", "读 Android 系统属性"), c("dumpsys", "read", "读系统服务状态"),
        c("logcat", "system", "读系统日志（带 -f 会写文件）"),
        c("screencap", "read", "截屏存成图片"), c("date", "system", "看时间（带 -s 会改时间）"),
        c("printf", "read", "格式化输出文字"), c("env", "read", "看环境变量"),
        c("uname", "read", "看内核版本"), c("nproc", "read", "看 CPU 核数"),
        c("which", "read", "查命令路径"), c("basename", "read", "取路径文件名"),
        c("dirname", "read", "取路径目录名"), c("realpath", "read", "解析绝对路径"),
        c("tr", "read", "替换或删除字符"),
        c("cp", "file", "复制文件"), c("mv", "file", "移动或改名"),
        c("rm", "file", "删除文件"), c("mkdir", "file", "新建目录"),
        c("rmdir", "file", "删除空目录"), c("touch", "file", "新建空文件或改时间"),
        c("chmod", "file", "改文件权限"), c("chown", "file", "改文件属主"),
        c("ln", "file", "创建链接"), c("tee", "file", "把输出写进文件"),
        c("truncate", "file", "截断或撑大文件"), c("sed", "file", "按规则替换文件内容"),
        c("awk", "file", "按列处理文本"),
        c("am", "system", "启动应用或发广播"), c("pm", "packages", "安装、卸载或查询应用"),
        c("input", "system", "模拟点屏和输入"), c("cmd", "system", "调用 Android 系统服务"),
        c("settings", "system", "读取或修改系统设置"), c("svc", "system", "开关 WiFi、数据等"),
        c("wm", "system", "修改显示尺寸或密度"),
        c("curl", "network", "发送 HTTP 请求"), c("ping", "network", "测试网络"),
        c("nslookup", "network", "查询 DNS"), c("netstat", "network", "查看网络连接"),
        c("apt", "packages", "安装系统软件包"), c("apt-get", "packages", "安装系统软件包"),
        c("pip", "packages", "安装 Python 包"), c("pip3", "packages", "安装 Python 3 包"),
        c("npm", "packages", "安装 Node 包"), c("pnpm", "packages", "安装 Node 包"),
        c("git", "packages", "拉取或提交代码"),
        c("sh", "script", "运行 shell 脚本"), c("bash", "script", "运行 bash 脚本"),
        c("zsh", "script", "运行 zsh 脚本"), c("python", "script", "运行 Python 代码"),
        c("python3", "script", "运行 Python 3 代码"), c("node", "script", "运行 JavaScript"),
        c("eval", "script", "把字符串当命令运行"), c("exec", "script", "替换当前进程"),
        c("xargs", "script", "把输入拼成命令"), c("source", "script", "加载脚本"), c(".", "script", "加载脚本"),
        c("command", "system", "查找或运行命令"), c("nohup", "script", "后台包装器"),
        c("time", "system", "计时包装器"), c("nice", "system", "优先级包装器"),
        c("setsid", "system", "会话包装器"), c("stdbuf", "system", "缓冲包装器"),
    )

    val groupIds: List<String> = groupCatalog.map { it.getValue("id") }
    val safeLockedGroups = setOf("packages", "script")
    val ids: Set<String> = commands.mapTo(linkedSetOf(), Command::name)
    private val safeOff = setOf(
        "rm", "rmdir", "chmod", "chown", "truncate", "ln", "mv", "am", "pm", "input", "settings", "svc", "wm", "curl",
        "cmd", "env", "sort", "logcat", "date", "command", "nohup", "time", "nice", "setsid", "stdbuf",
    )
    val safeDefaults: Set<String> = commands.filter { it.group !in safeLockedGroups && it.name !in safeOff }
        .mapTo(linkedSetOf(), Command::name)
    val fullDefaults: Set<String> = commands.filter { it.group != "packages" }
        .mapTo(linkedSetOf(), Command::name)
    internal val writeCommands = setOf("rm", "mv", "cp", "mkdir", "rmdir", "touch", "chmod", "chown", "ln", "tee", "truncate")
    private val byId = commands.associateBy(Command::name)

    fun command(id: String): Command? = byId[id]
    fun historyCommandId(command: String): String =
        ShellGuard.parse(command)?.program?.takeIf { it in ids && it !in setOf("env", "command", "nohup", "time", "nice", "setsid", "stdbuf") }
            ?: RootShellHistoryStore.CUSTOM_COMMAND
    fun commandsFor(program: String): List<Command> = commands.filter { it.program == program }
    fun groupOf(name: String): String? = byId[name]?.group
    fun groupTitle(id: String): String = groupCatalog.firstOrNull { it["id"] == id }?.get("title") ?: id
    fun safeAllows(safe: Set<String>, program: String): Boolean =
        program in safe && groupOf(program) !in safeLockedGroups && command(program)?.safe == true
    fun catalog(safeAllowed: Set<String>, fullAllowed: Set<String>): List<Map<String, Any?>> =
        commands.map { it.toMap(it.name in safeAllowed, it.name in fullAllowed) }

    fun migrate(revision: Int, safe: Set<String>?, full: Set<String>?, sdcard: Boolean): ShellCommandPolicy =
        if (revision != REVISION || safe == null || full == null) ShellCommandPolicy(safeDefaults, fullDefaults, sdcard)
        else ShellCommandPolicy(safe.intersect(ids), full.intersect(ids), sdcard)
}

data class ShellCommandPolicy(
    val safeAllowed: Set<String> = ShellCommands.safeDefaults,
    val fullAllowed: Set<String> = ShellCommands.fullDefaults,
    val sdcardAccessEnabled: Boolean = false,
) {
    fun toMap() = linkedMapOf<String, Any?>(
        "catalogRevision" to ShellCommands.REVISION,
        "safeCommands" to safeAllowed.sorted(), "fullCommands" to fullAllowed.sorted(),
        "sdcardAccessEnabled" to sdcardAccessEnabled, "sdcardAllowed" to sdcardAccessEnabled,
    )

    companion object {
        val DEFAULT = ShellCommandPolicy()
        fun valid(safe: Set<String>, full: Set<String>): Boolean =
            safe.all { it in ShellCommands.ids && ShellCommands.groupOf(it) !in ShellCommands.safeLockedGroups } &&
                full.all { it in ShellCommands.ids }
    }
}

data class ShellPackageInfo(val installed: Boolean, val systemApp: Boolean, val sensitive: Boolean = false)
