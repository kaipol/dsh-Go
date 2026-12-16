package io.github.ccch1mneyyy.dsh_app.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ShellCommandsTest {
    @Test fun safeAndFullDefaultsAreSeparateAndRevisionMigrationResetsOldCatalogs() {
        assertTrue(ShellCommands.safeDefaults.contains("ls"))
        assertFalse(ShellCommands.safeDefaults.contains("pm"))
        assertFalse(ShellCommands.safeDefaults.contains("sh"))
        assertTrue(ShellCommands.fullDefaults.contains("sh"))
        assertFalse(ShellCommands.fullDefaults.contains("apt"))

        val stale = ShellCommands.migrate(1, setOf("id"), setOf("id", "apt"), sdcard = true)
        assertEquals(ShellCommands.safeDefaults, stale.safeAllowed)
        assertEquals(ShellCommands.fullDefaults, stale.fullAllowed)
        assertTrue(stale.sdcardAccessEnabled)
    }

    @Test fun catalogHasUniqueNamesGroupsAndIndependentAllowedBits() {
        assertEquals(ShellCommands.ids.size, ShellCommands.commands.size)
        assertTrue(ShellCommands.groupIds.containsAll(setOf("read", "file", "system", "network", "packages", "script")))
        val catalog = ShellCommands.catalog(setOf("ls"), setOf("pm")).associateBy { it["name"] }
        assertEquals(true, catalog.getValue("ls")["safeAllowed"])
        assertEquals(false, catalog.getValue("ls")["fullAllowed"])
        assertEquals(false, catalog.getValue("pm")["safeAllowed"])
        assertEquals(true, catalog.getValue("pm")["fullAllowed"])
        assertFalse(ShellCommandPolicy.valid(setOf("sh"), ShellCommands.fullDefaults))
        assertEquals("ls", ShellCommands.historyCommandId("ls /sdcard/Download/secret"))
        assertEquals(RootShellHistoryStore.CUSTOM_COMMAND, ShellCommands.historyCommandId("ls && cat /tmp/token"))
        assertNull(ShellCommands.command("unknown"))
    }
}
