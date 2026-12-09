package com.shomoymoto.app

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Besides hosting Flutter, answers the "Alarm reliability" screen: which phone this is (brands such as Tecno,
 * Infinix and Xiaomi stop background apps and need extra settings), whether battery optimisation is off for the app,
 * and shortcuts to the right system settings pages. Every shortcut returns false instead of throwing when the phone
 * has no such page, so the app can fall back to the generic app-settings screen.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
