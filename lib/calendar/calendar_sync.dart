// Two-way sync between Tarteeb's tasks/habits and ONE phone calendar the
// person chose for it (normally a Google calendar named «ترتيب», which the
// phone keeps in step with Google Calendar). Every other calendar stays
// read-only; the native side refuses to change an event outside this
// calendar.
//
// How items look in the calendar:
//   task   one event on its due date (all-day, or at the due time for 30 min).
//          "✓ " before the title = done. Event description = task notes.
//          Event alarm = task reminder (timed tasks).
//   habit  a repeating event: FREQ=DAILY, or FREQ=WEEKLY;BYDAY=SU,TU,WE.
//          Start time = habit time; alarm N minutes before = reminder.
// Other repeating rules (monthly, every 2 weeks...) are left alone.
//
// Conflicts: when both sides changed since the last sync, Tarteeb's version wins.
import 'package:sqflite/sqflite.dart';

import '../core/day.dart';
import '../data/habit_repo.dart';
import '../data/task_repo.dart';
import '../domain/habit_logic.dart';
import '../domain/habit_models.dart';
import '../domain/task_models.dart';
import '../platform/native_bridge.dart';

const String kDonePrefix = '✓ ';
const int kTaskEventMinutes = 30;
const int kDefaultHabitColor = 0xFF3B7DD8;
const _byDay = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];

/// The fields both sides share, normalized so the two can be compared.
class SyncItem {
  final String kind; // 't' task, 'h' habit
  final String title;
  final bool done;
  final Day date;

  /// Start time in minutes after midnight; null = all day.
  final int? minutes;

  /// Alarm, minutes before the start.
  final int? alarm;
  final int mask;
  final String notes;

  const SyncItem({
    required this.kind,
    required this.title,
    this.done = false,
    required this.date,
    this.minutes,
    this.alarm,
    this.mask = 0,
    this.notes = '',
  });

  String get canon => [kind, title, done ? 1 : 0, date.toIso(), minutes ?? '', alarm ?? '', mask, notes].join('\u0001');

  /// Arguments for the native insert/update.
  Map<String, Object?> toEvent(int calendarId) {
    final allDay = minutes == null;
    final start = allDay
        ? DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch
        : date.atMinutes(minutes!).millisecondsSinceEpoch;
    final end = allDay
        ? DateTime.utc(date.year, date.month, date.day + 1).millisecondsSinceEpoch
        : start + kTaskEventMinutes * 60000;
    return {
      'calendarId': calendarId,
      'title': done ? '$kDonePrefix$title' : title,
      'description': notes,
      'start': start,
      'end': end,
      'allDay': allDay,
      'rrule': kind == 'h' ? buildRrule(mask) : '',
      'alarm': alarm,
    };
  }
}

String _cleanTitle(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Title without a leading done mark, and whether there was one.
(String, bool) splitDone(String title) {
  final t = title.trim();
  final m = RegExp(r'^[✓✔☑✅]️?\s*').firstMatch(t);
  if (m == null) return (_cleanTitle(t), false);
  return (_cleanTitle(t.substring(m.end)), true);
}

String buildRrule(int mask) {
  if (mask & kAllWeekdaysMask == kAllWeekdaysMask) return 'FREQ=DAILY';
  return 'FREQ=WEEKLY;BYDAY=${[
    for (var i = 0; i < 7; i++)
      if ((mask >> i) & 1 == 1) _byDay[i]
  ].join(',')}';
}

/// Weekday mask for a daily/weekly rule, or null for rules a habit can't hold.
int? parseRrule(String rrule, int startWeekday) {
  final parts = <String, String>{};
  for (final p in rrule.toUpperCase().split(';')) {
    final i = p.indexOf('=');
    if (i > 0) parts[p.substring(0, i).trim()] = p.substring(i + 1).trim();
  }
  final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 0;
  if (interval != 1) return null;
  final freq = parts['FREQ'];
  int? byDay() {
    final v = parts['BYDAY'];
    if (v == null || v.isEmpty) return null;
    var mask = 0;
    for (final d in v.split(',')) {
      final i = _byDay.indexOf(d.trim());
      if (i < 0) return -1; // e.g. "1MO": not weekly
      mask |= 1 << i;
    }
    return mask;
  }

  final days = byDay();
  if (days == -1) return null;
  if (freq == 'DAILY') return days ?? kAllWeekdaysMask;
  if (freq == 'WEEKLY') return days ?? (1 << startWeekday);
  return null;
}

/// Reads an event from the native list. Null = not something Tarteeb syncs.
SyncItem? itemFromEvent(Map<Object?, Object?> e) {
  final start = (e['start'] as num?)?.toInt();
  if (start == null) return null;
  final allDay = e['allDay'] == true;
  final Day date;
  int? minutes;
  if (allDay) {
    final u = DateTime.fromMillisecondsSinceEpoch(start, isUtc: true);
    date = Day(u.year, u.month, u.day);
  } else {
    final l = DateTime.fromMillisecondsSinceEpoch(start);
    date = Day(l.year, l.month, l.day);
    minutes = l.hour * 60 + l.minute;
  }
  final (title, done) = splitDone((e['title'] as String?) ?? '');
  if (title.isEmpty) return null;
  final alarm = allDay ? null : (e['alarm'] as num?)?.toInt();
  final rrule = (e['rrule'] as String?) ?? '';
  if (rrule.isNotEmpty) {
    final mask = parseRrule(rrule, date.weekdayIndex);
    if (mask == null) return null;
    return SyncItem(kind: 'h', title: title, date: date, minutes: minutes, alarm: alarm, mask: mask);
  }
  return SyncItem(
    kind: 't',
    title: title,
    done: done,
    date: date,
    minutes: minutes,
    alarm: alarm,
    notes: ((e['description'] as String?) ?? '').trim(),
  );
}

/// Null when the task has no due date (it can't be an event).
SyncItem? itemFromTask(TaskItem t) {
  if (t.dueDate == null) return null;
  int? alarm;
  if (t.dueMinutes != null && t.reminderAt != null) {
    final start = t.dueDate!.atMinutes(t.dueMinutes!).millisecondsSinceEpoch;
    final m = ((start - t.reminderAt!) / 60000).round();
    if (m >= 0 && m <= 40320) alarm = m;
  }
  return SyncItem(
    kind: 't',
    title: _cleanTitle(t.title),
    done: t.isCompleted,
    date: t.dueDate!,
    minutes: t.dueMinutes,
    alarm: alarm,
    notes: t.notes.trim(),
  );
}

SyncItem itemFromHabit(HabitWithData h) {
  final x = h.habit;
  final minutes = x.timeMinutes ?? x.reminderMinutes;
  int? alarm;
  if (minutes != null && x.reminderMinutes != null) alarm = (minutes - x.reminderMinutes! + 1440) % 1440;
  return SyncItem(
    kind: 'h',
    title: _cleanTitle(x.name),
    date: x.startDate,
    minutes: minutes,
    alarm: alarm,
    mask: currentMask(h),
  );
}

void applyToTask(TaskItem t, SyncItem i) {
  t.title = i.title;
  t.notes = i.notes;
  t.dueDate = i.date;
  t.dueMinutes = i.minutes;
  if (i.minutes != null) {
    t.reminderAt = i.alarm == null ? null : i.date.atMinutes(i.minutes!).millisecondsSinceEpoch - i.alarm! * 60000;
  }
  if (i.done && !t.isCompleted) {
    t.status = TaskStatus.completed;
  } else if (!i.done && t.isCompleted) {
    t.status = t.statusBeforeComplete ?? TaskStatus.notStarted;
    if (t.status == TaskStatus.completed) t.status = TaskStatus.notStarted;
  }
}

void applyToHabit(Habit h, SyncItem i) {
  h.name = i.title;
  h.startDate = i.date;
  h.timeMinutes = i.minutes;
  h.reminderMinutes = (i.minutes == null || i.alarm == null) ? null : (i.minutes! - i.alarm! % 1440 + 1440) % 1440;
}

class SyncReport {
  int imported = 0;
  int pulled = 0;
  int pushed = 0;
  int removedHere = 0;
  int removedThere = 0;
  int failed = 0;

  /// Tasks or habits in the app changed.
  bool get localChanged => imported + pulled + removedHere > 0;

  @override
  String toString() =>
      'imported=$imported pulled=$pulled pushed=$pushed removedHere=$removedHere removedThere=$removedThere failed=$failed';
}

class _Link {
  final String kind;
  final int localId;
  final int eventId;
  final String synced;
  _Link(this.kind, this.localId, this.eventId, this.synced);
}

class CalendarSyncEngine {
  final Database db;
  final TaskRepo tasks;
  final HabitRepo habits;
  final NativeBridge native;
  final int calendarId;
  final Day today;

  CalendarSyncEngine({
    required this.db,
    required this.tasks,
    required this.habits,
    required this.native,
    required this.calendarId,
    required this.today,
  });

  static Future<void> clearLinks(DatabaseExecutor db) => db.delete('cal_links');

  Future<void> _link(String kind, int localId, int eventId, String synced) => db.insert(
      'cal_links', {'kind': kind, 'local_id': localId, 'cal_id': calendarId, 'event_id': eventId, 'synced': synced},
      conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> _unlink(String kind, int localId) =>
      db.delete('cal_links', where: 'kind = ? AND local_id = ?', whereArgs: [kind, localId]);

  /// Null when the calendar could not be read (nothing is changed then).
  Future<SyncReport?> run() async {
    final raw = await native.syncListEvents(calendarId);
    if (raw == null) return null;
    final report = SyncReport();

    // Remote side: supported events, and ids of every event still there.
    final remote = <int, SyncItem>{};
    final present = <int>{};
    for (final e in raw) {
      final id = (e['id'] as num?)?.toInt();
      if (id == null) continue;
      present.add(id);
      final item = itemFromEvent(e);
      if (item != null) remote[id] = item;
    }

    // Local side.
    final taskList = await tasks.allTasks();
    final habitList = await habits.all();
    final localTasks = {
      for (final t in taskList)
        if (!t.isDemo && t.dueDate != null) t.id!: t
    };
    final localHabits = {
      for (final h in habitList)
        if (!h.habit.isDemo && !h.habit.archived) h.habit.id!: h
    };
    SyncItem? localItem(String kind, int id) {
      if (kind == 't') {
        final t = localTasks[id];
        return t == null ? null : itemFromTask(t);
      }
      final h = localHabits[id];
      return h == null ? null : itemFromHabit(h);
    }

    // Links from an earlier calendar choice are dropped.
    await db.delete('cal_links', where: 'cal_id != ?', whereArgs: [calendarId]);
    final links = [
      for (final r in await db.query('cal_links'))
        _Link(r['kind'] as String, r['local_id'] as int, r['event_id'] as int, r['synced'] as String),
    ];
    final seenEvents = <int>{};
    final seenLocal = <String>{};

    for (final l in links) {
      seenEvents.add(l.eventId);
      seenLocal.add('${l.kind}${l.localId}');
      final local = localItem(l.kind, l.localId);
      final there = present.contains(l.eventId);
      final rItem = remote[l.eventId];
      try {
        if (local == null) {
          // Deleted here (or no longer syncable): remove the event too.
          if (there) {
            await native.syncDeleteEvent(calendarId, l.eventId);
            report.removedThere++;
          }
          await _unlink(l.kind, l.localId);
        } else if (!there) {
          if (local.canon == l.synced) {
            // Deleted in the calendar and untouched here: remove here.
            if (l.kind == 't') {
              await tasks.softDelete(l.localId);
            } else {
              await habits.setArchived(l.localId, true);
            }
            await _unlink(l.kind, l.localId);
            report.removedHere++;
          } else {
            final id = await native.syncInsertEvent(local.toEvent(calendarId));
            if (id == null) throw StateError('insert');
            await _link(l.kind, l.localId, id, local.canon);
            report.pushed++;
          }
        } else if (rItem == null || rItem.kind != l.kind) {
          // Turned into something Tarteeb does not sync (e.g. monthly): leave it.
          continue;
        } else if (local.canon != l.synced) {
          if (local.canon != rItem.canon) {
            await native.syncUpdateEvent(calendarId, l.eventId, local.toEvent(calendarId));
            report.pushed++;
          }
          await _link(l.kind, l.localId, l.eventId, local.canon);
        } else if (rItem.canon != l.synced) {
          final after = await _applyRemote(l.kind, l.localId, rItem);
          await _link(l.kind, l.localId, l.eventId, after ?? rItem.canon);
          report.pulled++;
        }
      } catch (_) {
        report.failed++;
      }
    }

    // New events: match an unlinked item with the same name first (after a
    // reinstall or restore), otherwise add them here.
    final unlinkedTasks = {
      for (final t in localTasks.values)
        if (!seenLocal.contains('t${t.id}')) _cleanTitle(t.title): t
    };
    final unlinkedHabits = {
      for (final h in localHabits.values)
        if (!seenLocal.contains('h${h.habit.id}')) _cleanTitle(h.habit.name): h
    };
    for (final e in remote.entries) {
      if (seenEvents.contains(e.key)) continue;
      final r = e.value;
      try {
        if (r.kind == 't') {
          final match = unlinkedTasks.remove(r.title);
          if (match != null) {
            seenLocal.add('t${match.id}');
            final l = itemFromTask(match)!;
            if (l.canon != r.canon) {
              await native.syncUpdateEvent(calendarId, e.key, l.toEvent(calendarId));
              report.pushed++;
            }
            await _link('t', match.id!, e.key, l.canon);
            continue;
          }
          final now = AppClock.now().millisecondsSinceEpoch;
          final t = TaskItem(title: r.title, createdAt: now, updatedAt: now);
          applyToTask(t, r);
          if (t.isCompleted) t.completedAt = now;
          await tasks.insertTask(t);
          await _link('t', t.id!, e.key, itemFromTask(t)!.canon);
        } else {
          final match = unlinkedHabits.remove(r.title);
          if (match != null) {
            seenLocal.add('h${match.habit.id}');
            final l = itemFromHabit(match);
            if (l.canon != r.canon) {
              await native.syncUpdateEvent(calendarId, e.key, l.toEvent(calendarId));
              report.pushed++;
            }
            await _link('h', match.habit.id!, e.key, l.canon);
            continue;
          }
          final h = Habit(
            name: r.title,
            icon: 'check',
            color: kDefaultHabitColor,
            startDate: r.date,
            createdAt: AppClock.now().millisecondsSinceEpoch,
          );
          applyToHabit(h, r);
          await habits.insert(h, r.mask);
          final saved = (await habits.all()).firstWhere((x) => x.habit.id == h.id);
          await _link('h', h.id!, e.key, itemFromHabit(saved).canon);
        }
        report.imported++;
      } catch (_) {
        report.failed++;
      }
    }

    // New items here: add them to the calendar (finished tasks are not sent
    // unless they were already there).
    final toPush = <(String, int, SyncItem)>[
      for (final t in unlinkedTasks.values)
        if (!seenLocal.contains('t${t.id}') && !t.isCompleted) ('t', t.id!, itemFromTask(t)!),
      for (final h in unlinkedHabits.values)
        if (!seenLocal.contains('h${h.habit.id}')) ('h', h.habit.id!, itemFromHabit(h)),
    ];
    for (final (kind, id, item) in toPush) {
      try {
        final eventId = await native.syncInsertEvent(item.toEvent(calendarId));
        if (eventId == null) throw StateError('insert');
        await _link(kind, id, eventId, item.canon);
        report.pushed++;
      } catch (_) {
        report.failed++;
      }
    }
    return report;
  }

  /// Applies a calendar change to the task/habit. Returns its new canon.
  Future<String?> _applyRemote(String kind, int id, SyncItem r) async {
    if (kind == 't') {
      final before = await tasks.getTask(id);
      if (before == null) return null;
      final edited = before.copy();
      applyToTask(edited, r);
      await tasks.updateTask(edited, before);
      return itemFromTask(edited)?.canon;
    }
    final h = (await habits.all()).where((x) => x.habit.id == id).firstOrNull;
    if (h == null) return null;
    final edited = Habit.fromMap(h.habit.toMap());
    applyToHabit(edited, r);
    await habits.update(edited, r.mask, today: today);
    final after = (await habits.all()).where((x) => x.habit.id == id).firstOrNull;
    return after == null ? null : itemFromHabit(after).canon;
  }
}
