
import 'dart:async';

import 'package:flutter/services.dart';

enum PermState { granted, denied, permanentlyDenied, unavailable }

PermState _perm(Object? v) {
  switch (v) {
    case 'granted':
      return PermState.granted;
    case 'permanentlyDenied':
      return PermState.permanentlyDenied;
    case 'denied':
      return PermState.denied;
  }
  return PermState.unavailable;
}

/// Reminder handed to the native alarm scheduler.
class ReminderSpec {
  final int id;
  final String title;
  final String body;

  /// 'once' (fires at [at]), 'weekly' (fires at [minutes] on [weekdayMask] days),
  /// or 'interval' (every [intervalMinutes] from [minutes] to [endMinutes] on
  /// [weekdayMask] days).
  final String kind;
  final int at;
  final int minutes;
  final int endMinutes;
  final int intervalMinutes;
  final int weekdayMask;

  /// Weekly reminders do not fire before this time (e.g. habit already done today).
  final int skipUntil;

  /// 'morning' / 'evening': a day summary worded on the phone when it fires.
  final String brief;

  const ReminderSpec({
    required this.id,
    required this.title,
    required this.body,
    required this.kind,
    this.at = 0,
    this.minutes = 0,
    this.endMinutes = 0,
    this.intervalMinutes = 0,
    this.weekdayMask = 0,
    this.skipUntil = 0,
    this.brief = '',
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'body': body,
        'kind': kind,
        'at': at,
        'minutes': minutes,
        'end': endMinutes,
        'interval': intervalMinutes,
        'mask': weekdayMask,
        'skipUntil': skipUntil,
        'brief': brief,
      };
}

/// Thin wrapper over the Kotlin side (MainActivity.kt). Every call degrades
/// gracefully when the platform side is missing (tests, non-Android).
class NativeBridge {
  static const _ch = MethodChannel('tarteeb/native');

  final _launch = StreamController<String>.broadcast();

  final _shared = StreamController<String>.broadcast();

  final _calChanged = StreamController<void>.broadcast();

  /// Something changed in the phone's calendars while Tarteeb is open.
  Stream<void> get calendarChanges => _calChanged.stream;

  /// Text shared from another app while Tarteeb is open.
  Stream<String> get sharedTexts => _shared.stream;

  /// Text shared from another app that opened Tarteeb, if any.
  Future<String?> takeSharedText() => _call<String>('takeSharedText');

  /// Widget buttons pressed while the app is already open.
  Stream<String> get launchActions => _launch.stream;

  NativeBridge() {
    try {
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'launchAction' && call.arguments is String) _launch.add(call.arguments as String);
        if (call.method == 'sharedText' && call.arguments is String) _shared.add(call.arguments as String);
        if (call.method == 'calendarChanged') _calChanged.add(null);
        return null;
      });
    } catch (_) {}
  }

  /// The widget button that opened the app, if any ("listen", "capture", "myday").
  Future<String?> takeLaunchAction() => _call<String>('takeLaunchAction');

  /// Tasks/habits summary for the widget and the morning/evening summary.
  Future<void> pushSnapshot(String json) async {
    await _call<bool>('pushSnapshot', {'json': json});
  }

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  // ---- voice ----
  /// Opens the phone's speech recognizer. Returns ('ok', text), ('cancelled', ''),
  /// ('unavailable', '') or ('busy', '').
  Future<(String, String)> listen({required String lang, String prompt = ''}) async {
    final m = await _call<Map<Object?, Object?>>('listen', {'lang': lang, 'prompt': prompt});
    if (m == null) return ('unavailable', '');
    return ((m['status'] as String?) ?? 'unavailable', (m['text'] as String?) ?? '');
  }

  // ---- phone calendar ----
  /// Read / write calendar permission.
  Future<(PermState, PermState)> calendarPermission() async {
    final m = await _call<Map<Object?, Object?>>('calendarPermission');
    if (m == null) return (PermState.unavailable, PermState.unavailable);
    return (_perm(m['read']), _perm(m['write']));
  }

  Future<(PermState, PermState)> requestCalendarPermission() async {
    final m = await _call<Map<Object?, Object?>>('requestCalendarPermission');
    if (m == null) return (PermState.unavailable, PermState.unavailable);
    return (_perm(m['read']), _perm(m['write']));
  }

  /// Null when the platform call failed (e.g. permission missing).
  Future<List<Map<Object?, Object?>>?> listCalendars() async {
    final l = await _call<List<Object?>>('listCalendars');
    return l?.whereType<Map<Object?, Object?>>().toList();
  }

  Future<List<Map<Object?, Object?>>?> queryInstances(int from, int to, List<int> ids) async {
    final l = await _call<List<Object?>>('queryInstances', {'from': from, 'to': to, 'ids': ids});
    return l?.whereType<Map<Object?, Object?>>().toList();
  }

  /// Creates a new event. Returns the id; throws [PlatformException] on a
  /// reported failure. Any other problem is rethrown so the caller can treat
  /// the outcome as unknown.
  Future<int?> insertEvent(Map<String, Object?> args) async {
    try {
      final r = await _ch.invokeMethod<Object?>('insertEvent', args);
      return (r as num?)?.toInt();
    } on MissingPluginException {
      return null;
    }
  }

  Future<Map<Object?, Object?>?> readEvent(int id) async => _call<Map<Object?, Object?>>('readEvent', {'id': id});

  Future<List<int>?> findEvents(int calendarId, String title, int start) async {
    final l = await _call<List<Object?>>('findEvents', {'calendarId': calendarId, 'title': title, 'start': start});
    return l?.whereType<num>().map((e) => e.toInt()).toList();
  }

  Future<bool> openEvent(int id, int begin, int end, {bool edit = true}) async =>
      (await _call<bool>('openEvent', {'id': id, 'begin': begin, 'end': end, 'edit': edit})) ?? false;

  Future<bool> openInsertEditor(Map<String, Object?> args) async =>
      (await _call<bool>('openInsertEditor', args)) ?? false;

  // ---- two-way sync with the chosen calendar (CalendarSync.kt) ----
  /// Events of the sync calendar. Null when it could not be read.
  Future<List<Map<Object?, Object?>>?> syncListEvents(int calendarId) async {
    final l = await _call<List<Object?>>('syncListEvents', {'calendarId': calendarId});
    return l?.whereType<Map<Object?, Object?>>().toList();
  }

  /// Creates an event in the sync calendar; throws on failure.
  Future<int?> syncInsertEvent(Map<String, Object?> args) async {
    try {
      return ((await _ch.invokeMethod<Object?>('syncInsertEvent', args)) as num?)?.toInt();
    } on MissingPluginException {
      return null;
    }
  }

  /// Changes an event; refused natively unless it is in [calendarId]. Throws on failure.
  Future<void> syncUpdateEvent(int calendarId, int eventId, Map<String, Object?> args) async {
    try {
      await _ch.invokeMethod<Object?>('syncUpdateEvent', {...args, 'calendarId': calendarId, 'eventId': eventId});
    } on MissingPluginException {
      return;
    }
  }

  /// Deletes an event; refused natively unless it is in [calendarId]. Throws on failure.
  Future<void> syncDeleteEvent(int calendarId, int eventId) async {
    try {
      await _ch.invokeMethod<Object?>('syncDeleteEvent', {'calendarId': calendarId, 'eventId': eventId});
    } on MissingPluginException {
      return;
    }
  }

  /// Asks the phone to fetch the latest from the calendar's account now.
  Future<void> requestCalendarRefresh(int calendarId) async {
    await _call<bool>('requestCalendarRefresh', {'calendarId': calendarId});
  }

  // ---- notifications & reminders ----
  Future<PermState> notificationPermission() async => _perm(await _call<String>('notificationPermission'));

  Future<PermState> requestNotificationPermission() async =>
      _perm(await _call<String>('requestNotificationPermission'));

  Future<bool> canScheduleExact() async => (await _call<bool>('canScheduleExact')) ?? false;

  Future<void> openExactAlarmSettings() async {
    await _call<void>('openExactAlarmSettings');
  }

  Future<void> openAppSettings() async {
    await _call<void>('openAppSettings');
  }

  /// Replaces all scheduled reminders with [specs].
  Future<void> syncReminders(List<ReminderSpec> specs) async {
    await _call<void>('syncReminders', {'items': specs.map((e) => e.toMap()).toList()});
  }

  // ---- files ----
  Future<bool> saveDocument(String fileName, String mime, Uint8List bytes) async =>
      (await _call<bool>('saveDocument', {'name': fileName, 'mime': mime, 'bytes': bytes})) ?? false;

  Future<Uint8List?> openDocument() async => _call<Uint8List>('openDocument');
}
