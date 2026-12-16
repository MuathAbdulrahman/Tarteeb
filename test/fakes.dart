import 'package:flutter/services.dart';

import 'package:tarteeb/platform/native_bridge.dart';

/// In-memory stand-in for the Kotlin side.
class FakeNativeBridge extends NativeBridge {
  List<ReminderSpec> reminders = [];

  @override
  Future<void> syncReminders(List<ReminderSpec> specs) async {
    reminders = specs;
  }

  String? snapshot;
  String? launchAction;
  String? sharedText;

  @override
  Future<String?> takeSharedText() async {
    final t = sharedText;
    sharedText = null;
    return t;
  }

  @override
  Future<void> pushSnapshot(String json) async {
    snapshot = json;
  }

  @override
  Future<String?> takeLaunchAction() async {
    final a = launchAction;
    launchAction = null;
    return a;
  }

  @override
  Future<PermState> notificationPermission() async => PermState.granted;

  @override
  Future<bool> canScheduleExact() async => true;

  // ---- phone calendar (in memory) ----
  (PermState, PermState) calPerm = (PermState.granted, PermState.granted);
  final List<Map<String, Object?>> calendarsList = [
    {'id': 1, 'name': 'Personal', 'account': 'me@example.com', 'color': 0xFF3B7DD8, 'writable': true, 'visible': true, 'primary': true},
    {'id': 2, 'name': 'Holidays', 'account': 'holidays', 'color': 0xFF4F9D5D, 'writable': false, 'visible': true, 'primary': false},
  ];
  final List<Map<String, Object?>> events = [];
  int _nextId = 100;

  /// 'ok', 'fail' (calendar refuses), 'lost' (written, but the answer is lost),
  /// 'lostNotWritten' (nothing written, answer lost).
  String insertMode = 'ok';
  int insertCalls = 0;

  @override
  Future<(PermState, PermState)> calendarPermission() async => calPerm;

  @override
  Future<(PermState, PermState)> requestCalendarPermission() async => calPerm;

  @override
  Future<List<Map<Object?, Object?>>?> listCalendars() async =>
      calPerm.$1 == PermState.granted ? calendarsList.map((e) => Map<Object?, Object?>.from(e)).toList() : null;

  @override
  Future<List<Map<Object?, Object?>>?> queryInstances(int from, int to, List<int> ids) async {
    if (calPerm.$1 != PermState.granted) return null;
    return events
        .where((e) => ids.contains(e['calendarId']) && (e['start'] as int) < to && (e['end'] as int) > from)
        .map((e) => <Object?, Object?>{
              'eventId': e['id'],
              'begin': e['start'],
              'end': e['end'],
              'title': e['title'],
              'allDay': e['allDay'],
              'calendarId': e['calendarId'],
              'location': e['location'] ?? '',
              'recurring': (e['rrule'] as String?)?.isNotEmpty ?? false,
              'availability': 0,
              'color': 0,
            })
        .toList();
  }

  @override
  Future<int?> insertEvent(Map<String, Object?> args) async {
    insertCalls++;
    if (insertMode == 'fail') throw PlatformException(code: 'failed');
    if (insertMode == 'lostNotWritten') throw StateError('channel died');
    final id = _nextId++;
    events.add({...args, 'id': id});
    if (insertMode == 'lost') throw StateError('channel died');
    return id;
  }

  @override
  Future<Map<Object?, Object?>?> readEvent(int id) async {
    for (final e in events) {
      if (e['id'] == id) {
        return {'id': id, 'calendarId': e['calendarId'], 'title': e['title'], 'start': e['start'], 'rrule': e['rrule'] ?? '', 'allDay': e['allDay']};
      }
    }
    return null;
  }

  @override
  Future<List<int>?> findEvents(int calendarId, String title, int start) async => events
      .where((e) => e['calendarId'] == calendarId && e['title'] == title && e['start'] == start)
      .map((e) => e['id'] as int)
      .toList();

  // ---- two-way sync (in memory, same event store) ----
  int syncWrites = 0;

  @override
  Future<List<Map<Object?, Object?>>?> syncListEvents(int calendarId) async {
    if (calPerm.$1 != PermState.granted) return null;
    return events
        .where((e) => e['calendarId'] == calendarId)
        .map((e) => <Object?, Object?>{
              'id': e['id'],
              'title': e['title'],
              'description': e['description'] ?? '',
              'start': e['start'],
              'allDay': e['allDay'] ?? false,
              'rrule': e['rrule'] ?? '',
              'alarm': e['alarm'],
            })
        .toList();
  }

  @override
  Future<int?> syncInsertEvent(Map<String, Object?> args) async {
    syncWrites++;
    final id = _nextId++;
    events.add({...args, 'id': id});
    return id;
  }

  Map<String, Object?> _inCalendar(int calendarId, int eventId) {
    final e = events.firstWhere((e) => e['id'] == eventId, orElse: () => throw PlatformException(code: 'failed'));
    // Same rule as CalendarSync.kt: only events of the sync calendar.
    if (e['calendarId'] != calendarId || calendarId <= 0) throw PlatformException(code: 'failed');
    return e;
  }

  @override
  Future<void> syncUpdateEvent(int calendarId, int eventId, Map<String, Object?> args) async {
    syncWrites++;
    final e = _inCalendar(calendarId, eventId);
    e
      ..addAll(args)
      ..['id'] = eventId;
  }

  @override
  Future<void> syncDeleteEvent(int calendarId, int eventId) async {
    syncWrites++;
    final e = _inCalendar(calendarId, eventId);
    events.remove(e);
  }

  @override
  Future<void> requestCalendarRefresh(int calendarId) async {}
}
