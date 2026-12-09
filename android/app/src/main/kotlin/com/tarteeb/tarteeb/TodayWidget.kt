package com.tarteeb.tarteeb

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews
import java.util.Calendar

/**
 * Home-screen widget «يومي»: what is on now / next, free time left and tasks
 * due, plus two buttons that open quick add (by voice or by typing).
 * Read only: it never changes appointments or tasks.
 */
class TodayWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) updateAll(context)
    }

    companion object {
        const val ACTION_REFRESH = "com.tarteeb.tarteeb.WIDGET_REFRESH"
        const val EXTRA_ACTION = "tarteeb_action"

        private fun launch(ctx: Context, action: String, code: Int): PendingIntent {
            val i = Intent(ctx, MainActivity::class.java)
                .putExtra(EXTRA_ACTION, action)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            return PendingIntent.getActivity(ctx, code, i, flags)
        }

        fun updateAll(ctx: Context) {
            val manager = AppWidgetManager.getInstance(ctx)
            val ids = manager.getAppWidgetIds(ComponentName(ctx, TodayWidget::class.java))
            if (ids.isEmpty()) return
            val now = System.currentTimeMillis()
            val s = try {
                DaySummary.compute(ctx, 0, now)
            } catch (e: Exception) {
                null
            }
            val ar = s?.arabic ?: true
            val views = RemoteViews(ctx.packageName, R.layout.widget_today)

            val title = (if (ar) "يومي · " else "My day · ") + DaySummary.weekday(now, ar)
            views.setTextViewText(R.id.w_title, title)

            val next: String
            val line: String
            if (s == null) {
                next = if (ar) "افتح ترتيب" else "Open Tarteeb"
                line = ""
            } else {
                next = when {
                    !s.calendarConnected -> if (ar) "اربط تقويمك من ترتيب" else "Connect your calendar in Tarteeb"
                    s.current != null -> (if (ar) "الحين: " else "Now: ") + s.current.title +
                        (if (ar) " · لين " else " · until ") + DaySummary.time(s.current.end, ar)
                    s.next != null -> (if (ar) "التالي " else "Next ") + DaySummary.time(s.next.begin, ar) + " · " + s.next.title
                    else -> if (ar) "ما باقي مواعيد اليوم" else "No more appointments today"
                }
                val parts = ArrayList<String>()
                if (s.calendarConnected) {
                    parts.add((if (ar) "فاضي " else "Free ") + DaySummary.duration(s.freeAheadMinutes, ar))
                }
                if (s.tasksDue > 0) parts.add((if (ar) "مهام " else "Tasks ") + s.tasksDue)
                if (s.tasksOverdue > 0) parts.add((if (ar) "متأخرة " else "Overdue ") + s.tasksOverdue)
                if (s.conflicts > 0) parts.add((if (ar) "تعارض " else "Overlaps ") + s.conflicts)
                if (s.habitsDue > 0) parts.add((if (ar) "عادات " else "Habits ") + "${s.habitsDone}/${s.habitsDue}")
                line = parts.joinToString(" · ")
            }
            views.setTextViewText(R.id.w_next, next)
            views.setTextViewText(R.id.w_line, line)
            views.setTextViewText(R.id.w_speak, if (ar) "🎤 تكلّم" else "🎤 Speak")
            views.setTextViewText(R.id.w_add, if (ar) "＋ اكتب" else "＋ Type")
            views.setOnClickPendingIntent(R.id.w_root, launch(ctx, "myday", 7201))
            views.setOnClickPendingIntent(R.id.w_speak, launch(ctx, "listen", 7202))
            views.setOnClickPendingIntent(R.id.w_add, launch(ctx, "capture", 7203))
            manager.updateAppWidget(ids, views)

            scheduleRefresh(ctx, s, now)
        }

        /** Refreshes when "now / next" changes, and at midnight. Inexact on purpose. */
        private fun scheduleRefresh(ctx: Context, s: DaySummary.Summary?, now: Long) {
            val midnight = Calendar.getInstance()
            midnight.timeInMillis = now
            midnight.set(Calendar.HOUR_OF_DAY, 0)
            midnight.set(Calendar.MINUTE, 0)
            midnight.set(Calendar.SECOND, 0)
            midnight.set(Calendar.MILLISECOND, 0)
            midnight.add(Calendar.DAY_OF_MONTH, 1)
            var at = midnight.timeInMillis
            if (s != null) {
                s.current?.let { at = minOf(at, it.end) }
                s.next?.let { at = minOf(at, it.begin) }
            }
            at = maxOf(at + 30_000L, now + 60_000L)
            val i = Intent(ctx, TodayWidget::class.java).setAction(ACTION_REFRESH)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getBroadcast(ctx, 7210, i, flags)
            val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.set(AlarmManager.RTC, at, pi)
        }
    }
}
