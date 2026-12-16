package io.github.ccch1mneyyy.dsh_app.phone

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.nio.charset.StandardCharsets
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.min

/** Executes one bounded `su -c` command, owned by the exact phone-task lifecycle. */
class RootShellProcessExecutor internal constructor(
    private val suPath: () -> String? = ::locateSu,
    private val requireRoot: Boolean = true,
    private val startProcess: (List<String>) -> Process = { ProcessBuilder(it).start() },
) : RootShellExecutor {
    private data class OwnerKey(val taskId: Long, val lifecycle: Long)
    private data class Capture(val text: String, val truncated: Boolean)
    private class Running(val process: Process) {
        val cancelled = java.util.concurrent.atomic.AtomicBoolean()
    }

    private val active = ConcurrentHashMap<OwnerKey, MutableSet<Running>>()
    private val cancellationEpoch = java.util.concurrent.atomic.AtomicLong()

    override fun available(): Boolean = suPath() != null

    override fun execute(owner: PhoneTasks.Owner, command: String, timeoutMs: Long,
                         stillWanted: () -> Boolean): Map<String, Any?> {
        val cancelEpoch = cancellationEpoch.get()
        if (!stillWanted() || cancelEpoch != cancellationEpoch.get()) return PhoneRootShell.failure("cancelled")
        val su = suPath() ?: return PhoneRootShell.failure("rootUnavailable")
        if (!stillWanted() || cancelEpoch != cancellationEpoch.get()) return PhoneRootShell.failure("cancelled")
        val key = OwnerKey(owner.taskId, owner.lifecycle)
        val process = try {
            startProcess(listOf(su, "-c", wrapper(command)))
        } catch (_: Exception) {
            return PhoneRootShell.failure("startFailed")
        }
        val running = Running(process)
        active.computeIfAbsent(key) { ConcurrentHashMap.newKeySet() }.add(running)
        if (cancelEpoch != cancellationEpoch.get()) {
            running.cancelled.set(true)
            terminate(process)
        }
        runCatching { process.outputStream.close() }
        val stdout = AtomicReference<Capture?>()
        val stderr = AtomicReference<Capture?>()
        val stdoutReader = reader("dsh-root-shell-out", process.inputStream, stdout, MAX_OUTPUT_BYTES + UID_MARKER.length + 16)
        val stderrReader = reader("dsh-root-shell-err", process.errorStream, stderr, MAX_OUTPUT_BYTES)
        stdoutReader.start()
        stderrReader.start()
        try {
            if (running.cancelled.get() || !stillWanted()) return stopped(process, "cancelled", stdoutReader, stderrReader, stdout, stderr)
            val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
            while (process.isAlive) {
                if (running.cancelled.get() || !stillWanted() || Thread.currentThread().isInterrupted)
                    return stopped(process, "cancelled", stdoutReader, stderrReader, stdout, stderr)
                val left = deadline - System.nanoTime()
                if (left <= 0) return stopped(process, "timeout", stdoutReader, stderrReader, stdout, stderr)
                if (process.waitFor(min(left, TimeUnit.MILLISECONDS.toNanos(50)), TimeUnit.NANOSECONDS)) break
            }
            if (running.cancelled.get() || !stillWanted())
                return stopped(process, "cancelled", stdoutReader, stderrReader, stdout, stderr)
            joinReaders(stdoutReader, stderrReader)
            val out = stdout.get() ?: Capture("", false)
            val err = stderr.get() ?: Capture("", false)
            val (uid, rawText) = stripUid(out.text)
            val text = limitOutput(rawText)
            val exitCode = process.exitValue()
            val identityOkay = !requireRoot || uid == 0
            return linkedMapOf(
                "started" to identityOkay, "uid" to uid, "exitCode" to exitCode, "stdout" to text.text,
                "stderr" to err.text, "timedOut" to false, "cancelled" to false,
                "truncated" to (out.truncated || err.truncated || text.truncated),
                "errorCode" to when { !identityOkay -> "identityMismatch"; exitCode != 0 -> "commandFailed"; else -> null },
            )
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            return stopped(process, "cancelled", stdoutReader, stderrReader, stdout, stderr)
        } finally {
            active[key]?.let { processes ->
                processes.remove(running)
                if (processes.isEmpty()) active.remove(key, processes)
            }
        }
    }

    override fun cancel(taskId: Long, lifecycle: Long) {
        active[OwnerKey(taskId, lifecycle)]?.forEach { running ->
            running.cancelled.set(true)
            terminate(running.process)
        }
    }

    override fun cancelAll() {
        cancellationEpoch.incrementAndGet()
        active.values.flatMap { it.toList() }.forEach { running ->
            running.cancelled.set(true)
            terminate(running.process)
        }
    }

    private fun reader(name: String, stream: InputStream, target: AtomicReference<Capture?>, limit: Int) =
        Thread({ target.set(capture(stream, limit)) }, name).apply { isDaemon = true }

    private fun capture(stream: InputStream, limit: Int): Capture {
        val bytes = ByteArrayOutputStream()
        var truncated = false
        stream.use { input ->
            val buffer = ByteArray(2048)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                val accepted = min(count, limit - bytes.size())
                if (accepted > 0) bytes.write(buffer, 0, accepted)
                if (accepted < count) truncated = true
            }
        }
        return Capture(bytes.toString(StandardCharsets.UTF_8.name()), truncated)
    }

    private fun stopped(process: Process, code: String, stdoutReader: Thread, stderrReader: Thread,
                        stdout: AtomicReference<Capture?>, stderr: AtomicReference<Capture?>): Map<String, Any?> {
        terminate(process)
        joinReaders(stdoutReader, stderrReader)
        val out = stdout.get() ?: Capture("", false)
        val err = stderr.get() ?: Capture("", false)
        val (uid, rawText) = stripUid(out.text)
        val text = limitOutput(rawText)
        return linkedMapOf(
            "started" to true, "uid" to uid, "exitCode" to null, "stdout" to text.text, "stderr" to err.text,
            "timedOut" to (code == "timeout"), "cancelled" to (code == "cancelled"),
            "truncated" to (out.truncated || err.truncated || text.truncated), "errorCode" to code,
        )
    }

    private fun terminate(process: Process) {
        if (process.isAlive) process.destroyForcibly()
    }

    private fun joinReaders(stdout: Thread, stderr: Thread) {
        try {
            stdout.join(1000)
            stderr.join(1000)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
    }

    private fun wrapper(command: String): String {
        val rootCheck = if (requireRoot) "if [ \"${'$'}uid\" != 0 ]; then exit 126; fi; " else ""
        return """uid=${'$'}(id -u); printf '%s\n' "$UID_MARKER${'$'}uid"; $rootCheck exec sh -c ${shellQuote(command)}"""
    }

    private fun shellQuote(value: String): String = "'${value.replace("'", "'\\''")}'"

    private fun stripUid(value: String): Pair<Int?, String> {
        val firstBreak = value.indexOf('\n')
        if (firstBreak < 0) return null to value
        val first = value.substring(0, firstBreak).removeSuffix("\r")
        val uid = first.removePrefix(UID_MARKER).takeIf { first.startsWith(UID_MARKER) }?.toIntOrNull()
        return uid to if (uid == null) value else value.substring(firstBreak + 1)
    }

    private fun limitOutput(value: String): Capture {
        val bytes = value.toByteArray(StandardCharsets.UTF_8)
        if (bytes.size <= MAX_OUTPUT_BYTES) return Capture(value, false)
        return Capture(String(bytes, 0, MAX_OUTPUT_BYTES, StandardCharsets.UTF_8), true)
    }

    companion object {
        const val MAX_OUTPUT_BYTES = 16 * 1024
        private const val UID_MARKER = "__DSH_ROOT_SHELL_UID__"

        private fun locateSu(): String? {
            val paths = listOf(
                "/system/bin/su", "/system/xbin/su", "/sbin/su", "/vendor/bin/su",
                "/debug_ramdisk/.magisk/bin/su", "/data/adb/ksu/bin/su",
            ) + (System.getenv("PATH") ?: "").split(File.pathSeparatorChar).filter(String::isNotBlank).map { "$it/su" }
            return paths.firstOrNull { File(it).isFile && File(it).canExecute() }
        }
    }
}
