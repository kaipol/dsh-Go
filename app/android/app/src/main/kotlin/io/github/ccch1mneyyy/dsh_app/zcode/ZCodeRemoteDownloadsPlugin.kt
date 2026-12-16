package io.github.ccch1mneyyy.dsh_app.zcode

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.webkit.CookieManager
import android.webkit.DownloadListener
import android.webkit.URLUtil
import android.webkit.WebView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import io.github.ccch1mneyyy.dsh_app.MainActivity
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.URI
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import javax.net.ssl.HttpsURLConnection

/** Android-only native download listener for the explicitly selected ZCode WebView. */
class ZCodeRemoteDownloadsPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {
    private data class Installed(val id: Long, val view: WebView, val origin: URI) {
        var gestureUntil = 0L
        var busy = false
        var direct: DirectTransfer? = null
    }

    private class DirectTransfer {
        @Volatile var cancelled = false
    }

    private var engine: FlutterPlugin.FlutterPluginBinding? = null
    private var activity: ActivityPluginBinding? = null
    private var channel: MethodChannel? = null
    private var installed: Installed? = null
    private val io: ExecutorService = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val downloads = ZCodeRemoteDownloadService(io) { installed?.busy = false }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        engine = binding
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        detach(installed)
        channel?.setMethodCallHandler(null)
        channel = null
        engine = null
        downloads.close()
        io.shutdownNow()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
        downloads.attach(binding.activity)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity?.removeActivityResultListener(this)
        activity = null
        downloads.attach(null)
        detach(installed)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() = onDetachedFromActivityForConfigChanges()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "attachDownloads" -> result.success(attachDownloads(call))
            "cancelPage" -> {
                stateFor(call)?.let(::cancelTransfer)
                result.success(null)
            }
            "detachDownloads" -> {
                stateFor(call)?.let(::detach)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun attachDownloads(call: MethodCall): Boolean {
        val binding = engine ?: return false
        val id = (call.argument<Any>("webViewId") as? Number)?.toLong() ?: return false
        val start = call.argument<String>("url") ?: return false
        val origin = ZCodeRemoteDownloadPolicy.workspaceUri(start) ?: return false
        val view = runCatching { WebViewFlutterAndroidExternalApi.getWebView(binding, id) }.getOrNull() ?: return false
        val current = view.url
        if (current != null && current != "about:blank") {
            val currentWorkspace = ZCodeRemoteDownloadPolicy.workspaceUri(current) ?: return false
            if (!ZCodeRemoteDownloadPolicy.sameOrigin(origin, currentWorkspace)) return false
        }
        detach(installed)
        val state = Installed(id, view, origin)
        installed = state
        view.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_UP -> state.gestureUntil = SystemClock.elapsedRealtime() + GESTURE_WINDOW_MS
                MotionEvent.ACTION_CANCEL -> state.gestureUntil = 0L
            }
            false
        }
        view.setDownloadListener(DownloadListener { url, userAgent, disposition, mime, length ->
            startDirect(state, url, userAgent, disposition, mime, length)
        })
        return true
    }

    private fun stateFor(call: MethodCall): Installed? {
        val id = (call.argument<Any>("webViewId") as? Number)?.toLong() ?: return null
        return installed?.takeIf { it.id == id }
    }

    /** The URL is checked from the top-level WebView, not from a download callback alone. */
    private fun current(state: Installed): Boolean {
        if (installed !== state || !state.view.isAttachedToWindow || !state.view.isShown || !MainActivity.inForeground) return false
        val page = ZCodeRemoteDownloadPolicy.workspaceUri(state.view.url) ?: return false
        return ZCodeRemoteDownloadPolicy.sameOrigin(state.origin, page)
    }

    private fun consumeGesture(state: Installed): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (now > state.gestureUntil) return false
        state.gestureUntil = 0L
        return true
    }

    private fun startDirect(
        state: Installed,
        rawUrl: String,
        userAgent: String?,
        disposition: String?,
        mime: String?,
        contentLength: Long,
    ) {
        if (!current(state) || state.busy || !consumeGesture(state)) return
        if (!ZCodeRemoteDownloadPolicy.isAttachmentDisposition(disposition)) return
        if (contentLength >= 0 && !ZCodeRemoteDownloadPolicy.withinLimit(contentLength)) {
            toast("A download cannot exceed 128 MiB.")
            return
        }
        val source = ZCodeRemoteDownloadPolicy.httpsUri(rawUrl) ?: return
        val page = ZCodeRemoteDownloadPolicy.workspaceUri(state.view.url) ?: return
        if (!ZCodeRemoteDownloadPolicy.sameOrigin(state.origin, source) ||
            !ZCodeRemoteDownloadPolicy.sameOrigin(page, source)) return
        state.busy = true
        val transfer = DirectTransfer()
        state.direct = transfer
        val cookies = CookieManager.getInstance().getCookie(rawUrl)
        io.execute {
            var temp: File? = null
            val prepared = runCatching {
                temp = File.createTempFile("zcode-remote-", ".part", engine?.applicationContext?.cacheDir)
                fetch(temp!!, source, userAgent, cookies, disposition, mime, contentLength, transfer)
            }.getOrNull()
            main.post {
                if (state.direct !== transfer || !current(state)) {
                    prepared?.file?.delete()
                    temp?.delete()
                    state.direct = null
                    state.busy = false
                    return@post
                }
                state.direct = null
                if (prepared == null) {
                    temp?.delete()
                    state.busy = false
                    toast("The download failed or exceeded 128 MiB.")
                } else {
                    downloads.offer(prepared.file, prepared.name, prepared.mime)
                }
            }
        }
    }

    private fun fetch(
        file: File,
        source: URI,
        userAgent: String?,
        cookies: String?,
        requestedDisposition: String?,
        requestedMime: String?,
        expectedLength: Long,
        transfer: DirectTransfer,
    ): Prepared {
        var current = source
        for (attempt in 0..MAX_REDIRECTS) {
            if (transfer.cancelled) throw IOException("Cancelled")
            val connection = current.toURL().openConnection() as HttpsURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = CONNECT_TIMEOUT_MS
                connection.readTimeout = READ_TIMEOUT_MS
                connection.setRequestProperty("Accept-Encoding", "identity")
                userAgent?.takeIf(String::isNotBlank)?.let { connection.setRequestProperty("User-Agent", it) }
                cookies?.takeIf(String::isNotBlank)?.let { connection.setRequestProperty("Cookie", it) }
                val status = connection.responseCode
                if (status in REDIRECT_CODES) {
                    val location = connection.getHeaderField("Location") ?: throw IOException("Missing redirect")
                    val next = ZCodeRemoteDownloadPolicy.httpsUri(current.resolve(location).toString())
                        ?: throw IOException("Unsafe redirect")
                    if (!ZCodeRemoteDownloadPolicy.sameOrigin(source, next) || attempt == MAX_REDIRECTS) {
                        throw IOException("Unsafe redirect")
                    }
                    current = next
                    continue
                }
                if (status != 200) throw IOException("Unexpected response")
                val encoding = connection.contentEncoding
                if (encoding != null && !encoding.equals("identity", ignoreCase = true)) throw IOException("Unexpected encoding")
                val size = connection.contentLengthLong
                if ((size >= 0 && !ZCodeRemoteDownloadPolicy.withinLimit(size)) ||
                    (expectedLength >= 0 && !ZCodeRemoteDownloadPolicy.withinLimit(expectedLength))) {
                    throw ZCodeRemoteDownloadPolicy.SizeLimitException()
                }
                val actualMime = ZCodeRemoteDownloadPolicy.safeMime(connection.contentType ?: requestedMime)
                if (actualMime == "text/html" || actualMime == "application/xhtml+xml") throw IOException("Not a file")
                val count = connection.inputStream.use { input ->
                    FileOutputStream(file).use { output ->
                        val buffer = ByteArray(ZCodeRemoteDownloadPolicy.CHUNK_BYTES)
                        var total = 0L
                        while (true) {
                            if (transfer.cancelled) throw IOException("Cancelled")
                            val read = input.read(buffer)
                            if (read < 0) break
                            if (read > ZCodeRemoteDownloadPolicy.MAX_BYTES - total) {
                                throw ZCodeRemoteDownloadPolicy.SizeLimitException()
                            }
                            output.write(buffer, 0, read)
                            total += read
                        }
                        total
                    }
                }
                if (size >= 0 && size != count) throw IOException("Incomplete file")
                if (expectedLength >= 0 && expectedLength != count) throw IOException("Incomplete file")
                val headerDisposition = connection.getHeaderField("Content-Disposition")
                val filename = URLUtil.guessFileName(
                    current.toString(), headerDisposition ?: requestedDisposition, actualMime,
                )
                return Prepared(file, ZCodeRemoteDownloadPolicy.safeName(filename), actualMime)
            } finally {
                connection.disconnect()
            }
        }
        throw IOException("Too many redirects")
    }

    private fun cancelTransfer(state: Installed) {
        state.direct?.cancelled = true
        state.direct = null
        state.busy = false
        downloads.cancel()
    }

    private fun detach(state: Installed?) {
        if (state == null) return
        cancelTransfer(state)
        if (installed === state) installed = null
        state.view.setDownloadListener(null)
        state.view.setOnTouchListener(null)
    }

    private fun toast(message: String) {
        val host = activity?.activity ?: return
        if (!host.isFinishing) main.post { android.widget.Toast.makeText(host, message, android.widget.Toast.LENGTH_SHORT).show() }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?): Boolean =
        downloads.onActivityResult(requestCode, resultCode, data)

    private data class Prepared(val file: File, val name: String, val mime: String)

    companion object {
        private const val CHANNEL = "dsh/zcode-remote"
        private const val GESTURE_WINDOW_MS = 5_000L
        private const val CONNECT_TIMEOUT_MS = 15_000
        private const val READ_TIMEOUT_MS = 20_000
        private const val MAX_REDIRECTS = 5
        private val REDIRECT_CODES = setOf(301, 302, 303, 307, 308)
    }
}
