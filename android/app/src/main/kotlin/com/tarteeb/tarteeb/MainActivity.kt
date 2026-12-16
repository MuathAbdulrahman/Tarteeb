package com.tarteeb.tarteeb

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "tarteeb/native"
        private const val REQ_NOTIF = 7102
        private const val REQ_CREATE_DOC = 7103
        private const val REQ_OPEN_DOC = 7104
        private const val REQ_CAL = 7105
        private const val REQ_SPEECH = 7106
        private const val PERM_PREFS = "tarteeb_perm_asked"
        private const val MAX_DOC_BYTES = 30 * 1024 * 1024
    }

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingNotif: MethodChannel.Result? = null
    private var pendingCal: MethodChannel.Result? = null
    private var pendingSpeech: MethodChannel.Result? = null
    private var pendingCreate: MethodChannel.Result? = null
    private var pendingCreateBytes: ByteArray? = null
    private var pendingOpen: MethodChannel.Result? = null

    private var channel: MethodChannel? = null

    /** Widget button that opened the app ("listen", "capture", "myday"), until Dart takes it. */
    private var pendingAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result -> handle(call, result) }
        Notifications.ensureChannels(this)
        pendingAction = intent?.getStringExtra(TodayWidget.EXTRA_ACTION)
        pendingShare = sharedText(intent)
    }

    /** Text shared from another app (share sheet or text-selection menu). */
    private var pendingShare: String? = null

    private fun sharedText(i: Intent?): String? {
        if (i == null) return null
        val t = when (i.action) {
            Intent.ACTION_SEND -> {
                val subject = i.getStringExtra(Intent.EXTRA_SUBJECT)
                val text = i.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
                listOfNotNull(subject, text).filter { it.isNotBlank() }.joinToString("\n")
            }
            Intent.ACTION_PROCESS_TEXT -> i.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            else -> null
        }
        return t?.trim()?.take(2000)?.ifEmpty { null }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val shared = sharedText(intent)
        if (shared != null) {
            val c = channel
            if (c == null) pendingShare = shared else c.invokeMethod("sharedText", shared)
            return
        }
        val action = intent.getStringExtra(TodayWidget.EXTRA_ACTION) ?: return
        val ch = channel
        if (ch == null) {
            pendingAction = action
        } else {
            ch.invokeMethod("launchAction", action)
        }
    }

    /** Tells Dart when calendar data changes (e.g. Google Calendar synced) while the app is open. */
    private val calObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) {
            channel?.invokeMethod("calendarChanged", null)
        }
    }
    private var observing = false

    override fun onResume() {
        super.onResume()
        if (!observing && granted(Manifest.permission.READ_CALENDAR)) {
            try {
                contentResolver.registerContentObserver(CalendarContract.Events.CONTENT_URI, true, calObserver)
                observing = true
            } catch (e: Exception) {
                // no live updates; the app still syncs when opened
            }
        }
    }

    override fun onPause() {
        if (observing) {
            contentResolver.unregisterContentObserver(calObserver)
            observing = false
        }
        super.onPause()
    }

    override fun onDestroy() {
        io.shutdown()
        super.onDestroy()
    }

    // ------------------------------------------------------------ permissions

    private fun granted(p: String): Boolean =
        Build.VERSION.SDK_INT < 23 || checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    private fun asked(p: String): Boolean =
        getSharedPreferences(PERM_PREFS, Context.MODE_PRIVATE).getBoolean(p, false)

    private fun markAsked(ps: Array<String>) {
        val e = getSharedPreferences(PERM_PREFS, Context.MODE_PRIVATE).edit()
        ps.forEach { e.putBoolean(it, true) }
        e.apply()
    }

    private fun permState(p: String): String {
        if (granted(p)) return "granted"
        if (Build.VERSION.SDK_INT >= 23 && asked(p) && !shouldShowRequestPermissionRationale(p)) {
            return "permanentlyDenied"
        }
        return "denied"
    }

    private fun calStatus(): Map<String, String> = mapOf(
        "read" to permState(Manifest.permission.READ_CALENDAR),
        "write" to permState(Manifest.permission.WRITE_CALENDAR),
    )

    private fun <T> onIo(result: MethodChannel.Result, work: () -> T) {
        io.execute {
            try {
                val r = work()
                main.post { result.success(r) }
            } catch (e: SecurityException) {
                main.post { result.error("permission", "calendar permission missing", null) }
            } catch (e: Exception) {
                main.post { result.error("failed", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun notifState(): String {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 33) {
            return permState(Manifest.permission.POST_NOTIFICATIONS)
        }
        return if (nm.areNotificationsEnabled()) "granted" else "permanentlyDenied"
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            REQ_CAL -> {
                pendingCal?.success(calStatus())
                pendingCal = null
            }
            REQ_NOTIF -> {
                pendingNotif?.success(notifState())
                pendingNotif = null
            }
        }
    }

    // ------------------------------------------------------------ documents

    @Deprecated("Uses the platform activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_SPEECH -> {
                val r = pendingSpeech ?: return
                pendingSpeech = null
                val text = if (resultCode == Activity.RESULT_OK) {
                    data?.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
                } else null
                r.success(
                    if (text.isNullOrBlank()) mapOf("status" to "cancelled")
                    else mapOf("status" to "ok", "text" to text)
                )
            }
            REQ_CREATE_DOC -> {
                val r = pendingCreate
                val bytes = pendingCreateBytes
                pendingCreate = null
                pendingCreateBytes = null
                val uri = data?.data
                if (r == null) return
                if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
                    r.success(false)
                    return
                }
                io.execute {
                    val ok = try {
                        contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes) } != null
                    } catch (e: Exception) {
                        false
                    }
                    main.post { r.success(ok) }
                }
            }
            REQ_OPEN_DOC -> {
                val r = pendingOpen ?: return
                pendingOpen = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    r.success(null)
                    return
                }
                io.execute {
                    val bytes = try {
                        contentResolver.openInputStream(uri)?.use { input ->
                            val buf = java.io.ByteArrayOutputStream()
                            val chunk = ByteArray(64 * 1024)
                            var total = 0
                            while (true) {
                                val n = input.read(chunk)
                                if (n < 0) break
                                total += n
                                if (total > MAX_DOC_BYTES) throw IllegalStateException("too large")
                                buf.write(chunk, 0, n)
                            }
                            buf.toByteArray()
                        }
                    } catch (e: Exception) {
                        null
                    }
                    main.post { r.success(bytes) }
                }
            }
        }
    }

    // ------------------------------------------------------------ dispatch

    private fun openSettingsIntent(action: String, withPackage: Boolean): Boolean {
        return try {
            val i = Intent(action)
            if (withPackage) i.data = Uri.fromParts("package", packageName, null)
            startActivity(i)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "notificationPermission" -> result.success(notifState())

            "requestNotificationPermission" -> {
                if (Build.VERSION.SDK_INT < 33 || granted(Manifest.permission.POST_NOTIFICATIONS)) {
                    result.success(notifState())
                    return
                }
                if (pendingNotif != null) {
                    result.error("busy", "Permission request in progress", null)
                    return
                }
                pendingNotif = result
                markAsked(arrayOf(Manifest.permission.POST_NOTIFICATIONS))
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF)
            }

            "canScheduleExact" -> result.success(Reminders.canExact(this))

            "openExactAlarmSettings" -> {
                if (Build.VERSION.SDK_INT >= 31) {
                    if (!openSettingsIntent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, true)) {
                        openSettingsIntent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, true)
                    }
                }
                result.success(null)
            }

            "openAppSettings" -> {
                openSettingsIntent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, true)
                result.success(null)
            }

            "syncReminders" -> {
                @Suppress("UNCHECKED_CAST")
                val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                Reminders.sync(this, items)
                result.success(null)
            }

            "saveDocument" -> {
                val name = call.argument<String>("name") ?: "tarteeb-backup.json"
                val mime = call.argument<String>("mime") ?: "application/json"
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null || pendingCreate != null) {
                    result.success(false)
                    return
                }
                pendingCreate = result
                pendingCreateBytes = bytes
                val i = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(mime)
                    .putExtra(Intent.EXTRA_TITLE, name)
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(i, REQ_CREATE_DOC)
                } catch (e: Exception) {
                    pendingCreate = null
                    pendingCreateBytes = null
                    result.success(false)
                }
            }

            "openDocument" -> {
                if (pendingOpen != null) {
                    result.success(null)
                    return
                }
                pendingOpen = result
                val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*")
                    .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(i, REQ_OPEN_DOC)
                } catch (e: Exception) {
                    pendingOpen = null
                    result.success(null)
                }
            }

            "listen" -> {
                // System speech recognition (the phone's own service). No audio
                // permission is needed: the recognizer app records, not Tarteeb.
                if (pendingSpeech != null) {
                    result.success(mapOf("status" to "busy"))
                    return
                }
                val lang = call.argument<String>("lang") ?: "ar-SA"
                val i = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(
                        android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                        android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                    )
                    .putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE, lang)
                    .putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, lang)
                    .putExtra(android.speech.RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    .putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, call.argument<String>("prompt") ?: "")
                pendingSpeech = result
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(i, REQ_SPEECH)
                } catch (e: Exception) {
                    pendingSpeech = null
                    result.success(mapOf("status" to "unavailable"))
                }
            }

            "calendarPermission" -> result.success(calStatus())

            "requestCalendarPermission" -> {
                val perms = arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
                    .filter { !granted(it) }.toTypedArray()
                if (perms.isEmpty() || Build.VERSION.SDK_INT < 23) {
                    result.success(calStatus())
                    return
                }
                if (pendingCal != null) {
                    result.error("busy", "Permission request in progress", null)
                    return
                }
                pendingCal = result
                markAsked(perms)
                requestPermissions(perms, REQ_CAL)
            }

            "listCalendars" -> onIo(result) { CalendarBridge.listCalendars(this) }

            "queryInstances" -> {
                val from = call.argument<Number>("from")?.toLong() ?: 0L
                val to = call.argument<Number>("to")?.toLong() ?: 0L
                val ids = (call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }
                onIo(result) { CalendarBridge.queryInstances(this, from, to, ids) }
            }

            "insertEvent" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.error("bad_args", "missing", null)
                    return
                }
                onIo(result) { CalendarBridge.insertEvent(this, args) }
            }

            "syncListEvents" -> {
                val cal = call.argument<Number>("calendarId")?.toLong() ?: 0L
                onIo(result) { CalendarSync.list(this, cal) }
            }

            "syncInsertEvent" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.error("bad_args", "missing", null)
                    return
                }
                onIo(result) { CalendarSync.insert(this, args) }
            }

            "syncUpdateEvent" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.error("bad_args", "missing", null)
                    return
                }
                onIo(result) {
                    CalendarSync.update(this, args)
                    true
                }
            }

            "syncDeleteEvent" -> {
                val cal = call.argument<Number>("calendarId")?.toLong() ?: 0L
                val id = call.argument<Number>("eventId")?.toLong() ?: 0L
                onIo(result) {
                    CalendarSync.delete(this, cal, id)
                    true
                }
            }

            "requestCalendarRefresh" -> {
                val cal = call.argument<Number>("calendarId")?.toLong() ?: 0L
                onIo(result) { CalendarSync.requestRefresh(this, cal) }
            }

            "readEvent" -> {
                val id = call.argument<Number>("id")?.toLong() ?: 0L
                onIo(result) { CalendarBridge.readEvent(this, id) }
            }

            "findEvents" -> {
                val cal = call.argument<Number>("calendarId")?.toLong() ?: 0L
                val title = call.argument<String>("title") ?: ""
                val start = call.argument<Number>("start")?.toLong() ?: 0L
                onIo(result) { CalendarBridge.findEvents(this, cal, title, start) }
            }

            "openEvent" -> {
                val id = call.argument<Number>("id")?.toLong() ?: 0L
                val begin = call.argument<Number>("begin")?.toLong() ?: 0L
                val end = call.argument<Number>("end")?.toLong() ?: 0L
                val edit = call.argument<Boolean>("edit") ?: true
                result.success(CalendarBridge.openEvent(this, id, begin, end, edit))
            }

            "openInsertEditor" -> {
                val args = call.arguments as? Map<*, *>
                result.success(args != null && CalendarBridge.openInsertEditor(this, args))
            }

            "takeSharedText" -> {
                result.success(pendingShare)
                pendingShare = null
            }

            "takeLaunchAction" -> {
                result.success(pendingAction)
                pendingAction = null
            }

            "pushSnapshot" -> {
                DaySummary.saveSnapshot(this, call.argument<String>("json") ?: "{}")
                onIo(result) {
                    TodayWidget.updateAll(this)
                    true
                }
            }

            else -> result.notImplemented()
        }
    }
}
