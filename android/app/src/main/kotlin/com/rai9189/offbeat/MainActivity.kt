package com.rai9189.offbeat

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.content.ActivityNotFoundException
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity shares the Flutter engine with the background audio
// service, so the app and the notification control the same player.
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingWriteResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Used by lib/services/audio_permission.dart.
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestAudio" -> requestAudio(result)
                    "requestWrite" -> requestWrite(result)
                    "openUrl" -> {
                        openUrl(call.argument<String>("url")!!)
                        result.success(null)
                    }
                    "openSettings" -> {
                        openAppSettings()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** READ_MEDIA_AUDIO on Android 13+, READ_EXTERNAL_STORAGE before that. */
    private fun audioPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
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
        if (requestCode != REQUEST_WRITE) return
        pendingWriteResult?.success(hasWriteAccess())
        pendingWriteResult = null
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
        const val REQUEST_AUDIO = 4201
        const val REQUEST_WRITE = 4202
    }
}
