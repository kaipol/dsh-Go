package io.github.ccch1mneyyy.dsh_app.speech

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** One read-aloud PCM stream at a time on `dsh/speech` (lib/speech/speech_audio.dart). */
class SpeechPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var methods: MethodChannel
    private lateinit var context: Context
    private val main = Handler(Looper.getMainLooper())
    private val audio by lazy { context.getSystemService(AudioManager::class.java) }

    private var stream: PcmStream? = null
    private var focus: AudioFocusRequest? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        stream?.stop()
        stream = null
        abandonFocus()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> result.success(open(call))
            "write" -> {
                val id = call.argument<String>("id")
                val bytes = call.argument<ByteArray>("bytes")
                val current = stream
                result.success(if (current != null && current.id == id && bytes != null) current.write(bytes) else -1L)
            }
            "waiting" -> {
                val current = stream
                result.success(if (current != null && current.id == call.argument<String>("id")) current.waiting() else -1L)
            }
            "end" -> {
                val current = stream
                if (current != null && current.id == call.argument<String>("id")) current.end()
                result.success(null)
            }
            "stop" -> {
                stream?.stop()
                result.success(null)
            }
            "duck" -> {
                val current = stream
                if (current != null && current.id == call.argument<String>("id")) {
                    current.duck(call.argument<Boolean>("on") == true)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun open(call: MethodCall): Boolean {
        val id = call.argument<String>("id") ?: return false
        val rate = call.argument<Int>("rate") ?: 24000
        val levels = call.argument<Boolean>("levels") == true
        stream?.stop()
        val next = PcmStream(id, rate, levels, main, streamListener)
        if (!next.open()) return false
        stream = next
        if (!requestFocus()) {
            next.stop()
            stream = null
            return false
        }
        return true
    }

    private val streamListener = object : PcmStream.Listener {
        override fun onStart(stream: PcmStream) = send("play", "what" to "start", "id" to stream.id)
        override fun onLevel(stream: PcmStream, value: Double) = send("playLevel", "id" to stream.id, "value" to value)
        override fun onDone(stream: PcmStream) = ended(stream, "done")
        override fun onStopped(stream: PcmStream) = ended(stream, "stopped")
        override fun onError(stream: PcmStream, reason: String) = ended(stream, "error")
    }

    private fun ended(current: PcmStream, what: String) {
        if (stream === current) {
            stream = null
            abandonFocus()
        }
        send("play", "what" to what, "id" to current.id)
    }

    private fun requestFocus(): Boolean {
        val am = audio ?: return true
        val request = focus ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            .setOnAudioFocusChangeListener { change ->
                if (change == AudioManager.AUDIOFOCUS_LOSS || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) {
                    main.post { stream?.stop() }
                }
            }
            .build()
            .also { focus = it }
        return am.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun abandonFocus() {
        val request = focus ?: return
        focus = null
        runCatching { audio?.abandonAudioFocusRequest(request) }
    }

    private fun send(type: String, vararg fields: Pair<String, Any?>) {
        val args = HashMap<String, Any?>()
        args["type"] = type
        for ((key, value) in fields) args[key] = value
        main.post { runCatching { methods.invokeMethod("event", args) } }
    }

    private companion object {
        private const val CHANNEL = "dsh/speech"
    }
}
