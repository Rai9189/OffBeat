package com.rai9189.offbeat

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Hands a downloaded APK to Android's own installer, which asks the user
 * and checks that it is signed like the OffBeat that runs. Used by
 * lib/services/update_install.dart.
 */
class ApkInstaller(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null
    private var path: String? = null
    private var receiver: BroadcastReceiver? = null

    fun install(path: String, result: MethodChannel.Result) {
        // A new try replaces one the user walked away from.
        finish { it.success(false) }
        pending = result
        this.path = path
        if (allowed()) {
            commit()
        } else {
            // "Install unknown apps" for OffBeat; back in onAllowed.
            activity.startActivityForResult(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.fromParts("package", activity.packageName, null),
                ),
                REQUEST,
            )
        }
    }

    /** The user came back from the "Install unknown apps" switch. */
    fun onAllowed() {
        if (pending == null) return
        if (allowed()) {
            commit()
        } else {
            finish { it.error("denied", "Install unknown apps is off", null) }
        }
    }

    fun dispose() = finish { it.success(false) }

    private fun allowed(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            activity.packageManager.canRequestPackageInstalls()

    private fun commit() {
        val apk = File(path!!)
        // Before Android can answer.
        listen()
        // Copying 100 MB takes a moment: off the main thread.
        Thread {
            try {
                val installer = activity.packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(
                    PackageInstaller.SessionParams.MODE_FULL_INSTALL,
                )
                params.setAppPackageName(activity.packageName)
                params.setSize(apk.length())
                val id = installer.createSession(params)
                installer.openSession(id).use { session ->
                    session.openWrite("offbeat", 0, apk.length()).use { out ->
                        apk.inputStream().use { it.copyTo(out, 1 shl 20) }
                        session.fsync(out)
                    }
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        // Android writes its answer into the intent.
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            PendingIntent.FLAG_MUTABLE
                        } else {
                            0
                        }
                    val answer = PendingIntent.getBroadcast(
                        activity,
                        id,
                        Intent(ACTION).setPackage(activity.packageName),
                        flags,
                    )
                    session.commit(answer.intentSender)
                }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    finish { it.error("failed", e.message, null) }
                }
            }
        }.start()
    }

    private fun listen() {
        if (receiver != null) return
        val heard = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = answered(intent)
        }
        receiver = heard
        val filter = IntentFilter(ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(heard, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(heard, filter)
        }
    }

    private fun answered(intent: Intent) {
        val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )
        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val ask = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                if (ask == null) {
                    finish { it.error("failed", "Android gave no question", null) }
                } else {
                    activity.startActivity(ask)
                }
            }
            PackageInstaller.STATUS_SUCCESS -> finish { it.success(true) }
            PackageInstaller.STATUS_FAILURE_ABORTED -> finish { it.success(false) }
            else -> finish {
                it.error(
                    "failed",
                    intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE),
                    null,
                )
            }
        }
    }

    private fun finish(answer: (MethodChannel.Result) -> Unit) {
        receiver?.let(activity::unregisterReceiver)
        receiver = null
        pending?.let(answer)
        pending = null
    }

    companion object {
        const val REQUEST = 4204
        private const val ACTION = "com.rai9189.offbeat.INSTALL_ANSWER"
    }
}
