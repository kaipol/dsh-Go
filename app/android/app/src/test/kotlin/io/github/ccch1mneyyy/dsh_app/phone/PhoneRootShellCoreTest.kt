package io.github.ccch1mneyyy.dsh_app.phone

import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PhoneRootShellCoreTest {
    private class Fixture(var mode: RootShellMode = RootShellMode.GUARDED, var rootEnabled: Boolean = true) : AutoCloseable {
        val tasks = PhoneTasks()
        val log = ActionLog()
        var calls = 0
        var command: String? = null
        var timeout: Long? = null
        var confirmations = 0
        var confirmationRequest: ConfirmRequest? = null
        var decision = Decision.ALLOW_ONCE
        var packageBecameSensitive = false
        var safeCommands = ShellCommandPolicy.DEFAULT.safeAllowed
        var fullCommands = ShellCommandPolicy.DEFAULT.fullAllowed
        var historyStarted = 0
        val executor = object : RootShellExecutor {
            override fun execute(owner: PhoneTasks.Owner, command: String, timeoutMs: Long,
                                 stillWanted: () -> Boolean): Map<String, Any?> {
                calls++
                this@Fixture.command = command
                timeout = timeoutMs
                if (!stillWanted()) return PhoneRootShell.failure("cancelled")
                return linkedMapOf(
                    "started" to true, "uid" to 0, "exitCode" to 0, "stdout" to "root result",
                    "stderr" to "", "timedOut" to false, "cancelled" to false,
                    "truncated" to false, "errorCode" to null,
                )
            }
            override fun cancel(taskId: Long, lifecycle: Long) {}
            override fun cancelAll() {}
            override fun available() = true
        }
        private val env = object : PhoneEnv {
            override fun enabled() = true
            override fun policies() = PhonePolicies()
            override fun isLocked() = false
            override fun gate() = object : UserGate {
                override fun confirm(request: ConfirmRequest): Decision {
                    confirmations++
                    confirmationRequest = request
                    packageBecameSensitive = true
                    return decision
                }
                override fun handoff(reason: String, timeoutMs: Long): HandoffResult = error("unexpected handoff")
                override fun status(text: String?) {}
            }
            override fun driver(screen: PhoneScreen): PhoneDriver? = null
            override fun a11yState() = A11yState.DISABLED
            override fun backgroundUnavailable() = "unused"
            override fun system(): SystemApi = error("Root shell must not use system actions")
            override fun rootShellExecutor() = executor
            override fun rootShellEnabled() = rootEnabled
            override fun rootShellMode() = mode
            override fun rootShellPolicy() = ShellCommandPolicy(safeAllowed = safeCommands, fullAllowed = fullCommands)
            override fun rootShellPackageInfo(packageName: String) = ShellPackageInfo(true, false, packageBecameSensitive)
            override fun beginRootShellHistory(owner: PhoneTasks.Owner, command: String, current: () -> Boolean): String? {
                historyStarted++
                return "root-history-id"
            }
            override fun zone() = ZoneId.of("UTC")
            override fun notifyFix(kind: String) = error("Root shell must not request accessibility")
        }
        val core = PhoneCore(env, tasks, log)

        fun call(args: Map<String, Any?> = mapOf("command" to "id")) = core.call(PhoneToolCatalog.ROOT_SHELL, args)
        override fun close() = core.worker.shutdown()
    }

    @Test fun fixedSchemaAddsShellWithoutChangingAndroidShellProtocol() {
        val tools = PhoneToolCatalog.listJson().associateBy { it["name"] }
        val root = tools["shell"] ?: error("shell tool missing")
        val rootSchema = root["inputSchema"] as Map<*, *>
        assertEquals(listOf("command"), rootSchema["required"])
        assertEquals(setOf("command", "timeout_ms"), (rootSchema["properties"] as Map<*, *>).keys)
        assertEquals(false, rootSchema["additionalProperties"])

        val android = tools["android_shell"] ?: error("baseline android_shell missing")
        val androidSchema = android["inputSchema"] as Map<*, *>
        assertEquals(listOf("command"), androidSchema["required"])
        assertEquals(setOf("command", "timeout_ms"), (androidSchema["properties"] as Map<*, *>).keys)
        assertEquals(false, androidSchema["additionalProperties"])
        assertNull(PhoneToolCatalog.tools.single { it.name == PhoneToolCatalog.ANDROID_SHELL }.properties["mode"])
    }

    @Test fun originalModeRejectsAtTheCallBoundaryBeforeParsingOrCreatingATask() {
        Fixture(mode = RootShellMode.ORIGINAL).use { f ->
            val output = f.call(mapOf("command" to null))
            val result = Json.parse(output.text) as Map<*, *>
            assertTrue(output.isError)
            assertEquals("originalMode", result["errorCode"])
            assertEquals(0, f.calls)
            assertFalse(f.tasks.isActive)
        }
    }

    @Test fun guardedModeDispatchesOnlyAfterParsingAndFullModeCannotBypassHardDenials() {
        Fixture().use { f ->
            val output = f.call(mapOf("command" to "id", "timeout_ms" to 250))
            assertFalse(output.isError)
            assertEquals(1, f.calls)
            assertEquals(1, f.confirmations)
            assertFalse(checkNotNull(f.confirmationRequest).allowRound)
            assertNull(f.confirmationRequest?.packageName)
            assertNull(f.confirmationRequest?.appLabel)
            assertEquals("id", f.command)
            assertEquals(250L, f.timeout)
        }
        Fixture(mode = RootShellMode.FULL).use { f ->
            val output = f.call(mapOf("command" to "mkfs.ext4 /dev/block/sda"))
            assertTrue(output.isError)
            assertEquals("hardDenied", (Json.parse(output.text) as Map<*, *>)["errorCode"])
            assertEquals(0, f.calls)
        }
        Fixture(rootEnabled = false).use { f ->
            val output = f.call()
            assertEquals("disabled", (Json.parse(output.text) as Map<*, *>)["errorCode"])
            assertEquals(0, f.calls)
        }
    }

    @Test fun rootShellUsesOneTimeGateWithoutAcceptingWaiversOrGrantingRoundAccess() {
        Fixture().use { f ->
            f.decision = Decision.ALLOW_APP_FOR_TASK
            val output = f.call()
            assertTrue(output.isError)
            assertEquals(0, f.calls)
            assertEquals(1, f.confirmations)
        }
        Fixture().use { f ->
            f.decision = Decision.DENY
            assertTrue(f.call().isError)
            assertEquals(0, f.calls)
            assertEquals(1, f.confirmations)
        }
    }

    @Test fun packageClassificationChangesDuringConfirmationBlockHistoryAndExecutor() {
        Fixture(mode = RootShellMode.FULL).use { f ->
            f.fullCommands = ShellCommandPolicy.DEFAULT.fullAllowed + "pm"
            val result = f.call(mapOf("command" to "pm enable example.app"))
            assertTrue(result.isError)
            assertEquals("systemAppDenied", (Json.parse(result.text) as Map<*, *>)["errorCode"])
            assertEquals(1, f.confirmations)
            assertEquals(0, f.calls)
            assertEquals(0, f.historyStarted)
        }
    }

    @Test fun parserRejectsUnknownFieldsAndInvalidTimeoutBeforeExecutor() {
        Fixture().use { f ->
            for (args in listOf(
                mapOf("command" to "id", "uid" to 0),
                mapOf("command" to "id", "timeout_ms" to "100"),
                mapOf("command" to "id", "timeout_ms" to 60_001),
            )) {
                val output = f.call(args)
                assertTrue(output.isError)
                assertEquals("invalidArguments", (Json.parse(output.text) as Map<*, *>)["errorCode"])
            }
            assertEquals(0, f.calls)
        }
    }

    @Test fun rootCommandAndOutputStayOutOfActionLog() {
        Fixture().use { f ->
            val command = "printf private-root-command"
            val result = f.call(mapOf("command" to command))
            assertFalse(result.isError)
            val logged = Json.write(f.log.toMaps(100))
            assertFalse(logged.contains(command))
            assertFalse(logged.contains("root result"))
            assertEquals(listOf("Root Shell"), f.log.toMaps(100).map { it["summary"] })
        }
    }
}
