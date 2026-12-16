package io.github.ccch1mneyyy.dsh_app.phone

import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RootShellProcessExecutorTest {
    private fun executor() = RootShellProcessExecutor({ "/fake/su" }, requireRoot = false) { args ->
        assertEquals(listOf("/fake/su", "-c"), args.take(2))
        ProcessBuilder("/bin/sh", "-c", args[2]).start()
    }

    @Test fun invokesSuCAndReturnsUidExitOutputAndBoundedTruncation() {
        val tasks = PhoneTasks()
        val owner = (tasks.begin() as PhoneTasks.Begin.Go).owner
        val executor = executor()
        val output = executor.execute(owner, "printf '%s\\n' \"root shell\"", 2_000) { true }
        assertEquals(true, output["started"])
        assertEquals(0, output["exitCode"])
        assertNotNull(output["uid"])
        assertEquals("root shell\n", output["stdout"])
        assertEquals(null, output["errorCode"])

        val large = executor.execute(owner, "printf '%020000d' 1", 2_000) { true }
        assertEquals(RootShellProcessExecutor.MAX_OUTPUT_BYTES, (large["stdout"] as String).toByteArray().size)
        assertEquals(true, large["truncated"])
    }

    @Test fun rootIdentityIsRequiredBeforeUserCommandStarts() {
        val tasks = PhoneTasks()
        val owner = (tasks.begin() as PhoneTasks.Begin.Go).owner
        val rootExecutor = RootShellProcessExecutor({ "/fake/su" }) { args ->
            ProcessBuilder("/bin/sh", "-c", args[2]).start()
        }
        val output = rootExecutor.execute(owner, "printf root-only-marker", 2_000) { true }
        if (output["uid"] != 0) {
            assertEquals("identityMismatch", output["errorCode"])
            assertFalse((output["stdout"] as String).contains("root-only-marker"))
            assertEquals(126, output["exitCode"])
        } else {
            assertEquals("root-only-marker", output["stdout"])
        }
    }

    @Test fun timeoutTerminatesTheOwnedProcessAndReturnsAStableCode() {
        val tasks = PhoneTasks()
        val owner = (tasks.begin() as PhoneTasks.Begin.Go).owner
        val result = executor().execute(owner, "while true; do :; done", 100) { true }
        assertEquals("timeout", result["errorCode"])
        assertEquals(true, result["started"])
        assertEquals(true, result["timedOut"])
        assertEquals(false, result["cancelled"])
    }

    @Test fun cancellationIsBoundToTaskLifecycle() {
        val executor = executor()
        val older = PhoneTasks.Owner(42, 1, true)
        val newer = PhoneTasks.Owner(42, 2, true)
        val olderLive = AtomicBoolean(true)
        val newerLive = AtomicBoolean(true)
        val pool = Executors.newFixedThreadPool(2)
        try {
            val oldCall = pool.submit<Map<String, Any?>> {
                executor.execute(older, "while true; do :; done", 5_000) { olderLive.get() }
            }
            val newCall = pool.submit<Map<String, Any?>> {
                executor.execute(newer, "while true; do :; done", 5_000) { newerLive.get() }
            }
            Thread.sleep(100)
            olderLive.set(false)
            executor.cancel(older.taskId, older.lifecycle)
            assertEquals("cancelled", oldCall.get(2, TimeUnit.SECONDS)["errorCode"])
            assertFalse(newCall.isDone)
            newerLive.set(false)
            executor.cancel(newer.taskId, newer.lifecycle)
            assertEquals("cancelled", newCall.get(2, TimeUnit.SECONDS)["errorCode"])
        } finally {
            pool.shutdownNow()
        }
    }
}
