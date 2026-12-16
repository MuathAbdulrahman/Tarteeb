package com.tarteeb.tarteeb

import android.accounts.Account
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.os.Bundle
import android.provider.CalendarContract
import java.util.TimeZone

/**
 * Two-way sync with the ONE calendar the person chose for Tarteeb's tasks and
 * habits (normally a Google calendar named «ترتيب»).
 *
 * SAFETY RULE: every change or deletion first checks, with
 * [requireInSyncCalendar], that the event belongs to that calendar. Events in
 * any other calendar are never changed or deleted. CalendarBridge.kt keeps its
 * own insert-only rule for everything else.
 * test/calendar_test.dart checks this file.
 */
object CalendarSync {

    private fun requireInSyncCalendar(ctx: Context, calendarId: Long, eventId: Long) {
        if (calendarId <= 0L) throw IllegalStateException("no sync calendar")
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
        ctx.contentResolver.query(uri, arrayOf(CalendarContract.Events.CALENDAR_ID), null, null, null)?.use { c ->
            if (c.moveToFirst() && c.getLong(0) == calendarId) return
        }
        throw IllegalStateException("event is not in the sync calendar")
    }

    /** Main events (not changed single occurrences) of [calendarId], with their first alarm. */
    fun list(ctx: Context, calendarId: Long): List<Map<String, Any?>> {
        val out = ArrayList<MutableMap<String, Any?>>()
        val projection = arrayOf(
            CalendarContract.Events._ID,
            CalendarContract.Events.TITLE,
            CalendarContract.Events.DESCRIPTION,
            CalendarContract.Events.DTSTART,
            CalendarContract.Events.ALL_DAY,
            CalendarContract.Events.RRULE,
            CalendarContract.Events.STATUS,
            CalendarContract.Events.ORIGINAL_ID,
        )
        val sel = "${CalendarContract.Events.CALENDAR_ID} = ? AND ${CalendarContract.Events.DELETED} = 0"
        ctx.contentResolver.query(
            CalendarContract.Events.CONTENT_URI, projection, sel, arrayOf(calendarId.toString()), null
        )?.use { c ->
            while (c.moveToNext()) {
                if (!c.isNull(7) && c.getString(7).isNotEmpty()) continue
                if (!c.isNull(6) && c.getInt(6) == CalendarContract.Events.STATUS_CANCELED) continue
                out.add(
                    mutableMapOf<String, Any?>(
                        "id" to c.getLong(0),
                        "title" to (c.getString(1) ?: ""),
                        "description" to (c.getString(2) ?: ""),
                        "start" to c.getLong(3),
                        "allDay" to (c.getInt(4) == 1),
                        "rrule" to (c.getString(5) ?: ""),
                        "alarm" to null,
                    )
                )
            }
        }
        // Alarms, in chunks to keep the query short.
        val byId = out.associateBy { it["id"] as Long }
        for (chunk in byId.keys.chunked(200)) {
            val ph = chunk.joinToString(",") { "?" }
            ctx.contentResolver.query(
                CalendarContract.Reminders.CONTENT_URI,
                arrayOf(CalendarContract.Reminders.EVENT_ID, CalendarContract.Reminders.MINUTES),
                "${CalendarContract.Reminders.EVENT_ID} IN ($ph)",
                chunk.map { it.toString() }.toTypedArray(),
                null
            )?.use { c ->
                while (c.moveToNext()) {
                    val e = byId[c.getLong(0)] ?: continue
                    val m = c.getInt(1)
                    if (m < 0) continue
                    val cur = e["alarm"] as Int?
                    if (cur == null || m < cur) e["alarm"] = m
                }
            }
        }
        return out
    }

    private fun values(args: Map<*, *>): ContentValues {
        val start = (args["start"] as Number).toLong()
        val end = (args["end"] as Number).toLong()
        val allDay = args["allDay"] as? Boolean ?: false
        val rrule = args["rrule"] as? String
        val v = ContentValues()
        v.put(CalendarContract.Events.TITLE, args["title"] as? String ?: "")
        v.put(CalendarContract.Events.DESCRIPTION, args["description"] as? String ?: "")
        v.put(CalendarContract.Events.DTSTART, start)
        v.put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
        v.put(CalendarContract.Events.EVENT_TIMEZONE, if (allDay) "UTC" else TimeZone.getDefault().id)
        if (rrule.isNullOrEmpty()) {
            v.putNull(CalendarContract.Events.RRULE)
            v.putNull(CalendarContract.Events.DURATION)
            v.put(CalendarContract.Events.DTEND, end)
        } else {
            v.put(CalendarContract.Events.RRULE, rrule)
            v.putNull(CalendarContract.Events.DTEND)
            val durMs = end - start
            v.put(
                CalendarContract.Events.DURATION,
                if (allDay) "P${maxOf(1L, durMs / 86_400_000L)}D" else "PT${maxOf(1L, durMs / 60_000L)}M"
            )
        }
        v.put(CalendarContract.Events.HAS_ALARM, if (args["alarm"] is Number) 1 else 0)
        return v
    }

    private fun addAlarm(ctx: Context, eventId: Long, args: Map<*, *>) {
        val alarm = (args["alarm"] as? Number)?.toInt() ?: return
        val r = ContentValues()
        r.put(CalendarContract.Reminders.EVENT_ID, eventId)
        r.put(CalendarContract.Reminders.MINUTES, alarm)
        r.put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
        ctx.contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, r)
    }

    /** Creates an event in the sync calendar. */
    fun insert(ctx: Context, args: Map<*, *>): Long {
        val calendarId = (args["calendarId"] as Number).toLong()
        if (calendarId <= 0L) throw IllegalStateException("no sync calendar")
        val v = values(args)
        v.put(CalendarContract.Events.CALENDAR_ID, calendarId)
        val uri = ctx.contentResolver.insert(CalendarContract.Events.CONTENT_URI, v)
            ?: throw IllegalStateException("insert returned null")
        val id = ContentUris.parseId(uri)
        addAlarm(ctx, id, args)
        return id
    }

    /** Changes an event of the sync calendar (and replaces its alarms). */
    fun update(ctx: Context, args: Map<*, *>) {
        val calendarId = (args["calendarId"] as Number).toLong()
        val eventId = (args["eventId"] as Number).toLong()
        requireInSyncCalendar(ctx, calendarId, eventId)
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
        ctx.contentResolver.update(uri, values(args), null, null)
        ctx.contentResolver.delete(
            CalendarContract.Reminders.CONTENT_URI,
            "${CalendarContract.Reminders.EVENT_ID} = ?",
            arrayOf(eventId.toString())
        )
        addAlarm(ctx, eventId, args)
    }

    /** Deletes an event of the sync calendar. */
    fun delete(ctx: Context, calendarId: Long, eventId: Long) {
        requireInSyncCalendar(ctx, calendarId, eventId)
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
        ctx.contentResolver.delete(uri, null, null)
    }

    /** Asks the account (e.g. Google) to sync this calendar now. */
    fun requestRefresh(ctx: Context, calendarId: Long): Boolean {
        ctx.contentResolver.query(
            ContentUris.withAppendedId(CalendarContract.Calendars.CONTENT_URI, calendarId),
            arrayOf(CalendarContract.Calendars.ACCOUNT_NAME, CalendarContract.Calendars.ACCOUNT_TYPE),
            null, null, null
        )?.use { c ->
            if (!c.moveToFirst()) return false
            val name = c.getString(0) ?: return false
            val type = c.getString(1) ?: return false
            if (type == CalendarContract.ACCOUNT_TYPE_LOCAL) return false
            val extras = Bundle()
            extras.putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
            extras.putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
            ContentResolver.requestSync(Account(name, type), CalendarContract.AUTHORITY, extras)
            return true
        }
        return false
    }
}
