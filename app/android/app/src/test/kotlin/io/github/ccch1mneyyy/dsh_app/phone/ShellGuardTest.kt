package io.github.ccch1mneyyy.dsh_app.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ShellGuardTest {
    private var packageLookup: (String) -> ShellPackageInfo? = { packageName ->
        when (packageName) {
            "example.app" -> ShellPackageInfo(installed = true, systemApp = false)
            "android.system" -> ShellPackageInfo(installed = true, systemApp = true)
            "com.tencent.mm" -> ShellPackageInfo(installed = true, systemApp = false, sensitive = true)
            else -> null
        }
    }

    private fun reject(command: String, mode: RootShellMode, policy: ShellCommandPolicy = ShellCommandPolicy.DEFAULT): String? =
        ShellGuard.rejection(command, mode, policy, packageLookup)

    @Test fun originalRejectsCommandsAndHardDenialsRemainModeIndependent() {
        assertEquals("originalMode", reject("id", RootShellMode.ORIGINAL))
        val denied = listOf(
            "dd if=/dev/zero of=/dev/block/userdata",
            "cp /data/local/tmp/image /dev/block/by-name/boot",
            "screencap -p /dev/block/by-name/boot",
            "find /data -delete", "pm clear example.app", "pm uninstall example.app", "reboot",
            "mount -o remount,rw /system", "fastboot flash boot boot.img",
        )
        for (mode in RootShellMode.entries) for (command in denied)
            assertEquals("$mode: $command", "hardDenied", reject(command, mode))
    }

    @Test fun directHardDeniesFindInsideScriptTextInAllModes() {
        val hidden = "python3 -c \"import os; os.system('rm -rf /system')\""
        for (mode in RootShellMode.entries) assertEquals("hardDenied", reject(hidden, mode))
    }

    @Test fun fullChecksWrapperAndInnerCommandsAgainstIndependentFullCatalog() {
        val wrapperOnly = ShellCommandPolicy.DEFAULT.copy(fullAllowed = setOf("env"))
        assertEquals("commandDenied", reject("env apt install package", RootShellMode.FULL, wrapperOnly))
        val bothAllowed = ShellCommandPolicy.DEFAULT.copy(fullAllowed = setOf("env", "ls"))
        assertNull(reject("env ls /sdcard/Download", RootShellMode.FULL, bothAllowed))
        assertEquals("hardDenied", reject("env reboot", RootShellMode.FULL, ShellCommandPolicy.DEFAULT.copy(fullAllowed = setOf("env", "reboot"))))
    }

    @Test fun guardedUsesEditableSafeAllowlistAndRejectsShellSyntax() {
        assertNull(reject("id", RootShellMode.GUARDED))
        assertEquals("commandDenied", reject("settings get secure android_id", RootShellMode.GUARDED))
        val settingsAllowed = ShellCommandPolicy.DEFAULT.copy(safeAllowed = ShellCommandPolicy.DEFAULT.safeAllowed + "settings")
        assertNull(reject("settings get secure android_id", RootShellMode.GUARDED, settingsAllowed))
        assertEquals("unsafeExpansion", reject("cat \$HOME/private", RootShellMode.GUARDED))
        assertNull(reject("ls > /data/local/tmp/x", RootShellMode.GUARDED))
        assertEquals("pathDenied", reject("ls > /system/x", RootShellMode.GUARDED))
        assertEquals("commandDenied", reject("pm list packages", RootShellMode.GUARDED))
    }

    @Test fun fullEnforcesCatalogButDirectPathChecksAreBestEffort() {
        assertEquals("commandDenied", reject("apt install package", RootShellMode.FULL))
        val withApt = ShellCommandPolicy.DEFAULT.copy(fullAllowed = ShellCommandPolicy.DEFAULT.fullAllowed + "apt")
        assertNull(reject("apt install package", RootShellMode.FULL, withApt))
        assertEquals("hardDenied", reject("dd if=/dev/zero of=/dev/block/userdata", RootShellMode.FULL))
        assertEquals("pathDenied", reject("cat /data/local/tmp/../adb/magisk.db", RootShellMode.FULL))
        assertEquals("pathDenied", reject("cat /data/local/tmp/./secret", RootShellMode.FULL))
        assertEquals("pathDenied", reject("cat /data/local/tmp/. /data/local/tmp/file", RootShellMode.FULL))
        assertEquals("pathDenied", reject("cat /data/local/tmp/../adb/magisk.db", RootShellMode.GUARDED))
    }

    @Test fun absoluteSystemBinaryIsAcceptedOnlyForCataloguedProgram() {
        assertNull(reject("/system/bin/ls -l /sdcard/Download", RootShellMode.GUARDED))
        assertEquals("commandDenied", reject("/system/bin/not-a-catalog-command /tmp", RootShellMode.GUARDED))
        assertEquals("invalidCommand", reject("/data/local/tmp/ls /sdcard/Download", RootShellMode.GUARDED))
    }

    @Test fun guardedPathRulesCheckSdcardAppDataAndSystemAppClassification() {
        assertEquals("sdcardDenied", reject("ls /sdcard/Android/data/example.app", RootShellMode.GUARDED))
        val sdcard = ShellCommandPolicy.DEFAULT.copy(sdcardAccessEnabled = true)
        assertNull(reject("ls /sdcard/Download", RootShellMode.GUARDED))
        assertNull(reject("cat /data/user/0/example.app/files/data.txt", RootShellMode.GUARDED))
        assertEquals("systemAppDenied", reject("cat /data/user/0/android.system/files/data.txt", RootShellMode.GUARDED))
        assertEquals("systemAppDenied", reject("cat /data/data/com.tencent.mm/files/data.txt", RootShellMode.GUARDED))
        packageLookup = { null }
        assertEquals("packageUnavailable", reject("cat /data/user/0/example.app/files/data.txt", RootShellMode.GUARDED))
        packageLookup = { name -> ShellPackageInfo(true, name.startsWith("android."), name == "com.tencent.mm") }
        assertEquals("sdcardDenied", reject("ls /storage/emulated/0/DCIM", RootShellMode.GUARDED))
        assertNull(reject("ls /storage/emulated/0/Download", RootShellMode.GUARDED, sdcard))
    }

    @Test fun photoPathsAreReadOnlyAndPackageActionsFailClosedForUnknownOrSystemApps() {
        val safe = ShellCommandPolicy.DEFAULT.copy(
            safeAllowed = ShellCommandPolicy.DEFAULT.safeAllowed + "cat",
            fullAllowed = ShellCommandPolicy.DEFAULT.fullAllowed + "pm",
            sdcardAccessEnabled = true,
        )
        assertEquals("photoDenied", reject("cp /sdcard/DCIM/image.jpg /data/local/tmp/copy.jpg", RootShellMode.GUARDED,
            safe.copy(safeAllowed = safe.safeAllowed + "cp")))
        assertEquals("packageUnavailable", reject("pm enable missing.app", RootShellMode.FULL, safe))
        assertEquals("systemAppDenied", reject("pm disable-user android.system", RootShellMode.FULL, safe))
        assertEquals("systemAppDenied", reject("pm force-stop com.tencent.mm", RootShellMode.FULL, safe))
    }

    @Test fun writeDestinationsMustBeAbsoluteAndStayInsidePermittedRoots() {
        val policy = ShellCommandPolicy.DEFAULT.copy(safeAllowed = ShellCommandPolicy.DEFAULT.safeAllowed + setOf("cp", "mv", "rm", "mkdir", "sort", "logcat", "screencap"))
        for (command in listOf("cp source relative", "mkdir new-dir", "cp source /system/new", "sort -o relative", "logcat -f relative", "screencap -p relative",
            "mv /data/local/tmp/source /system/dest", "mv /system/source /data/local/tmp/dest",
            "rm /data/local/tmp/a /system/b", "mkdir /data/local/tmp/a /system/b"))
            assertEquals(command, "pathDenied", reject(command, RootShellMode.GUARDED, policy))
        assertNull(reject("cp /data/local/tmp/source /data/local/tmp/dest", RootShellMode.GUARDED, policy))
        assertNull(reject("mv /data/local/tmp/source /data/local/tmp/dest", RootShellMode.GUARDED, policy))
        assertNull(reject("rm /data/local/tmp/a /data/local/tmp/b", RootShellMode.GUARDED, policy))
        assertNull(reject("mkdir /data/local/tmp/a /data/local/tmp/b", RootShellMode.GUARDED, policy))
        assertNull(reject("sort -o /data/local/tmp/sorted input", RootShellMode.GUARDED, policy))
        assertEquals("sdcardDenied", reject("sort -o /sdcard/DCIM/result input", RootShellMode.GUARDED, policy))
        assertNull(reject("logcat -f /sdcard/Download/log", RootShellMode.GUARDED, policy))
        assertNull(reject("screencap -p /data/local/tmp/screen.png", RootShellMode.GUARDED, policy))
    }
}
