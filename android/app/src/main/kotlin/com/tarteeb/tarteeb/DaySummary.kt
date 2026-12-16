package com.tarteeb.tarteeb

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * The day at a glance, computed on the phone when it is needed (morning and
 * evening summaries, home-screen widget). Appointments are read live from the
 * phone calendar (read only); tasks and habits come from a snapshot the app
 * writes after every change ([saveSnapshot]).
 */
object DaySummary {
    private const val PREFS = "tarteeb_snapshot"
    private const val KEY = "json"

    fun saveSnapshot(ctx: Context, json: String) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
    }

    private fun snapshot(ctx: Context): JSONObject {
        val raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null) ?: return JSONObject()
        return try {
            JSONObject(raw)
        } catch (e: Exception) {
            JSONObject()
        }
    }

    class Event(val title: String, val begin: Long, val end: Long, val allDay: Boolean, val busy: Boolean)

    class Summary(
        val dayStart: Long,
        val isToday: Boolean,
        val arabic: Boolean,
        val calendarConnected: Boolean,
        val allDay: List<Event>,
        val timed: List<Event>,
        val current: Event?,
        val next: Event?,
        val conflicts: Int,
        val freeMinutes: Int,
        val freeAheadMinutes: Int,
        val tasksDue: Int,
        val tasksOverdue: Int,
        val firstTask: String?,
        val habitsDue: Int,
        val habitsDone: Int,
    )

    private fun iso(c: Calendar): String =
        String.format(Locale.US, "%04d-%02d-%02d", c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))

    private fun canReadCalendar(ctx: Context): Boolean =
        Build.VERSION.SDK_INT < 23 || ctx.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    /** [dayOffset] 0 = today, 1 = tomorrow. */
    fun compute(ctx: Context, dayOffset: Int, now: Long = System.currentTimeMillis()): Summary {
        val snap = snapshot(ctx)
        val arabic = snap.optString("lang", "ar") != "en"
        val availStart = snap.optInt("availStart", 480)
        val availEnd = snap.optInt("availEnd", 1320)

        val day = Calendar.getInstance()
        day.timeInMillis = now
        day.set(Calendar.HOUR_OF_DAY, 0)
        day.set(Calendar.MINUTE, 0)
        day.set(Calendar.SECOND, 0)
        day.set(Calendar.MILLISECOND, 0)
        day.add(Calendar.DAY_OF_MONTH, dayOffset)
        val dayStart = day.timeInMillis
        val next = day.clone() as Calendar
        next.add(Calendar.DAY_OF_MONTH, 1)
        val dayEnd = next.timeInMillis
        val dayIso = iso(day)
        val todayCal = Calendar.getInstance()
        todayCal.timeInMillis = now
        val todayIso = iso(todayCal)
        val isToday = dayOffset == 0

        // Appointments.
        val cals = snap.optJSONArray("cals")
        val ids = ArrayList<Long>()
        if (cals != null) for (i in 0 until cals.length()) ids.add(cals.optLong(i))
        val connected = canReadCalendar(ctx) && ids.isNotEmpty()
        val allDay = ArrayList<Event>()
        val timed = ArrayList<Event>()
        if (connected) {
            val rows = try {
                CalendarBridge.queryInstances(ctx, dayStart - 86_400_000L, dayEnd + 86_400_000L, ids)
            } catch (e: Exception) {
                emptyList()
            }
            val utc = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
            for (r in rows) {
                val b = (r["begin"] as Number).toLong()
                val e = (r["end"] as Number).toLong()
                val isAllDay = r["allDay"] as? Boolean ?: false
                val title = r["title"] as? String ?: ""
                if (isAllDay) {
                    // Stored at UTC midnight: compare calendar dates.
                    utc.timeInMillis = b
                    val first = iso(utc)
                    utc.timeInMillis = maxOf(b, e - 1)
                    val last = iso(utc)
                    if (dayIso >= first && dayIso <= last) allDay.add(Event(title, b, e, true, false))
                } else if (b < dayEnd && e > dayStart) {
                    val availability = (r["availability"] as? Number)?.toInt() ?: 0
                    timed.add(Event(title, b, e, false, availability != 1))
                }
            }
            timed.sortBy { it.begin }
        }

        // Busy time, overlaps, free time.
        fun minuteOf(ms: Long): Int = ((ms - dayStart) / 60_000L).toInt().coerceIn(0, 1440)
        val busy = timed.filter { it.busy }
        var conflicts = 0
        for (i in busy.indices) for (j in i + 1 until busy.size) {
            if (busy[i].begin < busy[j].end && busy[j].begin < busy[i].end) conflicts++
        }
        val intervals = ArrayList(busy.map { Pair(minuteOf(it.begin), minuteOf(it.end)) })
        // Working hours count as busy on work days (0 = Sunday).
        val work = snap.optJSONObject("work")
        if (work != null) {
            val wd = day.get(Calendar.DAY_OF_WEEK) - 1
            val ws = work.optInt("s", 0)
            val we = work.optInt("e", 0)
            if ((work.optInt("mask", 0) shr wd) and 1 == 1 && we > ws) intervals.add(Pair(ws, we))
        }
        intervals.retainAll { it.second > it.first }
        intervals.sortBy { it.first }
        val merged = ArrayList<Pair<Int, Int>>()
        for (x in intervals) {
            if (merged.isNotEmpty() && x.first <= merged.last().second) {
                val l = merged.removeAt(merged.size - 1)
                merged.add(Pair(l.first, maxOf(l.second, x.second)))
            } else {
                merged.add(x)
            }
        }
        val lo = minOf(availStart, availEnd)
        val hi = maxOf(availStart, availEnd)
        val free = ArrayList<Pair<Int, Int>>()
        var cur = lo
        for ((s, e) in merged) {
            if (e <= cur) continue
            if (s >= hi) break
            if (s - cur >= 30) free.add(Pair(cur, s))
            cur = maxOf(cur, e)
        }
        if (hi - cur >= 30) free.add(Pair(cur, hi))
        val freeMinutes = free.sumOf { it.second - it.first }
        val nowMin = if (isToday) ((now - dayStart) / 60_000L).toInt() else -1
        var ahead = 0
        for ((s, e) in free) {
            if (e <= nowMin) continue
            ahead += e - maxOf(s, nowMin)
        }

        var current: Event? = null
        var nextEvent: Event? = null
        if (isToday) {
            for (ev in timed) {
                if (ev.begin <= now && now < ev.end && current == null) current = ev
                if (ev.begin > now && nextEvent == null) nextEvent = ev
            }
        } else {
            nextEvent = timed.firstOrNull()
        }

        // Tasks.
        var due = 0
        var overdue = 0
        var firstTask: String? = null
        var firstTaskMin = Int.MAX_VALUE
        val tasks = snap.optJSONArray("tasks")
        if (tasks != null) for (i in 0 until tasks.length()) {
            val t = tasks.optJSONObject(i) ?: continue
            val d = t.optString("d")
            if (d == dayIso) {
                due++
                val m = t.optInt("m", -1).let { if (it < 0) 2000 else it }
                if (m < firstTaskMin) {
                    firstTaskMin = m
                    firstTask = t.optString("t")
                }
            } else if (isToday && d < todayIso) {
                overdue++
            }
        }

        // Habits.
        var habitsDue = 0
        var habitsDone = 0
        val habits = snap.optJSONArray("habits")
        val dow = day.get(Calendar.DAY_OF_WEEK) - 1
        if (habits != null) for (i in 0 until habits.length()) {
            val h = habits.optJSONObject(i) ?: continue
            if ((h.optInt("mask") shr dow) and 1 != 1) continue
            habitsDue++
            val done = h.optJSONArray("done")
            if (done != null) for (k in 0 until done.length()) if (done.optString(k) == dayIso) habitsDone++
        }

        return Summary(
            dayStart, isToday, arabic, connected, allDay, timed, current, nextEvent, conflicts,
            freeMinutes, if (isToday) ahead else freeMinutes, due, overdue, firstTask, habitsDue, habitsDone,
        )
    }

    // ------------------------------------------------------------ wording

    fun time(ms: Long, arabic: Boolean): String {
        val c = Calendar.getInstance()
        c.timeInMillis = ms
        val h24 = c.get(Calendar.HOUR_OF_DAY)
        val m = c.get(Calendar.MINUTE)
        val h = if (h24 % 12 == 0) 12 else h24 % 12
        val suffix = if (arabic) (if (h24 < 12) "ص" else "م") else (if (h24 < 12) "AM" else "PM")
        return "⁦" + String.format(Locale.US, "%d:%02d", h, m) + " " + suffix + "⁩"
    }

    fun duration(m: Int, arabic: Boolean): String {
        val h = m / 60
        val r = m % 60
        if (!arabic) {
            if (h == 0) return "$r min"
            return if (r == 0) "$h h" else "$h h $r min"
        }
        fun hours(n: Int) = when (n) { 1 -> "ساعة"; 2 -> "ساعتين"; else -> "$n ساعات" }
        fun mins(n: Int) = when {
            n == 1 -> "دقيقة"
            n == 2 -> "دقيقتين"
            n <= 10 -> "$n دقائق"
            else -> "$n دقيقة"
        }
        if (h == 0) return mins(r)
        if (r == 0) return hours(h)
        if (r == 30) return "${hours(h)} ونص"
        return "${hours(h)} و${mins(r)}"
    }

    fun weekday(ms: Long, arabic: Boolean): String =
        SimpleDateFormat("EEEE", if (arabic) Locale("ar") else Locale.ENGLISH).format(ms)

    private fun count(n: Int, arabic: Boolean, one: String, two: String, many: String, en: String): String =
        if (!arabic) "$n $en${if (n == 1) "" else "s"}" else when (n) {
            1 -> one
            2 -> two
            in 3..10 -> "$n $many"
            else -> "$n $one"
        }

    /** Title and text of the morning (today) or evening (tomorrow) summary. */
    fun briefing(ctx: Context, morning: Boolean): Pair<String, String> {
        val s = compute(ctx, if (morning) 0 else 1)
        val ar = s.arabic
        val lines = ArrayList<String>()
        val events = s.allDay.size + s.timed.size
        val first = s.timed.firstOrNull { !morning || it.end > System.currentTimeMillis() }
        if (!s.calendarConnected) {
            // Without the calendar only tasks are known.
        } else if (events == 0) {
            lines.add(if (ar) (if (morning) "ما عندك مواعيد اليوم." else "ما عندك مواعيد بكرة.") else "No appointments.")
        } else {
            val n = count(events, ar, "موعد واحد", "موعدين", "مواعيد", "appointment")
            val head = if (ar) "عندك $n" else "You have $n"
            lines.add(
                if (first != null) {
                    if (ar) "$head، أولها ${time(first.begin, ar)} ${first.title}." else "$head; first at ${time(first.begin, ar)}: ${first.title}."
                } else "$head."
            )
        }
        if (s.conflicts > 0) {
            lines.add(if (ar) "انتبه: فيه ${count(s.conflicts, ar, "تعارض واحد", "تعارضين", "تعارضات", "overlap")} بين المواعيد." else "Heads up: ${count(s.conflicts, ar, "", "", "", "overlap")}.")
        }
        if (s.calendarConnected) {
            lines.add(if (ar) "وقتك الفاضي: ${duration(s.freeMinutes, ar)}." else "Free time: ${duration(s.freeMinutes, ar)}.")
        }
        if (s.tasksDue > 0) {
            val t = if (ar) "مهام ${if (morning) "اليوم" else "بكرة"}: ${s.tasksDue}" else "Tasks due: ${s.tasksDue}"
            lines.add(if (s.firstTask != null) "$t (${s.firstTask}${if (s.tasksDue > 1) (if (ar) "…" else "…") else ""})." else "$t.")
        }
        if (s.tasksOverdue > 0) lines.add(if (ar) "متأخرة: ${s.tasksOverdue}." else "Overdue: ${s.tasksOverdue}.")
        if (morning && s.habitsDue > 0) {
            lines.add(if (ar) "عاداتك اليوم: ${s.habitsDue}." else "Habits today: ${s.habitsDue}.")
        }
        if (!morning) {
            // What is left today.
            val today = compute(ctx, 0)
            if (today.tasksDue > 0) lines.add(if (ar) "باقي من مهام اليوم: ${today.tasksDue}." else "Still open today: ${today.tasksDue}.")
        }
        if (lines.isEmpty()) lines.add(if (ar) "يومك فاضي. افتح ترتيب وخطط له." else "Nothing planned. Open Tarteeb to plan.")
        val title = if (ar) {
            if (morning) "صباح الخير — يومك ${weekday(s.dayStart, ar)}" else "بكرة ${weekday(s.dayStart, ar)}"
        } else {
            if (morning) "Good morning — your ${weekday(s.dayStart, ar)}" else "Tomorrow, ${weekday(s.dayStart, ar)}"
        }
        return Pair(title, lines.joinToString("\n"))
    }
}
