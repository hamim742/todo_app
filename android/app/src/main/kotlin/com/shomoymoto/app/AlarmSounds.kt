package com.shomoymoto.app

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The alarm-tone picker: the phone's own alarm tones and ringtones, a preview, and "a song from my files".
 *
 * A notification's sound is played by the system, not by us, so a picked song is copied into the phone's shared
 * Alarms folder (MediaStore), where the system can always read it. Apps may add their own media there without any
 * permission from Android 10; older phones only offer the built-in tones.
 */
class AlarmSounds(private val activity: Activity) {
    private var playing: Ringtone? = null
    private var picking: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "list" -> result.success(
                mapOf("tones" to tones(), "canPickFile" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q))
            )
            "play" -> {
                play(call.arguments as? String)
                result.success(true)
            }
            "stop" -> {
                stop()
                result.success(true)
            }
            "pickFile" -> pickFile(result)
            else -> result.notImplemented()
        }
    }

    /** Alarm tones first, then ringtones (many people like to wake up to one). */
    private fun tones(): List<Map<String, String>> {
        val out = LinkedHashMap<String, String>()
        for (type in listOf(RingtoneManager.TYPE_ALARM, RingtoneManager.TYPE_RINGTONE)) {
            try {
                val manager = RingtoneManager(activity)
                manager.setType(type)
                val cursor = manager.cursor
                while (cursor.moveToNext()) {
                    val title = cursor.getString(RingtoneManager.TITLE_COLUMN_INDEX) ?: continue
                    val uri = manager.getRingtoneUri(cursor.position)?.toString() ?: continue
                    out.putIfAbsent(uri, title)
                }
            } catch (_: Exception) { // some phones refuse one of the lists
            }
        }
        return out.map { mapOf("uri" to it.key, "title" to it.value) }
    }

    fun stop() {
        playing?.stop()
        playing = null
    }

    private fun play(uri: String?) {
        stop()
        try {
            val target = if (uri == null) RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM) else Uri.parse(uri)
            val tone = RingtoneManager.getRingtone(activity, target) ?: return
            tone.audioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            tone.play()
            playing = tone
        } catch (_: Exception) {
        }
    }

    private fun pickFile(result: MethodChannel.Result) {
        stop()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || picking != null) {
            result.success(null)
            return
        }
        picking = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("audio/*")
            activity.startActivityForResult(intent, REQUEST)
        } catch (_: Exception) {
            picking = null
            result.success(null)
        }
    }

    /** Returns true when the result belonged to the file picker. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = picking ?: return true
        picking = null
        val source = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (source == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(null)
            return true
        }
        // copying a song takes a moment: keep it off the UI thread
        Thread {
            val copied = try {
                copyToAlarms(source)
            } catch (_: Exception) {
                mapOf("error" to "failed")
            }
            Handler(Looper.getMainLooper()).post { result.success(copied) }
        }.start()
        return true
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    private fun copyToAlarms(source: Uri): Map<String, String> {
        val resolver = activity.contentResolver
        var name = "alarm"
        var size = 0L
        resolver.query(source, null, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val s = c.getColumnIndex(OpenableColumns.SIZE)
                if (n >= 0) name = c.getString(n) ?: name
                if (s >= 0) size = c.getLong(s)
            }
        }
        if (size > MAX_BYTES) return mapOf("error" to "too_big")
        val title = name.substringBeforeLast('.').ifBlank { name }
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val folder = Environment.DIRECTORY_ALARMS + "/Gochano Life/"

        // picked before: use the copy that is already there
        resolver.query(
            collection,
            arrayOf(MediaStore.Audio.Media._ID),
            "${MediaStore.Audio.Media.DISPLAY_NAME}=? AND ${MediaStore.Audio.Media.RELATIVE_PATH}=?",
            arrayOf(name, folder),
            null,
        )?.use { c ->
            if (c.moveToFirst()) {
                val uri = android.content.ContentUris.withAppendedId(collection, c.getLong(0))
                return mapOf("uri" to uri.toString(), "title" to title)
            }
        }

        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, name)
            put(MediaStore.Audio.Media.MIME_TYPE, resolver.getType(source) ?: "audio/mpeg")
            put(MediaStore.Audio.Media.RELATIVE_PATH, folder)
            put(MediaStore.Audio.Media.IS_ALARM, 1)
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        val target = resolver.insert(collection, values) ?: return mapOf("error" to "failed")
        try {
            resolver.openInputStream(source).use { input ->
                resolver.openOutputStream(target).use { output ->
                    requireNotNull(input).copyTo(requireNotNull(output))
                }
            }
        } catch (e: Exception) {
            resolver.delete(target, null, null)
            throw e
        }
        resolver.update(target, ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }, null, null)
        return mapOf("uri" to target.toString(), "title" to title)
    }

    private companion object {
        const val REQUEST = 7311
        const val MAX_BYTES = 20L * 1024 * 1024
    }
}
