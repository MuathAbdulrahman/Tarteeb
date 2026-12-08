import 'package:sqflite/sqflite.dart';

import '../core/day.dart';

/// A reminder that repeats during the day, e.g. drink water every hour
/// between 8:00 and 22:00. Shown as a local notification only.
class IntervalReminder {
  int? id;
  String title;
  int intervalMin;
  int startMin;
  int endMin;
  int weekdayMask;
  bool enabled;
  int createdAt;

  IntervalReminder({
    this.id,
    required this.title,
    required this.intervalMin,
    required this.startMin,
    required this.endMin,
    this.weekdayMask = 0x7F,
    this.enabled = true,
    this.createdAt = 0,
  });

  /// Times of day this reminder fires (minutes after midnight).
  List<int> get slots => [for (var m = startMin; m <= endMin; m += intervalMin) m];

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'interval_min': intervalMin,
        'start_min': startMin,
        'end_min': endMin,
        'weekday_mask': weekdayMask,
        'enabled': enabled ? 1 : 0,
        'created_at': createdAt,
      };

  factory IntervalReminder.fromMap(Map<String, Object?> m) => IntervalReminder(
        id: m['id'] as int?,
        title: m['title'] as String,
        intervalMin: m['interval_min'] as int,
        startMin: m['start_min'] as int,
        endMin: m['end_min'] as int,
        weekdayMask: (m['weekday_mask'] as int?) ?? 0x7F,
        enabled: ((m['enabled'] as int?) ?? 1) == 1,
        createdAt: (m['created_at'] as int?) ?? 0,
      );
}

class IntervalReminderRepo {
  final Database db;
  IntervalReminderRepo(this.db);

  Future<List<IntervalReminder>> all() async =>
      (await db.query('interval_reminders', orderBy: 'id')).map(IntervalReminder.fromMap).toList();

  Future<IntervalReminder> insert(IntervalReminder r) async {
    r.createdAt = AppClock.now().millisecondsSinceEpoch;
    r.id = await db.insert('interval_reminders', r.toMap()..remove('id'));
    return r;
  }

  Future<void> setEnabled(int id, bool enabled) async {
    await db.update('interval_reminders', {'enabled': enabled ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> delete(int id) async {
    await db.delete('interval_reminders', where: 'id = ?', whereArgs: [id]);
  }
}
