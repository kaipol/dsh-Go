package io.github.ccch1mneyyy.dsh_app.zcode

import android.app.Activity
import android.app.AlertDialog
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import android.widget.Toast
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.io.OutputStream
import java.util.concurrent.ExecutorService

/** Foreground, user-confirmed file destinations for ZCode workspace downloads. */
internal class ZCodeRemoteDownloadService(
    private val io: ExecutorService,
    private val completed: () -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private var activity: Activity? = null
    private var dialog: AlertDialog? = null
    private var pending: Pending? = null

    fun attach(activity: Activity?) {
        this.activity = activity
    }

    fun offer(file: File, rawName: String?, rawMime: String?) {
        val host = activity
        if (host == null || host.isFinishing || file.length() > ZCodeRemoteDownloadPolicy.MAX_BYTES) {
            file.delete()
            completed()
            return
        }
        if (pending != null) {
            file.delete()
            return
        }
        val details = details(rawName, rawMime)
        val item = Pending(file, details.first, details.second)
        pending = item
        val choices = AlertDialog.Builder(host)
            .setTitle("Save download")
            .setMessage(item.name)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            choices.setPositiveButton("Save to Downloads") { _, _ -> saveDownloads(item) }
                .setNeutralButton("Choose location") { _, _ -> chooseLocation(item) }
        } else {
            choices.setPositiveButton("Choose location") { _, _ -> chooseLocation(item) }
        }
        dialog = choices.setNegativeButton("Cancel") { _, _ -> finish(item, null) }
            .setOnCancelListener { finish(item, null) }
            .create()
        dialog?.show()
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_SAVE) return false
        val item = pending ?: return true
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null || destination.scheme != "content") {
            finish(item, null)
            return true
        }
        io.execute {
            val savedName = runCatching {
                val resolver = activity?.contentResolver ?: throw IOException("No resolver")
                resolver.openOutputStream(destination, "w")?.use { output -> copy(item.file, output) }
                    ?: throw IOException("No destination stream")
                displayName(destination) ?: item.name
            }.getOrNull()
            main.post { finish(item, savedName) }
        }
        return true
    }

    fun cancel() {
        val item = pending ?: return
        pending = null
        dialog?.setOnCancelListener(null)
        dialog?.dismiss()
        dialog = null
        item.file.delete()
        completed()
    }

    fun close() {
        dialog?.dismiss()
        dialog = null
        pending?.file?.delete()
        pending = null
        activity = null
    }

    private fun saveDownloads(item: Pending) {
        val host = activity ?: return finish(item, null)
        io.execute {
            var uri: Uri? = null
            val savedName = runCatching {
                val resolver = host.contentResolver
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, item.name)
                    put(MediaStore.Downloads.MIME_TYPE, item.mime)
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/ZCode Remote")
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                uri = resolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values)
                    ?: throw IOException("No Downloads collection")
                resolver.openOutputStream(uri!!, "w")?.use { output -> copy(item.file, output) }
                    ?: throw IOException("No destination stream")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                if (resolver.update(uri!!, values, null, null) != 1) throw IOException("Cannot publish download")
                displayName(uri!!) ?: item.name
            }.getOrNull()
            if (savedName == null) uri?.let { runCatching { host.contentResolver.delete(it, null, null) } }
            main.post { finish(item, savedName) }
        }
    }

    private fun chooseLocation(item: Pending) {
        val host = activity
        if (host == null) return finish(item, null)
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(item.mime)
            .putExtra(Intent.EXTRA_TITLE, item.name)
        try {
            host.startActivityForResult(intent, REQUEST_SAVE)
        } catch (_: RuntimeException) {
            finish(item, null)
        }
    }

    private fun finish(item: Pending, savedName: String?) {
        if (pending != item) return
        pending = null
        dialog = null
        item.file.delete()
        val host = activity
        if (savedName != null && host != null && !host.isFinishing) {
            val shown = ZCodeRemoteDownloadPolicy.safeName(savedName)
            Toast.makeText(host, "Saved: $shown", Toast.LENGTH_LONG).show()
        }
        completed()
    }

    private fun displayName(uri: Uri): String? = runCatching {
        val resolver = activity?.contentResolver ?: return null
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    }.getOrNull()

    private fun details(rawName: String?, rawMime: String?): Pair<String, String> {
        val name = ZCodeRemoteDownloadPolicy.safeName(rawName)
        var mime = ZCodeRemoteDownloadPolicy.safeMime(rawMime)
        if (mime == "application/octet-stream") {
            val extension = name.substringAfterLast('.', "").lowercase()
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)?.let { mime = ZCodeRemoteDownloadPolicy.safeMime(it) }
        }
        return name to mime
    }

    private fun copy(file: File, output: OutputStream) {
        if (file.length() > ZCodeRemoteDownloadPolicy.MAX_BYTES) throw ZCodeRemoteDownloadPolicy.SizeLimitException()
        FileInputStream(file).use { input ->
            val buffer = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                if (count > ZCodeRemoteDownloadPolicy.MAX_BYTES - total) throw ZCodeRemoteDownloadPolicy.SizeLimitException()
                output.write(buffer, 0, count)
                total += count
            }
        }
    }

    private data class Pending(val file: File, val name: String, val mime: String)

    companion object {
        const val REQUEST_SAVE = 0x5A43
    }
}
