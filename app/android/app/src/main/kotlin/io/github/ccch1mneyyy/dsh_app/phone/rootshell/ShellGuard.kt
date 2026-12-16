package io.github.ccch1mneyyy.dsh_app.phone

import java.nio.file.Paths

/**
 * Static Root-shell policy adapted from the fork's ShellGuard contract. This is not a filesystem
 * sandbox: canonical symlink targets are not resolved by this check.
 */
object ShellGuard {
    val LOCKED = setOf(
        "dd", "mkfs", "mke2fs", "mkntfs", "mkdosfs", "fdisk", "parted", "sgdisk", "gdisk", "cfdisk", "sfdisk",
        "fastboot", "setenforce", "insmod", "rmmod", "modprobe", "wipe", "wipefs", "blkdiscard", "chroot",
        "pivot_root", "flash_erase", "flash_image", "erase_image", "reboot", "shutdown", "poweroff", "halt",
    )
    private val scripts = setOf("sh", "bash", "zsh", "dash", "ash", "python", "python3", "perl", "ruby", "node", "deno", "eval", "exec", "xargs", "source", ".")
    private val wrappers = setOf("env", "command", "nohup", "time", "nice", "setsid", "stdbuf")
    private val photoRead = setOf("ls", "cat", "head", "tail", "grep", "find", "file", "stat", "du", "wc", "cut", "tr", "uniq")
    private val writeCommands = setOf("rm", "mv", "cp", "mkdir", "rmdir", "touch", "chmod", "chown", "ln", "tee", "truncate")
    private val appPrivateRoots = listOf("/data/user/0/io.github.ccch1mneyyy.dsh_app/", "/data/data/io.github.ccch1mneyyy.dsh_app/")
    private val safeRoots = listOf("/dev/null", "/sdcard/Download/", "/storage/emulated/0/Download/", "/data/local/tmp/") + appPrivateRoots
    private val sdcardRoots = listOf("/sdcard/", "/storage/emulated/0/")
    private val forbiddenRoots = listOf(
        "/system/", "/vendor/", "/product/", "/apex/", "/odm/", "/data/adb/", "/data/system/",
        "/data/misc/", "/data/app/", "/data/vendor/", "/proc/", "/sys/", "/metadata/",
    )
    private val photoRoots = listOf(
        "/sdcard/DCIM/", "/storage/emulated/0/DCIM/", "/sdcard/Pictures/", "/storage/emulated/0/Pictures/",
        "/sdcard/Movies/", "/storage/emulated/0/Movies/", "/sdcard/Android/media/", "/storage/emulated/0/Android/media/",
    )
    private val sensitiveApps = setOf(
        "cmb.pb", "cn.com.cmbc.newmbank", "cn.com.shbank.mper", "cn.com.spdb.mobilebank.per", "com.android.bankabc",
        "com.bankcomm.Bankcomm", "com.bankofbeijing.mobilebanking", "com.cebbank.mobile.cemb", "com.cgbchina.xpt",
        "com.chinamworld.bocmbci", "com.chinamworld.main", "com.cib.cibmb", "com.ecitic.bank.mobile",
        "com.hxb.mobile.client", "com.icbc", "com.pingan.paces.ccms", "com.pingan.paces.hk", "com.psbc.youenterprise",
        "com.sxnx.mbank.android", "com.yitong.mbank.psbc", "cn.gov.pbc.dcep", "com.chinatelecom.bestpayclient",
        "com.chinaums.onlineservice", "com.eg.android.AlipayGphone", "com.jd.jrapp", "com.mipay.wallet",
        "com.paic.zhifu.wallet.activity", "com.tencent.soter.soterserver", "com.unionpay", "com.wj.wallet", "org.ifaa.aidl.manager",
        "com.cpic.sxbxxe", "com.eastmoney.android.berlin", "com.eastmoney.android.fund", "com.ez08.compass",
        "com.hexin.plat.android", "com.hundsun.winner.pazq", "com.licaimofang.app", "com.nanfangjijin.app",
        "com.niuguwang.stock", "com.tencent.fortuneplat", "com.zhongan.insurance", "com.zxscnew",
        "com.dianping.v1", "com.jingdong.app.mall", "com.sankuai.meituan", "com.sankuai.meituan.takeoutnew",
        "com.ss.android.ugc.livelite", "com.taobao.idlefish", "com.taobao.taobao", "com.xunmeng.pinduoduo", "me.ele", "me.ele.napos",
        "com.alibaba.android.rimet", "com.baidu.tieba", "com.duowan.kiwi", "com.hpbr.bosszhipin", "com.kuaishou.nebula",
        "com.sina.weibo", "com.smile.gifmaker", "com.ss.android.ugc.aweme", "com.tencent.mm", "com.tencent.mobileqq",
        "com.tencent.wework", "com.xingin.xhs", "tv.danmaku.bili", "com.ai.obc.cbn.app", "com.ct.client",
        "com.greenpoint.android.mc10086.activity", "com.sinovatech.unicom.ui", "cn.gov.tax.its", "cn.hsa.app", "com.ctid.open",
        "com.fangjiehz.dzsfzgl", "com.meinibuxing.dzsfzgj", "com.service.android.gov.cn", "com.tmri.app.main",
        "com.wondersgroup.ybtproduct", "com.ywsocial.sbdz", "cc.oasis.minor1", "com.fido.asm", "com.ingeek.fawcar.digitalkey",
        "com.miui.password", "com.oray.pgymanager", "com.snda.wifilocating", "com.wapi.wapicertmanage", "com.wicarlink.digitalcarkey",
        "com.xcbf.xg", "com.xianshe.secret", "org.ikuuu.vpn", "com.ihaozhuo.youjiankang", "com.pa.health",
    )
    private val packageName = Regex("^[A-Za-z][A-Za-z0-9_]*(?:\\.[A-Za-z][A-Za-z0-9_]*)+$")
    private val pathPattern = Regex("(?:^|[\\s>'\"=(])(/[^\\s'\"`()|;&<>]+)")
    private val separator = Regex("(?:\\|\\||&&|;|\\|(?!\\|)|\\r?\\n)")

    fun isSensitivePackage(packageName: String): Boolean = packageName in sensitiveApps

    data class Parsed(val program: String, val args: List<String>, val effective: String)
    data class Verdict(val errorCode: String, val needsConfirmation: Boolean = false)

    fun verdict(command: String, mode: RootShellMode, policy: ShellCommandPolicy,
                packageInfo: (String) -> ShellPackageInfo?): Verdict? {
        if (lockedCommand(command)) return Verdict("hardDenied")
        if (hasPathTraversal(command)) return Verdict("pathDenied")
        if (mode == RootShellMode.ORIGINAL) return Verdict("originalMode")
        val segments = splitShell(command)
        if (segments.isEmpty()) return Verdict("invalidCommand")
        if (mode == RootShellMode.FULL) {
            for (raw in segments) {
                val parsed = parse(unquote(raw).substringBefore('>').trimEnd(), allowExpansions = true) ?: return Verdict("invalidCommand")
                fullCommandVerdict(parsed, policy, packageInfo, 0)?.let { return it }
            }
            return null
        }
        if (command.any { it == '$' || it == '`' }) return Verdict("unsafeExpansion")
        for (raw in segments) {
            val effective = unquote(raw)
            if (effective.any { it == '$' || it == '`' } || hasDotDot(effective)) return Verdict("pathDenied")
            val parsed = parse(effective.substringBefore('>').trimEnd()) ?: return Verdict("invalidCommand")
            val spec = ShellCommands.command(parsed.program) ?: return Verdict("commandDenied")
            if (!ShellCommands.safeAllows(policy.safeAllowed, parsed.program) || parsed.program in scripts) return Verdict("commandDenied")
            validateArguments(parsed)?.let { return it }
            val executablePath = effective.trim().split(Regex("\\s+"), limit = 2).firstOrNull()?.trim('\'', '"')
            val paths = pathArgs(effective).filterNot { it == executablePath }
            if (parsed.program == "cd") {
                val target = paths.firstOrNull()?.let(::normalize) ?: return Verdict("pathDenied")
                if (!inSafeRoot(target, policy.sdcardAccessEnabled, packageInfo) || isPhoto(target)) return Verdict("pathDenied")
            }
            if (parsed.program in wrappers) {
                val inner = unwrap(parsed) ?: return Verdict("commandDenied")
                verdict(inner, mode, policy, packageInfo)?.let { return it }
            }

            val packageResult = packageTarget(parsed)?.let { pkg ->
                if (!packageName.matches(pkg)) return Verdict("invalidPackage")
                val info = packageInfo(pkg) ?: return Verdict("packageUnavailable")
                if (!info.installed) return Verdict("packageUnavailable")
                if (isPackageChange(parsed) && (info.systemApp || info.sensitive || pkg in sensitiveApps)) return Verdict("systemAppDenied")
                pkg
            }
            if (packageResult != null && parsed.program == "pm" && parsed.args.firstOrNull() == "dump") {
                if (!policy.sdcardAccessEnabled) return Verdict("sdcardDenied")
            }

            for (rawPath in paths) {
                val path = normalize(rawPath) ?: return Verdict("pathDenied")
                forbidden(path, policy.sdcardAccessEnabled, packageInfo)?.let { return Verdict(it) }
                if (isPhoto(path) && (parsed.program !in photoRead || spec.writes)) return Verdict("photoDenied")
            }
            val redirectPaths = redirectTargets(effective)
            if (redirectPaths.isNotEmpty()) {
                for (target in redirectPaths) {
                    if (!target.startsWith('/')) return Verdict("pathDenied")
                    val path = normalize(target) ?: return Verdict("pathDenied")
                    if (!inSafeRoot(path, policy.sdcardAccessEnabled, packageInfo) || isPhoto(path)) return Verdict("pathDenied")
                }
            }

            val mutatesFiles = parsed.program in writeCommands ||
                parsed.program == "sed" && parsed.args.any { it == "-i" || it.startsWith("-i") }
            if (mutatesFiles) {
                val targets = writeTargets(parsed, paths) ?: return Verdict("pathDenied")
                if (targets.isEmpty()) return Verdict("pathDenied")
                for (rawTarget in targets) {
                    if (!rawTarget.startsWith('/')) return Verdict("pathDenied")
                    val target = normalize(rawTarget) ?: return Verdict("pathDenied")
                    if (!inSafeRoot(target, policy.sdcardAccessEnabled, packageInfo)) return Verdict("pathDenied")
                    if (isPhoto(target)) return Verdict("photoDenied")
                    val pkg = appDataPackage(target)
                    if ((parsed.program == "rm" || parsed.program == "rmdir") &&
                        parsed.args.any { it == "-r" || it == "-R" || it.startsWith("--recursive") } &&
                        pkg != null && isAppRoot(target, pkg)) return Verdict("confirmAppDataClear", true)
                }
            }
            validateOutputPath(parsed, policy, packageInfo)?.let { return it }
        }
        return null
    }

    private fun fullCommandVerdict(
        parsed: Parsed,
        policy: ShellCommandPolicy,
        packageInfo: (String) -> ShellPackageInfo?,
        depth: Int,
    ): Verdict? {
        if (depth > MAX_WRAPPER_DEPTH) return Verdict("commandDenied")
        if (parsed.program !in ShellCommands.ids || parsed.program !in policy.fullAllowed) return Verdict("commandDenied")
        validateArguments(parsed)?.let { return it }
        if (parsed.program in wrappers) {
            val inner = unwrap(parsed) ?: return Verdict("commandDenied")
            val nested = parse(inner, allowExpansions = true) ?: return Verdict("invalidCommand")
            fullCommandVerdict(nested, policy, packageInfo, depth + 1)?.let { return it }
        }
        packageTarget(parsed)?.let { pkg ->
            if (!packageName.matches(pkg)) return Verdict("invalidPackage")
            val info = packageInfo(pkg) ?: return Verdict("packageUnavailable")
            if (!info.installed) return Verdict("packageUnavailable")
            if (isPackageChange(parsed) && (info.systemApp || info.sensitive || pkg in sensitiveApps)) return Verdict("systemAppDenied")
        }
        return null
    }

    fun rejection(command: String, mode: RootShellMode, policy: ShellCommandPolicy,
                  packageInfo: (String) -> ShellPackageInfo?): String? = verdict(command, mode, policy, packageInfo)?.errorCode

    fun parse(command: String): Parsed? = parse(command, allowExpansions = false)

    private fun parse(command: String, allowExpansions: Boolean): Parsed? {
        val words = shellWords(command, allowExpansions) ?: return null
        if (words.isEmpty()) return null
        val rawProgram = words.first()
        if (rawProgram.startsWith('/') && !isSafeAbsoluteExecutable(rawProgram)) return null
        val program = rawProgram.substringAfterLast('/').lowercase()
        return Parsed(program, words.drop(1), command)
    }

    private fun validateArguments(parsed: Parsed): Verdict? {
        val args = parsed.args
        if (parsed.program == "rm" && args.any { it == "-r" || it == "-R" || it == "--recursive" || it.startsWith("-rf") || it.startsWith("-fr") }) {
            if (args.any { it == "/" || it == "/data" || it == "/data/misc" || it == "/data/vendor" ||
                    it.startsWith("/system") || it.startsWith("/vendor") || it.startsWith("/product") ||
                    it.startsWith("/data/adb") || it.startsWith("/data/system") }) return Verdict("hardDenied")
        }
        if (parsed.program == "find" && args.any { it in setOf("-delete", "-exec", "-execdir", "-ok", "-okdir") }) return Verdict("hardDenied")
        if (parsed.program == "pm") {
            if (args.firstOrNull() in setOf("clear", "uninstall", "install", "install-existing", "uninstall-system-updates", "trim-caches")) return Verdict("hardDenied")
            if (args.firstOrNull() !in setOf("list", "path", "dump", "enable", "disable-user", "force-stop")) return Verdict("invalidArguments")
            if (args.firstOrNull() == "list" && args.getOrNull(1) != "packages") return Verdict("invalidArguments")
        }
        if (parsed.program == "cmd" && args.firstOrNull() == "package" &&
            args.getOrNull(1) in setOf("clear", "uninstall", "install", "install-existing", "delete", "purge", "disable", "enable", "set-enabled", "set-hidden", "suspend", "unsuspend", "hide", "unhide", "trim-caches", "remove-user")) return Verdict("hardDenied")
        if (parsed.program == "settings") {
            val verb = args.firstOrNull()
            if (verb !in setOf("get", "list", "put") || args.getOrNull(1) !in setOf("global", "system", "secure")) return Verdict("invalidArguments")
        }
        if (parsed.program == "logcat" && "-c" in args) return Verdict("hardDenied")
        if (parsed.program == "date" && args.any { it == "-s" || it.startsWith("--set") }) return Verdict("hardDenied")
        if (parsed.program == "sort" && "-o" in args && args.getOrNull(args.indexOf("-o") + 1) == null) return Verdict("invalidArguments")
        if (parsed.program == "screencap" && args.firstOrNull() != "-p") return Verdict("invalidArguments")
        if (parsed.program == "rm" && args.any { it == "-r" || it == "-R" || it == "--recursive" || it.startsWith("-rf") || it.startsWith("-fr") }) {
            if (args.any { it == "/" || it == "/data" || it == "/data/misc" || it == "/data/vendor" ||
                    it.startsWith("/system") || it.startsWith("/vendor") || it.startsWith("/product") ||
                    it.startsWith("/data/adb") || it.startsWith("/data/system") }) return Verdict("hardDenied")
        }
        return null
    }

    private fun lockedCommand(command: String): Boolean {
        val normalized = command.lowercase().replace("\\", "").replace("\"", "").replace("'", "")
        val words = Regex("[a-z0-9_./:+-]+", RegexOption.IGNORE_CASE).findAll(normalized).map { it.value }.toList()
        val programs = words.map { it.substringAfterLast('/') }
        if (programs.any { it == "mkfs" || it.startsWith("mkfs.") || it in LOCKED }) return true
        if ("shutil.rmtree" in normalized || Regex("rmtree\\s*\\(").containsMatchIn(normalized) ||
            "android.intent.action.master_clear" in normalized || "android.intent.action.factory_reset" in normalized ||
            "--wipe_data" in normalized || "--wipe-data" in normalized || "sys.powerctl" in normalized ||
            "master_clear" in normalized || "factory_reset" in normalized || "factory-reset" in normalized) return true
        if (programs.contains("dd") && words.any { it.startsWith("of=/dev/") } ||
            Regex("(?:>{1,2}\\s*|\\bof=)/dev/", RegexOption.IGNORE_CASE).containsMatchIn(normalized)) return true
        val devicePath = Regex("/dev/(?:block|mtd|root|mmcblk|sd[a-z]|nvme|mapper)").containsMatchIn(normalized)
        if (devicePath && programs.any { it in ShellCommands.writeCommands || it in setOf("install", "screencap", "flash_image", "flash_erase") }) return true
        if (programs.contains("find") && words.any { it in setOf("-delete", "-exec", "-execdir", "-ok", "-okdir") }) return true
        if (programs.contains("pm") && words.any { it in setOf("clear", "uninstall", "install", "install-existing", "uninstall-system-updates", "trim-caches") }) return true
        if (programs.contains("pm") && words.any { it in setOf("format", "wipe", "wipe-data") }) return true
        if (programs.contains("cmd") && "package" in words && words.any { it in setOf("clear", "uninstall", "install", "install-existing", "delete", "purge", "suspend", "disable", "set-enabled") }) return true
        for (rm in programs.indices.filter { programs[it] == "rm" }) {
            val after = words.drop(rm + 1)
            val recursive = after.any { it == "-rf" || it == "-fr" || it == "-r" || it == "-R" ||
                it.startsWith("--recursive") || it.startsWith("-r") && it.drop(2).all { c -> c == 'f' || c == 'v' } }
            if (recursive && after.any { path ->
                    path in setOf("/", "/data", "/system", "/vendor", "/product", "/data/adb", "/data/system", "/data/misc") ||
                        listOf("/system/", "/vendor/", "/product/", "/data/adb/", "/data/system/", "/data/misc/").any(path::startsWith)
                }) return true
        }
        if (programs.contains("mount") && "remount" in words && words.any { it.split(',').contains("rw") }) return true
        if (programs.contains("sm") && "partition" in words || programs.contains("vdc") && ("format" in words || "partition" in words)) return true
        return false
    }

    private fun packageTarget(parsed: Parsed): String? = when (parsed.program) {
        "pm" -> when (parsed.args.firstOrNull()) { "path", "dump", "enable", "disable-user", "force-stop" -> parsed.args.lastOrNull(); else -> null }
        "am" -> if (parsed.args.firstOrNull() == "force-stop") parsed.args.lastOrNull() else null
        "cmd" -> if (parsed.args.firstOrNull() == "package" && parsed.args.getOrNull(1) in setOf("path", "dump", "enable", "disable-user", "force-stop")) parsed.args.lastOrNull() else null
        else -> null
    }

    private fun isPackageChange(parsed: Parsed): Boolean = when (parsed.program) {
        "pm" -> parsed.args.firstOrNull() in setOf("enable", "disable-user", "force-stop")
        "am" -> parsed.args.firstOrNull() == "force-stop"
        "cmd" -> parsed.args.firstOrNull() == "package" && parsed.args.getOrNull(1) in setOf("enable", "disable-user", "force-stop")
        else -> false
    }

    private fun shellWords(command: String, allowExpansions: Boolean): List<String>? {
        val out = mutableListOf<String>()
        val word = StringBuilder()
        var quote: Char? = null
        var started = false
        for (c in command) {
            when {
                quote == null && c.isWhitespace() -> if (started) { out += word.toString(); word.setLength(0); started = false }
                quote == null && !allowExpansions && c in SHELL_EXPANSIONS -> return null
                quote == null && c in SHELL_OPERATORS -> return null
                quote == null && c in "'\"" -> { quote = c; started = true }
                quote == c -> quote = null
                else -> { word.append(c); started = true }
            }
        }
        if (quote != null) return null
        if (started) out += word.toString()
        return out
    }

    private fun unwrap(parsed: Parsed): String? {
        val inner = parsed.args.dropWhile { it.startsWith('-') || it.matches(Regex("[A-Za-z_][A-Za-z0-9_]*=.*")) }
        return inner.takeIf { it.isNotEmpty() }?.joinToString(" ")
    }

    private fun unquote(value: String): String {
        val output = StringBuilder(value.length)
        var quote: Char? = null
        var index = 0
        while (index < value.length) {
            val c = value[index]
            when {
                quote == null && c in "'\"" -> quote = c
                quote != null && c == quote -> quote = null
                c == '\\' && quote != '\'' && index + 1 < value.length -> { index++; output.append(value[index]) }
                else -> output.append(c)
            }
            index++
        }
        return output.toString()
    }

    private fun isSafeAbsoluteExecutable(program: String): Boolean =
        !program.contains('/') || listOf("/system/bin/", "/system/xbin/", "/vendor/bin/").any(program::startsWith)

    private fun hasPathTraversal(command: String): Boolean {
        val words = unquote(command).split(Regex("\\s+"))
        return words.withIndex().any { (index, raw) ->
            val token = raw.trim('\'', '"').substringAfter('=', raw.trim('\'', '"'))
            if (index == 0 && token == ".") return@any false
            val pathLike = token.startsWith('/') || token.contains('/') || token == "." || token == ".."
            pathLike && token.split('/').any { it == "." || it == ".." }
        }
    }

    private fun hasDotDot(value: String): Boolean = hasPathTraversal(value)

    private fun pathArgs(value: String): List<String> = PATH_PATTERN.findAll(value).map { it.groupValues[1] }.toList()
    private fun redirectTargets(value: String): List<String> = Regex("(?:^|[^>])>>?\\s*([^\\s;&|]+)").findAll(value).map { it.groupValues[1].trim('\'', '"') }.toList()

    private fun splitShell(command: String): List<String> {
        val segments = mutableListOf<String>()
        var quote: Char? = null
        var start = 0
        var index = 0
        while (index < command.length) {
            val c = command[index]
            when {
                quote == null && c in "'\"" -> quote = c
                quote == c -> quote = null
                quote == null && c in setOf(';', '\n', '|', '&') -> {
                    if (index > start) segments += command.substring(start, index)
                    if (index + 1 < command.length && command[index + 1] == c && c in setOf('|', '&')) index++
                    start = index + 1
                }
            }
            index++
        }
        if (start < command.length) segments += command.substring(start)
        return segments.map(String::trim).filter(String::isNotEmpty)
    }

    private fun writeTargets(parsed: Parsed, paths: List<String>): List<String>? {
        val args = parsed.args
        val absolute = paths.distinct()
        val targets = when (parsed.program) {
            "cp", "mv", "ln" -> {
                val targetFlag = args.indexOfFirst { it == "-t" || it == "--target-directory" }
                val values = args.filterNot { it.startsWith('-') }
                if (targetFlag >= 0) {
                    val directory = args.getOrNull(targetFlag + 1)?.takeIf { it.startsWith('/') } ?: return null
                    val sources = values.filter { it != directory }
                    if (sources.isEmpty() || sources.any { !it.startsWith('/') }) return null
                    sources + directory
                } else {
                    if (values.size < 2 || values.any { !it.startsWith('/') }) return null
                    values
                }
            }
            "chmod", "chown" -> {
                val values = args.filterNot { it.startsWith('-') }.drop(1)
                if (values.isEmpty() || values.any { !it.startsWith('/') }) return null
                values
            }
            "sed", "awk" -> {
                if (absolute.isEmpty()) return null
                absolute
            }
            "truncate" -> {
                val values = args.filter { it.startsWith('/') }
                if (values.isEmpty()) return null
                values
            }
            "tee" -> {
                val files = args.filterNot { it.startsWith('-') }
                if (files.isEmpty() || files.any { !it.startsWith('/') }) return null
                files
            }
            else -> {
                val values = args.filterNot { it.startsWith('-') }
                if (values.isEmpty() || values.any { !it.startsWith('/') }) return null
                values
            }
        }
        return targets.distinct()
    }

    private fun validateOutputPath(parsed: Parsed, policy: ShellCommandPolicy, packageInfo: (String) -> ShellPackageInfo?): Verdict? {
        val output = when (parsed.program) {
            "screencap" -> parsed.args.firstOrNull { it.startsWith('/') }
            "sort" -> if ("-o" in parsed.args) parsed.args.getOrNull(parsed.args.indexOf("-o") + 1) else null
            "logcat" -> if ("-f" in parsed.args) parsed.args.getOrNull(parsed.args.indexOf("-f") + 1) else null
            else -> null
        } ?: return if (parsed.program == "screencap" || parsed.program == "sort" && "-o" in parsed.args || parsed.program == "logcat" && "-f" in parsed.args) Verdict("pathDenied") else null
        if (!output.startsWith('/')) return Verdict("pathDenied")
        val normalized = normalize(output) ?: return Verdict("pathDenied")
        if (!inSafeRoot(normalized, policy.sdcardAccessEnabled, packageInfo)) return Verdict("pathDenied")
        if (isPhoto(normalized)) return Verdict("photoDenied")
        return null
    }

    private fun forbidden(path: String, sdcard: Boolean, packageInfo: (String) -> ShellPackageInfo?): String? {
        if (appPrivateRoots.any { inside(path, it) } || inside(path, "/data/local/tmp")) return null
        if (inside(path, "/data")) {
            val pkg = appDataPackage(path) ?: return "pathDenied"
            val info = packageInfo(pkg) ?: return "packageUnavailable"
            if (!info.installed) return "packageUnavailable"
            if (info.systemApp || info.sensitive || pkg in sensitiveApps) return "systemAppDenied"
            return null
        }
        if (forbiddenRoots.any { inside(path, it) }) return "pathDenied"
        if (inside(path, "/sdcard") || inside(path, "/storage/emulated/0")) {
            if (inside(path, "/sdcard/Download") || inside(path, "/storage/emulated/0/Download")) return null
            if (!sdcard) return "sdcardDenied"
        }
        return null
    }

    private fun appDataPackage(path: String): String? {
        val normalized = path.trimEnd('/') + "/"
        val root = when {
            normalized.startsWith("/data/user/0/") -> "/data/user/0/"
            normalized.startsWith("/data/data/") -> "/data/data/"
            else -> return null
        }
        return normalized.removePrefix(root).substringBefore('/').takeIf(packageName::matches)
    }

    private fun isAppRoot(path: String, pkg: String) = path.trimEnd('/') in setOf("/data/user/0/$pkg", "/data/data/$pkg")
    private fun normalize(path: String): String? = runCatching { Paths.get(path).normalize().toString() }.getOrNull()
    private fun inside(path: String, root: String): Boolean = path == root || path.startsWith(root.trimEnd('/') + "/")
    private fun isPhoto(path: String): Boolean = PHOTO_ROOTS.any { inside(path, it) }
    private fun inSafeRoot(path: String, sdcard: Boolean, packageInfo: (String) -> ShellPackageInfo?): Boolean {
        if (safeRoots.any { inside(path, it) }) return true
        if (sdcard && sdcardRoots.any { inside(path, it) }) return true
        val pkg = appDataPackage(path) ?: return false
        val info = packageInfo(pkg) ?: return false
        return info.installed && !info.systemApp && !info.sensitive && pkg !in sensitiveApps
    }

    private val MAX_WRAPPER_DEPTH = 8
    private val PATH_PATTERN = Regex("(?:^|[\\s>'\"=(])(/[^\\s'\"`()|;&<>]+)")
    private val SETTINGS_NAMESPACES = setOf("global", "system", "secure")
    private val SHELL_OPERATORS = setOf(';', '|', '&', '<', '>')
    private val SHELL_EXPANSIONS = setOf('$', '`', '\\', '*', '?', '[', ']', '(', ')')
    private val PHOTO_ROOTS = listOf("/sdcard/DCIM", "/storage/emulated/0/DCIM", "/sdcard/Pictures", "/storage/emulated/0/Pictures", "/sdcard/Movies", "/storage/emulated/0/Movies", "/sdcard/Android/media", "/storage/emulated/0/Android/media")
}
