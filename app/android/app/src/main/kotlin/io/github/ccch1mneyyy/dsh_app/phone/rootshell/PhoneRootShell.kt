package io.github.ccch1mneyyy.dsh_app.phone

import java.nio.charset.StandardCharsets

/** Root shell mode is app configuration, never an MCP argument. */
enum class RootShellMode(val wire: String) {
    ORIGINAL("ORIGINAL"), GUARDED("GUARDED"), FULL("FULL");

    companion object {
        fun parse(value: String?): RootShellMode? = entries.firstOrNull { it.wire == value }
    }
}

interface RootShellExecutor {
    fun execute(owner: PhoneTasks.Owner, command: String, timeoutMs: Long, stillWanted: () -> Boolean): Map<String, Any?>
    fun cancel(taskId: Long, lifecycle: Long)
    fun cancelAll()
    fun available(): Boolean
}

object PhoneRootShell {
    const val MAX_COMMAND_BYTES = 4096
    const val DEFAULT_TIMEOUT_MS = 30_000L
    const val MAX_TIMEOUT_MS = 60_000L

    data class Request(val command: String, val timeoutMs: Long)
    data class Verdict(val errorCode: String, val needsConfirmation: Boolean = false)

    fun parse(args: Args): Request? {
        if (!args.onlyKeys("command", "timeout_ms")) return null
        val command = args.strictText("command") ?: return null
        if (!validCommand(command)) return null
        val timeout = if (args.provided("timeout_ms")) args.strictInt("timeout_ms")?.toLong() ?: return null
            else DEFAULT_TIMEOUT_MS
        if (timeout !in 100L..MAX_TIMEOUT_MS) return null
        return Request(command, timeout)
    }

    fun validCommand(command: String): Boolean = command.isNotBlank() &&
        command.toByteArray(StandardCharsets.UTF_8).size <= MAX_COMMAND_BYTES && command.none {
            (it.code < 32 && it !in "\n\r\t") || it.code in 0x7f..0x9f ||
                it.code == 0x061c || it.code in 0x200e..0x200f || it.code in 0x202a..0x202e || it.code in 0x2066..0x2069
        }

    fun failure(code: String): Map<String, Any?> = linkedMapOf(
        "started" to false, "uid" to null, "exitCode" to null, "stdout" to "", "stderr" to "",
        "timedOut" to false, "cancelled" to (code == "cancelled"), "truncated" to false, "errorCode" to code,
    )

    fun boundaryError(mode: RootShellMode, enabled: Boolean): String? = when {
        mode == RootShellMode.ORIGINAL -> "originalMode"
        !enabled -> "disabled"
        else -> null
    }

    fun run(request: Request, owner: PhoneTasks.Owner, tasks: PhoneTasks, scope: SerialWorker.Scope,
            executor: RootShellExecutor?, mode: RootShellMode, currentMode: () -> RootShellMode,
            policy: ShellCommandPolicy, currentPolicy: () -> ShellCommandPolicy,
            packageInfo: (String) -> ShellPackageInfo?, gate: () -> UserGate?, ui: PhoneUiText,
            enabled: () -> Boolean, phoneEnabled: () -> Boolean, locked: () -> Boolean,
            onDispatch: () -> Unit = {}): Map<String, Any?> {
        boundaryError(mode, enabled())?.let { return failure(it) }
        if (!phoneEnabled()) return failure("disabled")
        if (locked()) return failure("locked")
        if (!live(owner, tasks, mode, currentMode, policy, currentPolicy, enabled, phoneEnabled, locked)) return failure("cancelled")
        val verdict = ShellGuard.verdict(request.command, mode, policy, packageInfo)
        if (verdict != null && !verdict.needsConfirmation) return failure(verdict.errorCode)
        if (executor == null) return failure("unsupported")
        val prompt = ConfirmRequest(
            sentence = ui.get(
                "phone_root_shell_confirm",
                "执行 Root shell 系统命令。这将通过 su 以 Root 权限运行；应用授权档位和屏幕免确认不替代本次确认：\n\n%1\$s",
                request.command,
            ),
            appLabel = null, packageName = null, firstInApp = false, allowRound = false, owner = owner,
        )
        val decision = scope.userWait {
            if (live(owner, tasks, mode, currentMode, policy, currentPolicy, enabled, phoneEnabled, locked)) {
                gate()?.confirm(prompt) ?: Decision.UNAVAILABLE
            } else Decision.STOP
        }
        when (decision) {
            Decision.ALLOW_ONCE -> Unit
            Decision.TIMEOUT -> return failure("confirmationTimeout")
            Decision.UNAVAILABLE -> return failure("confirmationUnavailable")
            Decision.STOP -> return failure("cancelled")
            else -> return failure("confirmationDenied")
        }
        if (!live(owner, tasks, mode, currentMode, policy, currentPolicy, enabled, phoneEnabled, locked)) return failure("cancelled")
        ShellGuard.verdict(request.command, mode, policy, packageInfo)?.takeUnless { it.needsConfirmation }?.let {
            return failure(it.errorCode)
        }
        onDispatch()
        return try {
            executor.execute(owner, request.command, request.timeoutMs) {
                live(owner, tasks, mode, currentMode, policy, currentPolicy, enabled, phoneEnabled, locked)
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            failure("cancelled")
        } catch (_: Exception) {
            failure("executorFailed")
        }
    }

    private fun live(owner: PhoneTasks.Owner, tasks: PhoneTasks, mode: RootShellMode,
                     currentMode: () -> RootShellMode, policy: ShellCommandPolicy,
                     currentPolicy: () -> ShellCommandPolicy, enabled: () -> Boolean,
                     phoneEnabled: () -> Boolean, locked: () -> Boolean): Boolean =
        tasks.isCurrent(owner) && !tasks.isPaused && currentMode() == mode && currentPolicy() == policy &&
            enabled() && phoneEnabled() && !locked() && !Thread.currentThread().isInterrupted
}
