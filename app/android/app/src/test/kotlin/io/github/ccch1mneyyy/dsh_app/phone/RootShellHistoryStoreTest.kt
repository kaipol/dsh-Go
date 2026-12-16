package io.github.ccch1mneyyy.dsh_app.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RootShellHistoryStoreTest {
    private class Memory {
        var value: String? = null
        val store = RootShellHistoryStore(read = { value }, commit = { value = it; true }, now = { 1234L })
    }

    @Test fun historyIsCappedAtOneHundredAndKeepsNewestFirst() {
        val memory = Memory()
        val created = mutableListOf<String>()
        repeat(110) { index ->
            val owner = PhoneTasks.Owner(index.toLong(), index.toLong() + 1, true)
            created += memory.store.begin(owner, "echo") { true }!!
        }
        val entries = memory.store.all()
        assertEquals(100, entries.size)
        assertEquals(created.last(), entries.first().id)
        assertEquals(created[10], entries.last().id)
        assertTrue(entries.all { it.commandId == "echo" })
        assertFalse(memory.value.orEmpty().contains("echo "))
    }

    @Test fun legacyRawCommandHistoryIsIgnoredAndCustomEntriesNeverContainArguments() {
        val memory = Memory()
        memory.value = Json.write(listOf(mapOf(
            "id" to "legacy", "taskId" to 1, "lifecycle" to 1, "command" to "cat secret-token",
            "startedAt" to 1,
        )))
        assertTrue(memory.store.all().isEmpty())
        val owner = PhoneTasks.Owner(1, 2, true)
        val id = memory.store.begin(owner, RootShellHistoryStore.CUSTOM_COMMAND) { true }!!
        val serialized = memory.value.orEmpty()
        assertFalse(serialized.contains("secret-token"))
        assertFalse(serialized.contains("\"command\""))
        assertEquals(RootShellHistoryStore.CUSTOM_COMMAND, memory.store.all().single { it.id == id }.commandId)
    }

    @Test fun completionRequiresMatchingTaskAndLifecycleOwner() {
        val memory = Memory()
        val owner = PhoneTasks.Owner(5, 9, true)
        val id = memory.store.begin(owner, "id") { true }!!
        val stale = PhoneTasks.Owner(5, 10, true)
        assertFalse(memory.store.complete(stale, id, mapOf("exitCode" to 0)))
        assertNull(memory.store.all().first().finishedAt)
        assertTrue(memory.store.complete(owner, id, mapOf("exitCode" to 0, "errorCode" to null)))
        assertEquals(0, memory.store.all().first().exitCode)
    }

    @Test fun retiredOwnerCannotAddHistoryAndClearPersists() {
        val memory = Memory()
        val owner = PhoneTasks.Owner(2, 3, true)
        assertNull(memory.store.begin(owner, "id") { false })
        assertTrue(memory.store.all().isEmpty())
        val id = memory.store.begin(owner, "id") { true }!!
        assertTrue(memory.store.clear())
        assertTrue(memory.store.all().isEmpty())
        assertFalse(memory.store.complete(owner, id, mapOf("exitCode" to 0)))
    }
}
