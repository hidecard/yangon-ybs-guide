package net.arkaryan.ybs_ai

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "net.arkaryan.ybs_ai/wakelock"
        private const val WEAR_CHANNEL = "net.arkaryan.ybs_ai/wear"
        private const val SHARE_CHANNEL = "net.arkaryan.ybs_ai/share"
        private const val ICON_CHANNEL = "net.arkaryan.ybs_ai/app_icon"
        private const val SETTINGS_CHANNEL = "net.arkaryan.ybs_ai/app_settings"
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    acquireWakeLock()
                    result.success(null)
                }
                "release" -> {
                    releaseWakeLock()
                    result.success(null)
                }
                "wakeScreen" -> {
                    wakeScreen()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Wear OS companion sync: push trip state via Data Layer.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WEAR_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "syncTrip" -> {
                    try {
                        val request = PutDataMapRequest.create("/ybs/trip").apply {
                            dataMap.putBoolean(
                                "active", call.argument<Boolean>("active") ?: false
                            )
                            dataMap.putString(
                                "nextStop", call.argument<String>("nextStop") ?: ""
                            )
                            dataMap.putInt(
                                "remaining", call.argument<Int>("remaining") ?: 0
                            )
                            dataMap.putString(
                                "destination",
                                call.argument<String>("destination") ?: ""
                            )
                            // Force delivery even when values repeat.
                            dataMap.putLong("updatedAt", System.currentTimeMillis())
                        }.asPutDataRequest().setUrgent()
                        Wearable.getDataClient(this).putDataItem(request)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("wear_sync_failed", e.message, null)
                    }
                }
                "connectedNodes" -> {
                    Wearable.getNodeClient(this).connectedNodes
                        .addOnSuccessListener { nodes ->
                            result.success(nodes.map { it.displayName })
                        }
                        .addOnFailureListener { e ->
                            result.error("wear_nodes_failed", e.message, null)
                        }
                }
                else -> result.notImplemented()
            }
        }
        // App notification settings (daily-tip permission fallback).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SETTINGS_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openNotificationSettings" -> {
                    try {
                        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            }
                        } else {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            )
                        }
                        startActivity(intent)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("settings_failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // Family share (feature 45): system share sheet, no server.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHARE_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "shareText" -> {
                    try {
                        val text = call.argument<String>("text") ?: ""
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        startActivity(Intent.createChooser(intent, "မိသားစုဆီ ပို့ရန်"))
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("share_failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Launcher icon choices (feature 48): enable exactly one
        // activity-alias. Enable the chosen one FIRST, then disable
        // the others, so the app never has zero launcher entries.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ICON_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setIcon" -> {
                    try {
                        val aliases = mapOf(
                            "amber" to ".MainActivityAmber",
                            "green" to ".MainActivityGreen",
                            "blue" to ".MainActivityBlue"
                        )
                        val chosen = aliases[call.argument<String>("icon")]
                        if (chosen == null) {
                            result.success(false)
                        } else {
                            val pm = packageManager
                            pm.setComponentEnabledSetting(
                                ComponentName(packageName, packageName + chosen),
                                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                                PackageManager.DONT_KILL_APP
                            )
                            for ((_, alias) in aliases) {
                                if (alias != chosen) {
                                    pm.setComponentEnabledSetting(
                                        ComponentName(packageName, packageName + alias),
                                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                                        PackageManager.DONT_KILL_APP
                                    )
                                }
                            }
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        result.error("icon_failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun powerManager(): PowerManager? {
        return getSystemService(Context.POWER_SERVICE) as? PowerManager
    }

    private fun acquireWakeLock() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pm = powerManager() ?: return
            if (wakeLock?.isHeld != true) {
                wakeLock = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "YBSGuide::ArrivalAlert"
                ).apply {
                    setReferenceCounted(false)
                    acquire(6 * 60 * 60 * 1000L) // up to 6h, released on stop
                }
            }
        }
    }

    private fun releaseWakeLock() {
        if (wakeLock?.isHeld == true) {
            try {
                wakeLock?.release()
            } catch (_: Exception) {
            }
        }
        wakeLock = null
    }

    @RequiresApi(Build.VERSION_CODES.M)
    private fun wakeScreen() {
        val pm = powerManager() ?: return
        // Turn the screen on + dismiss the keyguard so the alert is visible.
        val flags =
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                PowerManager.ACQUIRE_CAUSES_WAKEUP or
                PowerManager.ON_AFTER_RELEASE
        val screenLock = pm.newWakeLock(flags, "YBSGuide::WakeScreen")
        screenLock.setReferenceCounted(false)
        screenLock.acquire(5000)
        screenLock.release()
    }
}
