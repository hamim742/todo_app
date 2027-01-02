package com.shomoymoto.app

import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Besides hosting Flutter, answers the "Alarm reliability" screen: which phone this is (brands such as Tecno,
 * Infinix and Xiaomi stop background apps and need extra settings), whether battery optimisation is off for the app,
 * and shortcuts to the right system settings pages. Every shortcut returns false instead of throwing when the phone
 * has no such page, so the app can fall back to the generic app-settings screen.
 *
 * Full-screen alarms: only while an alarm is ringing does the app show over the lock screen (and turn the screen on).
 * The flag is switched on here when the system opens us for a full-screen alarm notification (payload has "fs":1),
 * and switched off again from Flutter as soon as the alarm screen closes — so nobody can browse the app on a locked
 * phone.
 */
class MainActivity : FlutterActivity() {
    /** What a home-screen widget tap asked for ("today", "new_task", "prayer"); Flutter takes it once. */
    private var widgetAction: String? = null
    private val alarmSounds by lazy { AlarmSounds(this) }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (alarmSounds.onActivityResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onPause() {
        alarmSounds.stop() // a preview never keeps ringing after leaving the app
        super.onPause()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isFullScreenAlarm(intent)) showOverLockScreen(true)
        rememberWidgetAction(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isFullScreenAlarm(intent)) showOverLockScreen(true)
        rememberWidgetAction(intent)
    }

    private fun rememberWidgetAction(intent: Intent?) {
        val a = intent?.action ?: return
        if (a.startsWith(HomeWidgets.ACTION_PREFIX)) widgetAction = a.removePrefix(HomeWidgets.ACTION_PREFIX)
    }

    /** flutter_local_notifications opens us with this action and the notification's payload. */
    private fun isFullScreenAlarm(intent: Intent?): Boolean =
        intent?.action == "SELECT_NOTIFICATION" &&
            (intent.getStringExtra("payload") ?: "").contains("\"fs\":1")

    private fun showOverLockScreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
        // keep the screen awake while the alarm is up
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.shomoymoto.app/sounds")
            .setMethodCallHandler { call, result -> alarmSounds.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.shomoymoto.app/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "deviceInfo" -> result.success(
                        mapOf(
                            "manufacturer" to Build.MANUFACTURER,
                            "brand" to Build.BRAND,
                            "model" to Build.MODEL,
                            "sdk" to Build.VERSION.SDK_INT,
                        )
                    )
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    // The system list of apps ("Not optimised" / "Optimised"). It needs no special permission.
                    "openBatterySettings" -> result.success(
                        launch(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    )
                    "openAppNotificationSettings" -> result.success(
                        launch(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        )
                    )
                    "openExactAlarmSettings" -> result.success(
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            launch(
                                Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    Uri.parse("package:$packageName")
                                )
                            )
                    )
                    "openAppSettings" -> result.success(
                        launch(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            )
                        )
                    )
                    "openAutostartSettings" -> result.success(openAutostart())
                    // Android 14+: full-screen alarms need the user's OK unless the store granted it
                    "canUseFullScreenIntent" -> result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                                .canUseFullScreenIntent()
                        } else {
                            true
                        }
                    )
                    // the home-screen widgets' data (JSON, built by lib/services/home_widgets.dart)
                    "updateWidgets" -> {
                        HomeWidgets.save(this, call.arguments as? String ?: "{}")
                        HomeWidgets.refreshAll(this)
                        result.success(true)
                    }
                    "takeWidgetAction" -> {
                        result.success(widgetAction)
                        widgetAction = null
                    }
                    "showOverLockScreen" -> {
                        showOverLockScreen(call.arguments == true)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launch(intent: Intent): Boolean = try {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
        true
    } catch (e: Exception) { // ActivityNotFoundException, SecurityException, ...
        false
    }

    /** The "Autostart" pages of the brands that have one. Names differ between phone models, so we try each in turn. */
    private fun openAutostart(): Boolean {
        val pages = listOf(
            // Xiaomi / Redmi / POCO
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            // Realme / Oppo
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            // Vivo / iQOO
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            // Huawei / Honor
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            // Tecno / Infinix / itel
            "com.transsion.phonemaster" to "com.cyin.himgr.autostart.AutoStartActivity",
        )
        for ((pkg, cls) in pages) {
            if (launch(Intent().setComponent(ComponentName(pkg, cls)))) return true
        }
        return false
    }
}
