package io.github.ccch1mneyyy.dsh_app.zcode

import java.nio.charset.StandardCharsets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ZCodeRemoteDownloadProtocolTest {
    @Test fun directDownloadsRequireOfficialHttpsOriginAndWorkspacePath() {
        assertNotNull(ZCodeRemoteDownloadPolicy.workspaceUri("https://zcode.z.ai/remote/v3"))
        assertNotNull(ZCodeRemoteDownloadPolicy.workspaceUri("https://ZCODE.CHATGLM.SITE:443/remote/v4/session"))
        assertNotNull(ZCodeRemoteDownloadPolicy.workspaceUri("https://zcode.z.ai/remote/v4?session=token#main"))
        for (url in listOf(
            "http://zcode.z.ai/remote/v4",
            "https://user@zcode.z.ai/remote/v4",
            "https://zcode.z.ai:444/remote/v4",
            "https://zcode.z.ai:443evil/remote/v4",
            "https://zcode.z.ai:/remote/v4",
            "https://zcode.z.ai.evil/remote/v4",
            "https://zcode.z.ai/settings",
            "https://zcode.z.ai/remote/v4evil",
            "https://zcode.z.ai/remote/v4/../settings",
            "https://zcode.z.ai/remote/v4/%2e%2e/settings",
            "https://zcode.z.ai/remote/v4/%2fadmin",
            "https://zcode.z.ai/remote/v4/%5cadmin",
            "https://zcode.z.ai/remote/v4/%252fadmin",
            "https://zcode.z.ai/remote/v4/a%00b",
            "https://zcode.z.ai/remote//v4",
            "https://zcode.z.ai/remote/v4%2Fsession",
        )) assertNull(url, ZCodeRemoteDownloadPolicy.workspaceUri(url))

        assertTrue(ZCodeRemoteDownloadPolicy.sameOrigin(
            ZCodeRemoteDownloadPolicy.httpsUri("https://zcode.z.ai/remote/v4"),
            ZCodeRemoteDownloadPolicy.httpsUri("https://ZCODE.Z.AI:443/download/file.pdf"),
        ))
        assertFalse(ZCodeRemoteDownloadPolicy.sameOrigin(
            ZCodeRemoteDownloadPolicy.httpsUri("https://zcode.z.ai/remote/v4"),
            ZCodeRemoteDownloadPolicy.httpsUri("https://zcode.chatglm.site/file.pdf"),
        ))
        assertNull(ZCodeRemoteDownloadPolicy.httpsUri("https://user@zcode.z.ai/file.pdf"))
        assertNull(ZCodeRemoteDownloadPolicy.httpsUri("http://zcode.z.ai/file.pdf"))
    }

    @Test fun directDownloadMetadataIsSanitizedAndBounded() {
        assertEquals(".._name_.pdf", ZCodeRemoteDownloadPolicy.safeName("../name?.pdf"))
        assertEquals("zcode-file", ZCodeRemoteDownloadPolicy.safeName(".."))
        assertFalse(ZCodeRemoteDownloadPolicy.safeName("bad\u0000name/next").contains('/'))
        val long = ZCodeRemoteDownloadPolicy.safeName("文".repeat(100) + ".pdf")
        assertTrue(long.endsWith(".pdf"))
        assertTrue(long.toByteArray(StandardCharsets.UTF_8).size <= 200)
        assertEquals("application/pdf", ZCodeRemoteDownloadPolicy.safeMime("Application/PDF; charset=binary"))
        assertEquals("application/octet-stream", ZCodeRemoteDownloadPolicy.safeMime("broken"))
        assertTrue(ZCodeRemoteDownloadPolicy.isAttachmentDisposition("attachment; filename=report.pdf"))
        assertFalse(ZCodeRemoteDownloadPolicy.isAttachmentDisposition("inline; filename=report.pdf"))
    }

    @Test fun directDownloadLimitIsExactly128MiBAndUses64KiBCopyChunks() {
        assertEquals(128L * 1024 * 1024, ZCodeRemoteDownloadPolicy.MAX_BYTES)
        assertEquals(64 * 1024, ZCodeRemoteDownloadPolicy.CHUNK_BYTES)
        assertTrue(ZCodeRemoteDownloadPolicy.withinLimit(ZCodeRemoteDownloadPolicy.MAX_BYTES))
        assertFalse(ZCodeRemoteDownloadPolicy.withinLimit(ZCodeRemoteDownloadPolicy.MAX_BYTES + 1))
        assertFalse(ZCodeRemoteDownloadPolicy.withinLimit(-1))
    }
}
