package dev.daymark.daymark

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.temporal.ChronoUnit
import java.util.UUID

object DaymarkSurface {
    const val CHANNEL = "dev.daymark.app/platform"
    const val ACTION = "dev.daymark.daymark.SURFACE"
    private const val PREFS = "daymark_widget"
    private const val TIMER = "focus_timer"
    private const val COMPLETE = "focus_complete"
    private const val SILENT = "focus_complete_silent"
    private const val LIVE = 21
    private const val DONE = 22
    private const val FLAGS = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    private val fields = listOf("title", "phase", "task", "taskId", "habit", "habitId", "deadline", "deadlineDate", "event")
    private val kinds = arrayOf(TodayWidget::class.java, FocusWidget::class.java, HabitWidget::class.java, DeadlineWidget::class.java, CalendarWidget::class.java)

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun label(context: Context, ja: String, en: String): String {
        val config = context.resources.configuration
        return if (prefs(context).getBoolean("japanese", config.locales[0].language == "ja")) ja else en
    }

    fun action(context: Context, action: String, code: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).setAction(ACTION)
            .putExtra("daymarkAction", action).putExtra("surfaceNonce", actionNonce(context))
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(context, code, intent, FLAGS)
    }

    private fun actionNonce(context: Context): String {
        val state = prefs(context)
        return state.getString("surfaceNonce", null) ?: UUID.randomUUID().toString().also {
            state.edit().putString("surfaceNonce", it).apply()
        }
    }

    fun verifiedAction(context: Context, intent: Intent): String? =
        if (intent.action == ACTION && intent.getStringExtra("surfaceNonce") == actionNonce(context))
            intent.getStringExtra("daymarkAction") else null

    private fun alarm(context: Context): PendingIntent =
        PendingIntent.getBroadcast(context, DONE, Intent(context, FocusAlarm::class.java), FLAGS)

    fun update(context: Context, data: Map<*, *>) {
        val state = prefs(context)
        val active = data["active"] == true
        val running = data["running"] == true
        val down = data["countdown"] == true
        val seconds = (data["seconds"] as? Number)?.toLong() ?: 0L
        val version = (data["version"] as? Number)?.toLong() ?: 0L
        val unchanged = version == state.getLong("version", -1) && active == state.getBoolean("active", false)
        if (!unchanged && state.getBoolean("running", false) && state.getBoolean("down", false) &&
            state.getLong("base", Long.MAX_VALUE) <= SystemClock.elapsedRealtime() + 800) complete(context)
        val base = if (unchanged) state.getLong("base", 0) else
            SystemClock.elapsedRealtime() + if (down) seconds * 1000 else -seconds * 1000
        val edit = state.edit().putBoolean("japanese", data["japanese"] == true)
            .putBoolean("active", active).putBoolean("running", running).putBoolean("down", down)
            .putBoolean("sound", data["sound"] == true).putBoolean("notify", data["notify"] == true)
            .putLong("version", version).putLong("base", base).putLong("seconds", seconds)
        fields.forEach { edit.putString(it, data[it] as? String) }
        edit.apply()
        refreshWidgets(context)
        val manager = context.getSystemService(AlarmManager::class.java)
        val notifications = context.getSystemService(NotificationManager::class.java)
        manager.cancel(alarm(context))
        if (active && allowed(context) && data["notify"] == true) {
            channels(context)
            val title = (data["title"] as? String).orEmpty().ifEmpty { label(context, "集中タイマー", "Focus timer") }
            val notification = builder(context, TIMER)
                .setContentTitle(title).setContentIntent(action(context, "open", 131)).setOngoing(true).setOnlyAlertOnce(true)
                .setContentText(phase(context)).setUsesChronometer(running)
                .setWhen(System.currentTimeMillis() + (base - SystemClock.elapsedRealtime()))
                .setChronometerCountDown(down)
                .addAction(Notification.Action.Builder(null, label(context, if (running) "一時停止" else "再開", if (running) "Pause" else "Resume"),
                    action(context, if (running) "pause" else "resume", 132)).build())
                .addAction(Notification.Action.Builder(null, label(context, "終了", "End"), action(context, "end", 133)).build())
            notifications.notify(LIVE, notification.build())
            if (running && down && base >= SystemClock.elapsedRealtime()) {
                manager.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, base, alarm(context))
            }
        } else {
            notifications.cancel(LIVE)
        }
    }

    private fun allowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun channels(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val notifications = context.getSystemService(NotificationManager::class.java)
        notifications.createNotificationChannel(NotificationChannel(TIMER, label(context, "タイマー実行中", "Running timer"), NotificationManager.IMPORTANCE_LOW))
        notifications.createNotificationChannel(NotificationChannel(COMPLETE, label(context, "タイマー終了", "Timer completed"), NotificationManager.IMPORTANCE_DEFAULT))
        notifications.createNotificationChannel(NotificationChannel(SILENT, label(context, "タイマー終了（無音）", "Timer completed (silent)"), NotificationManager.IMPORTANCE_LOW))
    }

    @Suppress("DEPRECATION")
    private fun builder(context: Context, channel: String): Notification.Builder =
        (if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel) else Notification.Builder(context))
          .setSmallIcon(R.drawable.ic_daymark_notify).setVisibility(Notification.VISIBILITY_PRIVATE)

    fun complete(context: Context) {
        val state = prefs(context)
        val version = state.getLong("version", -1)
        if (!state.getBoolean("notify", false) || !allowed(context) || version < 0 ||
            version == state.getLong("notifiedVersion", -1)) return
        state.edit().putLong("notifiedVersion", version).apply()
        channels(context)
        val channel = if (state.getBoolean("sound", true)) COMPLETE else SILENT
        context.getSystemService(NotificationManager::class.java).notify(DONE, builder(context, channel)
            .setContentTitle(label(context, "タイマーが終了しました", "Timer finished")).setAutoCancel(true)
            .setContentIntent(action(context, "open", 134)).build())
    }

    fun clear(context: Context) {
        prefs(context).edit().clear().apply()
        context.getSystemService(AlarmManager::class.java).cancel(alarm(context))
        context.getSystemService(NotificationManager::class.java).apply { cancel(LIVE); cancel(DONE) }
        refreshWidgets(context)
    }

    private fun phase(context: Context): String = when (prefs(context).getString("phase", "")) {
        "longBreak" -> label(context, "長い休憩", "Long break")
        "shortBreak" -> label(context, "短い休憩", "Short break")
        else -> label(context, "集中", "Focus")
    }

    private fun refreshWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        kinds.forEachIndexed { index, kind ->
            val ids = manager.getAppWidgetIds(ComponentName(context, kind))
            for (id in ids) widget(context, manager, id, index)
        }
    }

    fun widget(context: Context, manager: AppWidgetManager, id: Int, kind: Int) {
        val data = prefs(context)
        val view = RemoteViews(context.packageName, R.layout.daymark_widget)
        val japanese = arrayOf("今日のタスク", "集中タイマー", "今日の習慣", "締切", "今日の予定")
        val english = arrayOf("Today’s tasks", "Focus timer", "Today’s habits", "Deadlines", "Today’s schedule")
        val active = data.getBoolean("active", false)
        val running = data.getBoolean("running", false)
        val field = arrayOf("task", "title", "habit", "deadline", "event")[kind]
        val value = data.getString(field, null)
        val content = when {
            kind == 1 -> if (active) value.orEmpty().ifEmpty { phase(context) } else label(context, "タイマー停止中", "Timer stopped")
            kind == 3 && value != null -> {
                val days = try {
                    ChronoUnit.DAYS.between(LocalDate.now(), LocalDateTime.parse(data.getString("deadlineDate", "")).toLocalDate())
                } catch (_: Exception) { null }
                if (days != null && days >= 0) "$value · D−$days" else value
            }
            else -> value ?: label(context, "項目なし", "No items")
        }
        view.setTextViewText(R.id.widget_title, label(context, japanese[kind], english[kind]))
        view.setTextViewText(R.id.widget_text, content)
        view.setViewVisibility(R.id.widget_clock, if (kind == 1 && active && running) View.VISIBLE else View.GONE)
        view.setViewVisibility(R.id.widget_manual, if (kind == 1 && active && !running) View.VISIBLE else View.GONE)
        if (kind == 1 && active && running) {
            view.setChronometerCountDown(R.id.widget_clock, data.getBoolean("down", false))
            view.setChronometer(R.id.widget_clock, data.getLong("base", SystemClock.elapsedRealtime()), null, true)
        } else if (kind == 1 && active) {
            val seconds = data.getLong("seconds", 0L)
            view.setTextViewText(R.id.widget_manual, "%02d:%02d".format(seconds / 60, seconds % 60))
        }
        val main: Pair<String, String>? = when (kind) {
            0 -> data.getString("taskId", null)?.let { "task:$it" to label(context, "完了", "Complete") }
            1 -> if (active) (if (running) "pause" else "resume") to label(context, if (running) "一時停止" else "再開", if (running) "Pause" else "Resume") else null
            2 -> data.getString("habitId", null)?.let { "habit:$it" to label(context, "達成", "Complete") }
            else -> null
        }
        val aux = when (kind) {
            0 -> "quick" to label(context, "追加", "Add")
            1 -> if (active) "end" to label(context, "終了", "End") else null
            else -> null
        }
        for ((i, item) in listOf(main, aux).withIndex()) {
            val button = if (i == 0) R.id.widget_primary else R.id.widget_secondary
            view.setViewVisibility(button, if (item == null) View.GONE else View.VISIBLE)
            if (item != null) {
                view.setTextViewText(button, item.second)
                view.setOnClickPendingIntent(button, action(context, item.first, id * 10 + i + 1))
            }
        }
        view.setOnClickPendingIntent(R.id.widget_title, action(context, "open", id * 10))
        manager.updateAppWidget(id, view)
    }
}

class FocusAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = DaymarkSurface.complete(context)
}
open class DaymarkWidget(private val kind: Int) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) DaymarkSurface.widget(context, manager, id, kind)
    }
}
class TodayWidget : DaymarkWidget(0)
class FocusWidget : DaymarkWidget(1)
class HabitWidget : DaymarkWidget(2)
class DeadlineWidget : DaymarkWidget(3)
class CalendarWidget : DaymarkWidget(4)
