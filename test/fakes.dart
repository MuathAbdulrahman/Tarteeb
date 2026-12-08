import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'package:tarteeb/platform/native_bridge.dart';
import 'package:tarteeb/sms/sms_parser.dart';

/// In-memory stand-in for the Kotlin side.
class FakeNativeBridge extends NativeBridge {
  SmsPermissions perms = const SmsPermissions(PermState.granted, PermState.granted);
  List<RawSms> inbox = [];
  final List<QueuedSms> queue = [];
  List<ReminderSpec> reminders = [];
  final List<String> notifications = [];
  bool processingEnabled = false;

  @override
  Future<SmsPermissions> smsPermissions() async => perms;

  @override
  Future<SmsPermissions> requestSms(List<String> which) async => perms;

  @override
  Future<InboxChunk> queryInbox(int fromMs, int toMs) async {
    final items = inbox.where((m) => m.receivedAt >= fromMs && m.receivedAt < toMs).toList();
    return InboxChunk(items.length, items.where((m) => looksFinancial(m.body)).toList());
  }

  @override
  Future<void> setSmsProcessingEnabled(bool enabled) async {
    processingEnabled = enabled;
  }

  @override
  Future<List<QueuedSms>> peekSmsQueue() async => List.of(queue);

  @override
  Future<void> ackSmsQueue(List<String> ids) async {
    queue.removeWhere((q) => ids.contains(q.id));
  }

  @override
  Future<void> clearSmsQueue() async {
    queue.clear();
  }

  @override
  Future<void> syncReminders(List<ReminderSpec> specs) async {
    reminders = specs;
  }

  @override
  Future<void> showTxnNotification(String title, String body) async {
    notifications.add(title);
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

  /// Reversible stand-in for encryption (tests only): XOR with the password.
  @override
  Future<Map<String, Object?>?> encrypt(Uint8List plain, String password) async {
    final k = password.codeUnits;
    return {
      'alg': 'test',
      'data': [for (var i = 0; i < plain.length; i++) plain[i] ^ k[i % k.length]],
      'check': password.length,
    };
  }

  @override
  Future<Uint8List?> decrypt(Map<String, Object?> envelope, String password) async {
    if (envelope['check'] != password.length) return null;
    final k = password.codeUnits;
    final data = (envelope['data'] as List).cast<int>();
    return Uint8List.fromList([for (var i = 0; i < data.length; i++) data[i] ^ k[i % k.length]]);
  }
}
