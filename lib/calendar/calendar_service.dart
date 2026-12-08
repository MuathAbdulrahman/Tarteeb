import 'dart:math';

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import '../core/day.dart';
import '../platform/native_bridge.dart';
import 'phone_calendar.dart';

enum CreateOutcome {
  /// Written and read back with the same calendar, title, start and repetition.
  saved,

  /// Written (an id came back) but the read-back did not match fully.
  savedUnverified,

  /// The calendar reported an error; nothing was written.
  failed,

  /// Could not tell whether it was written. Never retried automatically.
  unknown,
}

class CreateResult {
  final CreateOutcome outcome;
  final int? eventId;
  const CreateResult(this.outcome, [this.eventId]);
}

/// Writes new events to the phone calendar. Existing events are never
/// changed here: there is no update or delete method, by design.
class CalendarService {
  final NativeBridge native;
  final Database db;
  CalendarService(this.native, this.db);

  int _now() => AppClock.now().millisecondsSinceEpoch;

  static String newOpId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _journal(String opId, String state, NewEventPlan p, {int? eventId}) async {
    await db.insert(
      'op_journal',
      {
        'op_id': opId,
        'kind': 'create_event',
        'state': state,
        'calendar_id': p.calendarId,
        // The title is kept only while the outcome is open, to find the event.
        'title': state == 'started' ? p.title : '',
        'start_at': p.start,
        'event_id': eventId,
        'created_at': _now(),
        'updated_at': _now(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Creates the event once. A repeated [opId] is answered from the journal.
  Future<CreateResult> create(NewEventPlan p, String opId) async {
    final prev = await db.query('op_journal', where: 'op_id = ?', whereArgs: [opId]);
    if (prev.isNotEmpty) {
      final st = prev.first['state'] as String;
      final id = prev.first['event_id'] as int?;
      if (st == 'done') return CreateResult(CreateOutcome.saved, id);
      if (st == 'failed') return const CreateResult(CreateOutcome.failed);
      return resolve(opId);
    }
    await _journal(opId, 'started', p);
    int? id;
    try {
      id = await native.insertEvent(p.toArgs());
    } on PlatformException {
      await _journal(opId, 'failed', p);
      return const CreateResult(CreateOutcome.failed);
    } catch (_) {
      return resolve(opId);
    }
    if (id == null) return resolve(opId);
    final back = await native.readEvent(id);
    final ok = back != null &&
        (back['calendarId'] as num?)?.toInt() == p.calendarId &&
        back['title'] == p.title &&
        (back['start'] as num?)?.toInt() == p.start &&
        ((p.rrule == null) == (((back['rrule'] as String?) ?? '').isEmpty));
    await _journal(opId, 'done', p, eventId: id);
    return CreateResult(ok ? CreateOutcome.saved : CreateOutcome.savedUnverified, id);
  }

  /// Decides an open operation by reading the calendar. Never writes.
  Future<CreateResult> resolve(String opId) async {
    final rows = await db.query('op_journal', where: 'op_id = ?', whereArgs: [opId]);
    if (rows.isEmpty) return const CreateResult(CreateOutcome.unknown);
    final r = rows.first;
    final cal = r['calendar_id'] as int?;
    final title = (r['title'] as String?) ?? '';
    final start = r['start_at'] as int?;
    if (cal == null || start == null) return const CreateResult(CreateOutcome.unknown);
    final found = await native.findEvents(cal, title, start);
    if (found == null) return const CreateResult(CreateOutcome.unknown);
    if (found.isNotEmpty) {
      await db.update('op_journal', {'state': 'done', 'event_id': found.first, 'title': '', 'updated_at': _now()},
          where: 'op_id = ?', whereArgs: [opId]);
      return CreateResult(CreateOutcome.saved, found.first);
    }
    return const CreateResult(CreateOutcome.unknown);
  }

  /// At start: settle operations interrupted by a crash or process death.
  /// Old unresolved entries are closed as unknown after 2 days.
  Future<void> resolvePending() async {
    final rows = await db.query('op_journal', where: "state = 'started'");
    for (final r in rows) {
      final id = r['op_id'] as String;
      final res = await resolve(id);
      if (res.outcome == CreateOutcome.unknown &&
          _now() - (r['created_at'] as int) > const Duration(days: 2).inMilliseconds) {
        await db.update('op_journal', {'state': 'unknown', 'title': '', 'updated_at': _now()},
            where: 'op_id = ?', whereArgs: [id]);
      }
    }
    await db.delete('op_journal',
        where: "state != 'started' AND updated_at < ?",
        whereArgs: [_now() - const Duration(days: 30).inMilliseconds]);
  }
}
