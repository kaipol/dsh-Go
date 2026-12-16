package io.github.ccch1mneyyy.dsh_app.zcode

import java.net.URI
import java.net.URLDecoder
import java.nio.charset.StandardCharsets
import java.util.Locale

/** URL and file metadata rules shared by the native ZCode download path. */
internal object ZCodeRemoteDownloadPolicy {
    const val MAX_BYTES = 128L * 1024 * 1024
    const val CHUNK_BYTES = 64 * 1024
    private const val MAX_NAME_BYTES = 200
    private const val DEFAULT_NAME = "zcode-file"
    private val unsafeName = Regex("""[\p{Cntrl}\p{Cf}/\\<>:"|?*]""")
    private val mimePattern = Regex("^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$")
    private val hosts = setOf("zcode.z.ai", "zcode.chatglm.site")

    fun workspaceUri(raw: String?): URI? {
        val uri = parseHttps(raw) ?: return null
        if (!hosts.contains(uri.host.lowercase(Locale.ROOT))) return null
        val host = uri.host.lowercase(Locale.ROOT)
        if (!uri.rawAuthority.equals(host, ignoreCase = true) &&
            !uri.rawAuthority.equals("$host:443", ignoreCase = true)) return null
        val rawPath = uri.rawPath ?: ""
        if (rawPath.any { it.code < 0x20 || it.code in 0x7f..0x9f } ||
            Regex("%(?:2f|5c|25)", RegexOption.IGNORE_CASE).containsMatchIn(rawPath)) return null
        if (!rawPath.startsWith("/")) return null
        val segments = rawPath.substring(1).split('/')
        if (segments.size < 2 || segments[0] != "remote" || segments[1] !in setOf("v3", "v4") ||
            segments.drop(1).dropLast(1).any(String::isEmpty)) return null
        val decoded = runCatching { segments.map { URLDecoder.decode(it.replace("+", "%2B"), "UTF-8") } }.getOrNull()
            ?: return null
        if (decoded.any {
                it == "." || it == ".." || it.contains('/') || it.contains('\\') ||
                    it.any { ch -> ch.code < 0x20 || ch.code in 0x7f..0x9f }
            }) return null
        return uri
    }

    fun sameOrigin(first: URI?, second: URI?): Boolean {
        if (first == null || second == null) return false
        return first.host.equals(second.host, ignoreCase = true) && effectivePort(first) == effectivePort(second)
    }

    fun httpsUri(raw: String?): URI? = parseHttps(raw)

    fun withinLimit(size: Long): Boolean = size >= 0 && size <= MAX_BYTES

    fun safeName(raw: String?): String {
        if (raw == null) return DEFAULT_NAME
        var name = unsafeName.replace(raw, "_").trim().trimEnd('.', ' ')
        if (name.isEmpty()) return DEFAULT_NAME
        if (name.toByteArray(StandardCharsets.UTF_8).size <= MAX_NAME_BYTES) return name
        val dot = name.lastIndexOf('.')
        val extension = if (dot > 0 && name.length - dot <= 16) name.substring(dot) else ""
        var budget = MAX_NAME_BYTES - extension.toByteArray(StandardCharsets.UTF_8).size
        var end = 0
        while (end < name.length) {
            val next = end + Character.charCount(name.codePointAt(end))
            val bytes = name.substring(end, next).toByteArray(StandardCharsets.UTF_8).size
            if (budget - bytes < 0) break
            budget -= bytes
            end = next
        }
        name = name.substring(0, end) + extension
        return name.ifEmpty { DEFAULT_NAME }
    }

    fun safeMime(raw: String?): String {
        val mime = raw?.substringBefore(';')?.trim()?.lowercase(Locale.ROOT) ?: ""
        return if (mime.length <= 127 && mimePattern.matches(mime)) mime else "application/octet-stream"
    }

    fun isAttachmentDisposition(raw: String?): Boolean =
        raw?.substringBefore(';')?.trim()?.equals("attachment", ignoreCase = true) == true

    private fun parseHttps(raw: String?): URI? {
        if (raw == null) return null
        val uri = runCatching { URI(raw) }.getOrNull() ?: return null
        val host = uri.host?.lowercase(Locale.ROOT) ?: return null
        if (!uri.scheme.equals("https", ignoreCase = true) || uri.isOpaque || uri.rawUserInfo != null ||
            (uri.port != -1 && uri.port != 443) ||
            (!uri.rawAuthority.equals(host, ignoreCase = true) && !uri.rawAuthority.equals("$host:443", ignoreCase = true))) {
            return null
        }
        return uri
    }

    private fun effectivePort(uri: URI) = if (uri.port == -1) 443 else uri.port

    class SizeLimitException : Exception()
}
