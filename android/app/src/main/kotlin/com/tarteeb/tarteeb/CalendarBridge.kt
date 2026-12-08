package com.tarteeb.tarteeb

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.provider.CalendarContract
import java.util.TimeZone

/**
 * Android Calendar Provider access.
 *
 * SAFETY RULE (inherited from OneTap 0.2.1): this class never updates or
 * deletes an existing event. The only write is [insertEvent], which creates a
 * new event. Changing, moving or cancelling an event is always done by the
 * person in the calendar app's own editor ([openEvent]).
 * test/calendar_safety_test.dart checks this file for update/delete calls.
 */
object CalendarBridge {

    fun listCalendars(ctx: Context): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.ACCOUNT_TYPE,
            CalendarContract.Calendars.CALENDAR_COLOR,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
            CalendarContract.Calendars.VISIBLE,
            CalendarContract.Calendars.IS_PRIMARY,
        )
        ctx.contentResolver.query(CalendarContract.Calendars.CONTENT_URI, projection, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val access = c.getInt(5)
                out.add(
                    mapOf(
                        "id" to c.getLong(0),
                        "name" to (c.getString(1) ?: ""),
                        "account" to (c.getString(2) ?: ""),
                        "accountType" to (c.getString(3) ?: ""),
                        "color" to c.getInt(4),
                        "writable" to (access >= CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR),
                        "visible" to (c.getInt(6) == 1),
                        "primary" to (!c.isNull(7) && c.getInt(7) == 1),
                    )
                )
            }
        }
        return out
    }

    /** Occurrences between [from] and [to] (epoch ms) in the given calendars. */
    fun queryInstances(ctx: Context, from: Long, to: Long, calendarIds: List<Long>): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        if (calendarIds.isEmpty() || to <= from) return out
        val builder = CalendarContract.Instances.CONTENT_URI.buildUpon()
        ContentUris.appendId(builder, from)
        ContentUris.appendId(builder, to)
        val projection = arrayOf(
            CalendarContract.Instances.EVENT_ID,
            CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END,
            CalendarContract.Instances.TITLE,
            CalendarContract.Instances.ALL_DAY,
            CalendarContract.Instances.CALENDAR_ID,
            CalendarContract.Instances.EVENT_LOCATION,
            CalendarContract.Instances.RRULE,
            CalendarContract.Instances.ORIGINAL_ID,
            CalendarContract.Instances.AVAILABILITY,
            CalendarContract.Instances.STATUS,
            CalendarContract.Instances.DISPLAY_COLOR,
        )
        val placeholders = calendarIds.joinToString(",") { "?" }
        val selection = "${CalendarContract.Instances.CALENDAR_ID} IN ($placeholders)"
        val args = calendarIds.map { it.toString() }.toTypedArray()
        ctx.contentResolver.query(builder.build(), projection, selection, args, "${CalendarContract.Instances.BEGIN} ASC")?.use { c ->
            while (c.moveToNext()) {
                val status = if (c.isNull(10)) 0 else c.getInt(10)
                if (status == CalendarContract.Events.STATUS_CANCELED) continue
                val rrule = c.getString(7)
                val originalId = if (c.isNull(8)) 0L else c.getLong(8)
                out.add(
                    mapOf(
                        "eventId" to c.getLong(0),
                        "begin" to c.getLong(1),
                        "end" to c.getLong(2),
                        "title" to (c.getString(3) ?: ""),
                        "allDay" to (c.getInt(4) == 1),
                        "calendarId" to c.getLong(5),
                        "location" to (c.getString(6) ?: ""),
                        "recurring" to (!rrule.isNullOrEmpty() || originalId > 0L),
                        "availability" to (if (c.isNull(9)) 0 else c.getInt(9)),
                        "color" to (if (c.isNull(11)) 0 else c.getInt(11)),
                    )
                )
            }
        }
        return out
    }

    /**
     * Creates a new event. Returns its id, or throws. Recurring events use
     * DURATION and RRULE (the provider rejects DTEND for them).
     */
    fun insertEvent(ctx: Context, args: Map<*, *>): Long {
        val calendarId = (args["calendarId"] as Number).toLong()
        val start = (args["start"] as Number).toLong()
        val end = (args["end"] as Number).toLong()
        val allDay = args["allDay"] as? Boolean ?: false
        val rrule = args["rrule"] as? String
        val values = ContentValues()
        values.put(CalendarContract.Events.CALENDAR_ID, calendarId)
        values.put(CalendarContract.Events.TITLE, args["title"] as? String ?: "")
        val location = args["location"] as? String
        if (!location.isNullOrBlank()) values.put(CalendarContract.Events.EVENT_LOCATION, location)
        values.put(CalendarContract.Events.DTSTART, start)
        values.put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
        values.put(
            CalendarContract.Events.EVENT_TIMEZONE,
            if (allDay) "UTC" else TimeZone.getDefault().id
        )
        if (rrule.isNullOrEmpty()) {
            values.put(CalendarContract.Events.DTEND, end)
        } else {
            values.put(CalendarContract.Events.RRULE, rrule)
            val durMs = end - start
            values.put(
                CalendarContract.Events.DURATION,
                if (allDay) "P${maxOf(1L, durMs / 86_400_000L)}D" else "PT${maxOf(1L, durMs / 60_000L)}M"
            )
        }
        values.put(CalendarContract.Events.HAS_ALARM, 0)
        val uri = ctx.contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
            ?: throw IllegalStateException("insert returned null")
        return ContentUris.parseId(uri)
    }

    /** Reads one event back (for verification). Null if missing or deleted. */
    fun readEvent(ctx: Context, id: Long): Map<String, Any?>? {
        val projection = arrayOf(
            CalendarContract.Events._ID,
            CalendarContract.Events.CALENDAR_ID,
            CalendarContract.Events.TITLE,
            CalendarContract.Events.DTSTART,
            CalendarContract.Events.RRULE,
            CalendarContract.Events.ALL_DAY,
            CalendarContract.Events.DELETED,
        )
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, id)
        ctx.contentResolver.query(uri, projection, null, null, null)?.use { c ->
            if (!c.moveToFirst()) return null
            if (!c.isNull(6) && c.getInt(6) == 1) return null
            return mapOf(
                "id" to c.getLong(0),
                "calendarId" to c.getLong(1),
                "title" to (c.getString(2) ?: ""),
                "start" to c.getLong(3),
                "rrule" to (c.getString(4) ?: ""),
                "allDay" to (c.getInt(5) == 1),
            )
        }
        return null
    }

    /** Ids of events with this calendar, title and start (to resolve an unknown outcome). */
    fun findEvents(ctx: Context, calendarId: Long, title: String, start: Long): List<Long> {
        val out = ArrayList<Long>()
        val selection = "${CalendarContract.Events.CALENDAR_ID} = ? AND ${CalendarContract.Events.TITLE} = ? AND " +
            "${CalendarContract.Events.DTSTART} = ? AND ${CalendarContract.Events.DELETED} = 0"
        ctx.contentResolver.query(
            CalendarContract.Events.CONTENT_URI,
            arrayOf(CalendarContract.Events._ID),
            selection,
            arrayOf(calendarId.toString(), title, start.toString()),
            null
        )?.use { c ->
            while (c.moveToNext()) out.add(c.getLong(0))
        }
        return out
    }

    /** Opens the calendar app's own editor (or viewer) on an existing event. */
    fun openEvent(activity: Activity, id: Long, begin: Long, end: Long, edit: Boolean): Boolean {
        val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, id)
        val actions = if (edit) listOf(Intent.ACTION_EDIT, Intent.ACTION_VIEW) else listOf(Intent.ACTION_VIEW)
        for (action in actions) {
            val i = Intent(action).setData(uri)
                .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, begin)
                .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, end)
            try {
                activity.startActivity(i)
                return true
            } catch (e: ActivityNotFoundException) {
                // try the next action
            } catch (e: SecurityException) {
                // try the next action
            }
        }
        return false
    }

    /** Opens the calendar app's "new event" screen prefilled (nothing is saved by us). */
    fun openInsertEditor(activity: Activity, args: Map<*, *>): Boolean {
        val i = Intent(Intent.ACTION_INSERT).setData(CalendarContract.Events.CONTENT_URI)
            .putExtra(CalendarContract.Events.TITLE, args["title"] as? String ?: "")
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, (args["start"] as Number).toLong())
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, (args["end"] as Number).toLong())
            .putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, args["allDay"] as? Boolean ?: false)
        val rrule = args["rrule"] as? String
        if (!rrule.isNullOrEmpty()) i.putExtra(CalendarContract.Events.RRULE, rrule)
        val location = args["location"] as? String
        if (!location.isNullOrBlank()) i.putExtra(CalendarContract.Events.EVENT_LOCATION, location)
        return try {
            activity.startActivity(i)
            true
        } catch (e: Exception) {
            false
        }
    }
}
