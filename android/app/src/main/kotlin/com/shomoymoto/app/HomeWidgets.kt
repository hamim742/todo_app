package com.shomoymoto.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * Home-screen widgets. The app (lib/services/home_widgets.dart) sends ready-made, translated text for today and
 * tomorrow — task rows, prayer rows with their instants — every time its alarms are re-synced. Here we only pick the
 * right day for the current date, mark the next prayer, and ask to be refreshed at that next prayer and at midnight,
 * so the widgets stay right even if the app isn't opened for a day.
 */
object HomeWidgets {
    private const val PREFS = "shomoymoto_widgets"
    private const val KEY = "data"

    /** Actions MainActivity hands to Flutter (see takeWidgetAction). */
    const val ACTION_PREFIX = "com.shomoymoto.app.WIDGET_"
    const val ACTION_TODAY = ACTION_PREFIX + "today"
    const val ACTION_NEW_TASK = ACTION_PREFIX + "new_task"
    const val ACTION_PRAYER = ACTION_PREFIX + "prayer"

    private val todayRows = listOf(
        Triple(R.id.row0, R.id.row0_time, R.id.row0_title),
        Triple(R.id.row1, R.id.row1_time, R.id.row1_title),
        Triple(R.id.row2, R.id.row2_time, R.id.row2_title),
        Triple(R.id.row3, R.id.row3_time, R.id.row3_title),
        Triple(R.id.row4, R.id.row4_time, R.id.row4_title),
    )
    private val prayerRows = listOf(
        Triple(R.id.prow0, R.id.prow0_label, R.id.prow0_time),
        Triple(R.id.prow1, R.id.prow1_label, R.id.prow1_time),
        Triple(R.id.prow2, R.id.prow2_label, R.id.prow2_time),
        Triple(R.id.prow3, R.id.prow3_label, R.id.prow3_time),
        Triple(R.id.prow4, R.id.prow4_label, R.id.prow4_time),
        Triple(R.id.prow5, R.id.prow5_label, R.id.prow5_time),
    )

    fun save(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
    }

    private fun load(context: Context): JSONObject? = try {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)?.let { JSONObject(it) }
    } catch (e: Exception) {
        null
    }

    private fun dayKey(offsetDays: Int): String {
        val c = Calendar.getInstance()
        c.add(Calendar.DAY_OF_YEAR, offsetDays)
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(c.time)
    }

    private fun nextMidnight(): Long {
        val c = Calendar.getInstance()
        c.add(Calendar.DAY_OF_YEAR, 1)
        c.set(Calendar.HOUR_OF_DAY, 0)
        c.set(Calendar.MINUTE, 0)
        c.set(Calendar.SECOND, 5)
        c.set(Calendar.MILLISECOND, 0)
        return c.timeInMillis
    }

    private fun openApp(context: Context, action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(
            context, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Redraws every widget of both kinds (after the app sent new data). */
    fun refreshAll(context: Context) {
        val m = AppWidgetManager.getInstance(context)
        updateToday(context, m, m.getAppWidgetIds(ComponentName(context, TodayWidgetProvider::class.java)))
        updatePrayer(context, m, m.getAppWidgetIds(ComponentName(context, PrayerWidgetProvider::class.java)))
    }

    // ------------------------------------------------------------------ "Today's tasks"

    fun updateToday(context: Context, m: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val data = load(context)
        val day = data?.optJSONObject("days")?.optJSONObject(dayKey(0))
        val now = System.currentTimeMillis()
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget_today)
            v.setOnClickPendingIntent(R.id.widget_root, openApp(context, ACTION_TODAY, 101))
            v.setOnClickPendingIntent(R.id.add, openApp(context, ACTION_NEW_TASK, 102))
            if (day != null) {
                v.setTextViewText(R.id.header, day.optString("header"))
                v.setTextViewText(R.id.progress, day.optString("progress"))
                v.setTextViewText(R.id.add, data.optString("add", context.getString(R.string.widget_add)))
                val tasks = day.optJSONArray("tasks") ?: JSONArray()
                for ((i, row) in todayRows.withIndex()) {
                    val t = tasks.optJSONObject(i)
                    if (t == null) {
                        v.setViewVisibility(row.first, View.GONE)
                        continue
                    }
                    v.setViewVisibility(row.first, View.VISIBLE)
                    v.setTextViewText(row.second, t.optString("time"))
                    v.setTextViewText(row.third, t.optString("title"))
                    val late = t.optLong("at") in 1 until now
                    v.setTextColor(
                        row.second,
                        context.getColor(if (late) R.color.widget_late else R.color.widget_accent),
                    )
                }
                val empty = tasks.length() == 0
                v.setViewVisibility(R.id.empty, if (empty) View.VISIBLE else View.GONE)
                v.setTextViewText(R.id.empty, day.optString("empty"))
                val more = day.optString("more")
                v.setViewVisibility(R.id.more, if (more.isEmpty()) View.GONE else View.VISIBLE)
                v.setTextViewText(R.id.more, more)
            }
            m.updateAppWidget(id, v)
        }
        scheduleRefresh(context, TodayWidgetProvider::class.java, nextMidnight(), 201)
    }

    // ------------------------------------------------------------------ "Prayer & Ramadan"

    fun updatePrayer(context: Context, m: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val data = load(context)
        val days = data?.optJSONObject("days")
        val today = days?.optJSONObject(dayKey(0))
        val tomorrow = days?.optJSONObject(dayKey(1))
        val now = System.currentTimeMillis()
        var refreshAt = nextMidnight()
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget_prayer)
            v.setOnClickPendingIntent(R.id.widget_root, openApp(context, ACTION_PRAYER, 103))
            if (today != null) {
                v.setTextViewText(R.id.title, today.optString("prayerTitle"))
                val rows = today.optJSONArray("prayers") ?: JSONArray()
                // the next moment: later today, else the first one tomorrow
                var next: JSONObject? = null
                var nextTomorrow = false
                for (i in 0 until rows.length()) {
                    val r = rows.optJSONObject(i) ?: continue
                    if (r.optLong("at") > now) { next = r; break }
                }
                if (next == null) {
                    next = tomorrow?.optJSONArray("prayers")?.optJSONObject(0)
                    nextTomorrow = next != null
                }
                if (next != null) {
                    val prefix = data.optString("nextPrefix") +
                        (if (nextTomorrow) data.optString("tomorrowPrefix") else "")
                    v.setTextViewText(R.id.next, prefix + next.optString("label") + " · " + next.optString("time"))
                    if (next.optLong("at") > now) refreshAt = minOf(refreshAt, next.optLong("at") + 5_000)
                } else {
                    v.setTextViewText(R.id.next, "")
                }
                for ((i, row) in prayerRows.withIndex()) {
                    val r = rows.optJSONObject(i)
                    if (r == null) {
                        v.setViewVisibility(row.first, View.GONE)
                        continue
                    }
                    v.setViewVisibility(row.first, View.VISIBLE)
                    v.setTextViewText(row.second, r.optString("label"))
                    v.setTextViewText(row.third, r.optString("time"))
                    val isNext = !nextTomorrow && next != null && r.optLong("at") == next.optLong("at")
                    v.setInt(row.first, "setBackgroundResource", if (isNext) R.drawable.widget_now_bg else 0)
                    val past = r.optLong("at") <= now
                    v.setTextColor(
                        row.third,
                        context.getColor(if (isNext) R.color.widget_amber else if (past) R.color.widget_white_dim else android.R.color.white),
                    )
                }
            }
            m.updateAppWidget(id, v)
        }
        scheduleRefresh(context, PrayerWidgetProvider::class.java, refreshAt, 202)
    }

    /** One inexact wake-up to redraw (no exact-alarm permission needed; a minute late is fine for a widget). */
    private fun scheduleRefresh(context: Context, provider: Class<*>, at: Long, requestCode: Int) {
        val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, provider))
        val intent = Intent(context, provider)
            .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        val pi = PendingIntent.getBroadcast(
            context, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.set(AlarmManager.RTC, at, pi)
    }
}

class TodayWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        HomeWidgets.updateToday(context, manager, ids)
}

class PrayerWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        HomeWidgets.updatePrayer(context, manager, ids)
}
