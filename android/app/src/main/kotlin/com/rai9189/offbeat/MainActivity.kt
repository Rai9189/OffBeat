package com.rai9189.offbeat

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.content.ActivityNotFoundException
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

// AudioServiceActivity shares the Flutter engine with the background audio
// service, so the app and the notification control the same player.
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var soundChannel: MethodChannel? = null
    private var japaneseChannel: MethodChannel? = null
    private var remuxChannel: MethodChannel? = null
    private var decodeChannel: MethodChannel? = null
    private var installChannel: MethodChannel? = null
    private val installer = ApkInstaller(this)
    private var pendingResult: MethodChannel.Result? = null
    private var pendingWriteResult: MethodChannel.Result? = null
    private var pendingWriteSettings: (() -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The home screen widget, from lib/services/home_widget.dart. Uses the
        // app's context, as the engine (and the music) can outlive this screen.
        val app = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "update") {
                    PlayerWidget.update(
                        app,
                        call.argument<String>("title"),
                        call.argument<String>("artist"),
                        call.argument<String>("cover"),
                        call.argument<Boolean>("playing") ?: false,
                        call.argument<Number>("accent")?.toInt(),
                        call.argument<Number>("onAccent")?.toInt(),
                    )
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        // Used by lib/services/audio_permission.dart.
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAudio" -> result.success(
                        checkSelfPermission(audioPermission()) ==
                            PackageManager.PERMISSION_GRANTED,
                    )
                    "requestAudio" -> requestAudio(result)
                    "listAudio" -> listAudio(result)
                    "requestWrite" -> requestWrite(result)
                    "openUrl" -> {
                        openUrl(call.argument<String>("url")!!)
                        result.success(null)
                    }
                    "saveRingtone" -> saveRingtone(
                        call.argument<String>("path")!!,
                        call.argument<Number>("startMs")!!.toLong(),
                        call.argument<Number>("endMs")!!.toLong(),
                        call.argument<Boolean>("fade")!!,
                        call.argument<String>("title")!!,
                        call.argument<String>("type")!!,
                        call.argument<Boolean>("setDefault")!!,
                        result,
                    )
                    "openSettings" -> {
                        openAppSettings()
                        result.success(null)
                    }
                    // lib/services/audio_permission.dart quitApp(): Dart
                    // ends the process right after this.
                    "quit" -> {
                        finishAndRemoveTask()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // Used by lib/services/sound_effects.dart.
        soundChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SOUND_CHANNEL)
            .apply { setMethodCallHandler(SoundEffects::handle) }
        // Used by lib/services/romanizer.dart.
        japaneseChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, JAPANESE_CHANNEL)
            .apply { setMethodCallHandler(Japanese::handle) }
        // Used by lib/providers/song_editor_provider.dart.
        remuxChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REMUX_CHANNEL)
            .apply { setMethodCallHandler(Remux::handle) }
        // Used by lib/services/natural_vocals_cache.dart.
        decodeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DECODE_CHANNEL)
            .apply { setMethodCallHandler(VocalCodec::handle) }
        // Used by lib/services/update_install.dart.
        installChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INSTALL_CHANNEL)
            .apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "install") {
                        installer.install(call.argument<String>("path")!!, result)
                    } else {
                        result.notImplemented()
                    }
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        soundChannel?.setMethodCallHandler(null)
        soundChannel = null
        japaneseChannel?.setMethodCallHandler(null)
        japaneseChannel = null
        remuxChannel?.setMethodCallHandler(null)
        remuxChannel = null
        decodeChannel?.setMethodCallHandler(null)
        decodeChannel = null
        installChannel?.setMethodCallHandler(null)
        installChannel = null
        installer.dispose()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** READ_MEDIA_AUDIO on Android 13+, READ_EXTERNAL_STORAGE before that. */
    private fun audioPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    /**
     * Paths of every MP3 in Android's media index (all storage volumes).
     * Much faster than walking the storage; runs off the main thread.
     */
    private fun listAudio(result: MethodChannel.Result) {
        Thread {
            try {
                val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
                } else {
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                }
                // DATA is deprecated for writing, but still the file's path.
                @Suppress("DEPRECATION")
                val column = MediaStore.Audio.Media.DATA
                val paths = ArrayList<String>()
                // Every audio file; Dart keeps the kinds it plays (MP3, FLAC, ...).
                contentResolver.query(uri, arrayOf(column), null, null, null)
                    ?.use { cursor ->
                        val index = cursor.getColumnIndexOrThrow(column)
                        while (cursor.moveToNext()) cursor.getString(index)?.let(paths::add)
                    }
                runOnUiThread { result.success(paths) }
            } catch (e: Exception) {
                runOnUiThread { result.error("query", e.message, null) }
            }
        }.start()
    }

    private fun requestAudio(result: MethodChannel.Result) {
        val permission = audioPermission()
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        if (pendingResult != null) {
            result.error("busy", "A permission request is already open", null)
            return
        }
        pendingResult = result
        requestPermissions(arrayOf(permission), REQUEST_AUDIO)
    }

    /**
     * Permission to change and delete any music file: "All files access" on
     * Android 11+, WRITE_EXTERNAL_STORAGE before that.
     */
    private fun hasWriteAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }

    private fun requestWrite(result: MethodChannel.Result) {
        if (hasWriteAccess()) {
            result.success(true)
            return
        }
        if (pendingWriteResult != null) {
            result.error("busy", "A permission request is already open", null)
            return
        }
        pendingWriteResult = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Opens the "All files access" switch for OffBeat; the answer
            // comes back in onActivityResult.
            val intent = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.fromParts("package", packageName, null),
            )
            startActivityForResult(intent, REQUEST_WRITE)
        } else {
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                REQUEST_WRITE,
            )
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQUEST_WRITE -> {
                pendingWriteResult?.success(hasWriteAccess())
                pendingWriteResult = null
            }
            REQUEST_WRITE_SETTINGS -> {
                pendingWriteSettings?.invoke()
                pendingWriteSettings = null
            }
            ApkInstaller.REQUEST -> installer.onAllowed()
        }
    }

    /**
     * Cuts [startMs]–[endMs] out of the song at [path] (RingtoneCutter.kt),
     * saves it in the Ringtones, Notifications or Alarms folder and, with
     * [setDefault], makes it the phone's sound of that [type]. Answers with
     * the folder it went to.
     */
    private fun saveRingtone(
        path: String,
        startMs: Long,
        endMs: Long,
        fade: Boolean,
        title: String,
        type: String,
        setDefault: Boolean,
        result: MethodChannel.Result,
    ) {
        // Decoding and encoding take a few seconds: off the main thread.
        val save = {
            Thread {
                val cut = File(cacheDir, "ringtone_cut.m4a")
                try {
                    RingtoneCutter.cut(path, cut, startMs * 1000, endMs * 1000, fade)
                    val folder = writeRingtone(cut, title, type, setDefault)
                    runOnUiThread { result.success(folder) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("failed", e.message, null) }
                } finally {
                    cut.delete()
                }
            }.start()
        }
        // Changing the default sound needs "Modify system settings".
        if (!setDefault || Settings.System.canWrite(this)) {
            save()
            return
        }
        if (pendingWriteSettings != null) {
            result.error("busy", "A permission request is already open", null)
            return
        }
        pendingWriteSettings = {
            if (Settings.System.canWrite(this)) {
                save()
            } else {
                result.error("denied", "Modify system settings is off", null)
            }
        }
        val intent = Intent(
            Settings.ACTION_MANAGE_WRITE_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )
        startActivityForResult(intent, REQUEST_WRITE_SETTINGS)
    }

    private fun writeRingtone(
        source: File,
        title: String,
        type: String,
        setDefault: Boolean,
    ): String {
        val (folder, flag, ringtoneType) = when (type) {
            "notification" -> Triple(
                Environment.DIRECTORY_NOTIFICATIONS,
                MediaStore.Audio.Media.IS_NOTIFICATION,
                RingtoneManager.TYPE_NOTIFICATION,
            )
            "alarm" -> Triple(
                Environment.DIRECTORY_ALARMS,
                MediaStore.Audio.Media.IS_ALARM,
                RingtoneManager.TYPE_ALARM,
            )
            else -> Triple(
                Environment.DIRECTORY_RINGTONES,
                MediaStore.Audio.Media.IS_RINGTONE,
                RingtoneManager.TYPE_RINGTONE,
            )
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "$title.m4a")
            put(MediaStore.MediaColumns.TITLE, title)
            put(MediaStore.MediaColumns.MIME_TYPE, "audio/mp4")
            put(flag, true)
        }
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val uri: Uri
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Android 10+: MediaStore writes the file; no storage permission.
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            values.put(MediaStore.MediaColumns.IS_PENDING, 1)
            uri = contentResolver.insert(collection, values)
                ?: throw IOException("Android refused the new file")
            contentResolver.openOutputStream(uri)!!.use { out ->
                source.inputStream().use { it.copyTo(out) }
            }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
        } else {
            @Suppress("DEPRECATION")
            val dir = Environment.getExternalStoragePublicDirectory(folder)
            dir.mkdirs()
            val file = source.copyTo(File(dir, "$title.m4a"), overwrite = true)
            @Suppress("DEPRECATION")
            values.put(MediaStore.MediaColumns.DATA, file.absolutePath)
            uri = contentResolver.insert(collection, values)
                ?: throw IOException("Android refused the new file")
        }
        if (setDefault) {
            RingtoneManager.setActualDefaultRingtoneUri(this, ringtoneType, uri)
        }
        @Suppress("DEPRECATION")
        return Environment.getExternalStoragePublicDirectory(folder).absolutePath
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        when (requestCode) {
            REQUEST_AUDIO -> {
                pendingResult?.success(granted)
                pendingResult = null
            }
            REQUEST_WRITE -> {
                pendingWriteResult?.success(granted)
                pendingWriteResult = null
            }
        }
    }

    /** Opens [url] in the browser, e.g. a Google Images search for a cover. */
    private fun openUrl(url: String) {
        try {
            startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse(url))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: ActivityNotFoundException) {
            // No browser installed: nothing to open.
        }
    }

    private fun openAppSettings() {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
    }

    private companion object {
        const val CHANNEL = "offbeat/permissions"
        const val SOUND_CHANNEL = "offbeat/sound"
        const val JAPANESE_CHANNEL = "offbeat/japanese"
        const val REMUX_CHANNEL = "offbeat/remux"
        const val DECODE_CHANNEL = "offbeat/decode"
        const val WIDGET_CHANNEL = "offbeat/widget"
        const val INSTALL_CHANNEL = "offbeat/install"
        const val REQUEST_AUDIO = 4201
        const val REQUEST_WRITE = 4202
        const val REQUEST_WRITE_SETTINGS = 4203
    }
}
