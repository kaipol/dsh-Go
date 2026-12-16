package io.github.ccch1mneyyy.dsh_app.phone

import java.util.UUID

/** A bounded persistent projection; results update only the exact command and task lifetime. */
class RootShellHistoryStore(
    private val read: () -> String?,
    private val commit: (String) -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
    private val limit: Int = LIMIT,
) {
    data class Entry(
        val id: String,
        val taskId: Long,
        val lifecycle: Long,
        val commandId: String,
        val startedAt: Long,
        val finishedAt: Long? = null,
        val exitCode: Int? = null,
        val errorCode: String? = null,
        val timedOut: Boolean = false,
        val cancelled: Boolean = false,
    ) {
        fun toMap() = linkedMapOf<String, Any?>(
            "id" to id, "taskId" to taskId, "lifecycle" to lifecycle, "commandId" to commandId,
            "startedAt" to startedAt, "finishedAt" to finishedAt, "exitCode" to exitCode,
            "errorCode" to errorCode, "timedOut" to timedOut, "cancelled" to cancelled,
        )
    }

    private val lock = Any()
    private var entries: List<Entry>? = null

    fun begin(owner: PhoneTasks.Owner, commandId: String, current: () -> Boolean): String? = synchronized(lock) {
        if (!current()) return null
        val recordedId = commandId.takeIf { it in ShellCommands.ids } ?: CUSTOM_COMMAND
        val next = (listOf(Entry("${owner.taskId}-${owner.lifecycle}-${UUID.randomUUID()}", owner.taskId,
            owner.lifecycle, recordedId, now())) + loadLocked()).take(limit)
        if (!current()) return null
        if (!save(next)) return null
        entries = next
        next.first().id
    }

    fun complete(owner: PhoneTasks.Owner, id: String, result: Map<String, Any?>): Boolean = synchronized(lock) {
        val current = loadLocked()
        val index = current.indexOfFirst { it.id == id && it.taskId == owner.taskId && it.lifecycle == owner.lifecycle }
        if (index < 0) return false
        val original = current[index]
        val next = current.toMutableList().apply {
            this[index] = original.copy(
                finishedAt = now(),
                exitCode = (result["exitCode"] as? Number)?.toInt(),
                errorCode = result["errorCode"] as? String,
                timedOut = result["timedOut"] == true,
                cancelled = result["cancelled"] == true,
            )
        }
        if (!save(next)) return false
        entries = next
        true
    }

    fun all(): List<Entry> = synchronized(lock) { loadLocked().toList() }

    fun clear(): Boolean = synchronized(lock) {
        if (!commit("[]")) return false
        entries = emptyList()
        true
    }

    private fun loadLocked(): List<Entry> {
        entries?.let { return it }
        val parsed = runCatching { Json.parse(read().orEmpty()) as? List<*> }.getOrNull().orEmpty()
        val loaded = parsed.mapNotNull(::parseEntry).take(limit)
        entries = loaded
        return loaded
    }

    private fun parseEntry(raw: Any?): Entry? {
        val map = raw as? Map<*, *> ?: return null
        val id = map["id"] as? String ?: return null
        val taskId = (map["taskId"] as? Number)?.toLong() ?: return null
        val lifecycle = (map["lifecycle"] as? Number)?.toLong() ?: return null
        val commandId = map["commandId"] as? String ?: return null
        if (commandId != CUSTOM_COMMAND && commandId !in ShellCommands.ids) return null
        val startedAt = (map["startedAt"] as? Number)?.toLong() ?: return null
        return Entry(id, taskId, lifecycle, commandId, startedAt,
            (map["finishedAt"] as? Number)?.toLong(), (map["exitCode"] as? Number)?.toInt(),
            map["errorCode"] as? String, map["timedOut"] == true, map["cancelled"] == true)
    }

    private fun save(value: List<Entry>): Boolean = commit(Json.write(value.map(Entry::toMap)))

    companion object {
        const val LIMIT = 100
        const val CUSTOM_COMMAND = "custom"
    }
}
