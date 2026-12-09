import '../core/day.dart';

/// Recurrence supported by quick capture and by the Android calendar
/// provider (RFC 5545 RRULE subset).
enum RecurFreq { daily, weekly, monthly, yearly }

class RecurrenceSpec {
  final RecurFreq freq;
  final int interval;

  /// Weekly only. Bit i = weekday i (0 = Sunday). 0 means "the start day's weekday".
  final int weekdayMask;
  final Day? until;
  final int? count;

  const RecurrenceSpec(this.freq, {this.interval = 1, this.weekdayMask = 0, this.until, this.count});

  RecurrenceSpec copyWith({
    RecurFreq? freq,
    int? interval,
    int? weekdayMask,
    Day? until,
    int? count,
    bool clearUntil = false,
    bool clearCount = false,
  }) =>
      RecurrenceSpec(
        freq ?? this.freq,
        interval: interval ?? this.interval,
        weekdayMask: weekdayMask ?? this.weekdayMask,
        until: clearUntil ? null : (until ?? this.until),
        count: clearCount ? null : (count ?? this.count),
      );

  int maskFor(Day start) => weekdayMask == 0 ? (1 << start.weekdayIndex) : weekdayMask;

  @override
  bool operator ==(Object o) =>
      o is RecurrenceSpec &&
      o.freq == freq &&
      o.interval == interval &&
      o.weekdayMask == weekdayMask &&
      o.until == until &&
      o.count == count;

  @override
  int get hashCode => Object.hash(freq, interval, weekdayMask, until, count);

  @override
  String toString() => 'Recurrence($freq, every $interval, mask $weekdayMask, until $until, count $count)';
}

/// Moves [start] forward to the first day the rule actually produces, so the
/// event's first date (DTSTART) is always an occurrence.
Day alignStart(RecurrenceSpec r, Day start) {
  if (r.freq != RecurFreq.weekly) return start;
  final mask = r.maskFor(start);
  var d = start;
  for (var i = 0; i < 7; i++) {
    if ((mask >> d.weekdayIndex) & 1 == 1) return d;
    d = d.addDays(1);
  }
  return start;
}

int _monthsBetween(Day a, Day b) => (b.year - a.year) * 12 + (b.month - a.month);

/// Whether [d] (on or after [start]) matches the rule pattern, ignoring the
/// end conditions. Follows RFC 5545 semantics, as Android calendars do:
/// a monthly rule on the 31st skips months without a 31st, and a yearly rule
/// on Feb 29 only occurs in leap years. Weeks start on Sunday (WKST=SU).
bool _matches(RecurrenceSpec r, Day start, Day d) {
  switch (r.freq) {
    case RecurFreq.daily:
      return d.differenceInDays(start) % r.interval == 0;
    case RecurFreq.weekly:
      if ((r.maskFor(start) >> d.weekdayIndex) & 1 != 1) return false;
      final weeks = startOfWeek(d, 0).differenceInDays(startOfWeek(start, 0)) ~/ 7;
      return weeks % r.interval == 0;
    case RecurFreq.monthly:
      return d.day == start.day && _monthsBetween(start, d) % r.interval == 0;
    case RecurFreq.yearly:
      return d.month == start.month && d.day == start.day && (d.year - start.year) % r.interval == 0;
  }
}

/// Occurrence days from [start] that fall within [from]..[to] (inclusive).
List<Day> expandOccurrences(RecurrenceSpec r, Day start, Day from, Day to, {int max = 1000}) {
  final out = <Day>[];
  var seen = 0;
  var d = start;
  var guard = 0;
  while (!d.isAfter(to) && guard < 40000) {
    guard++;
    if (r.until != null && d.isAfter(r.until!)) break;
    if (_matches(r, start, d)) {
      seen++;
      if (r.count != null && seen > r.count!) break;
      if (!d.isBefore(from)) {
        out.add(d);
        if (out.length >= max) break;
      }
    }
    d = d.addDays(1);
  }
  return out;
}

const _byDay = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];

String _two(int v) => v.toString().padLeft(2, '0');

/// RRULE value for the Android calendar provider.
String toRRule(RecurrenceSpec r, Day start, {required bool allDay}) {
  final parts = <String>[];
  switch (r.freq) {
    case RecurFreq.daily:
      parts.add('FREQ=DAILY');
      break;
    case RecurFreq.weekly:
      parts.add('FREQ=WEEKLY');
      break;
    case RecurFreq.monthly:
      parts.add('FREQ=MONTHLY');
      break;
    case RecurFreq.yearly:
      parts.add('FREQ=YEARLY');
      break;
  }
  if (r.interval > 1) parts.add('INTERVAL=${r.interval}');
  if (r.freq == RecurFreq.weekly) {
    final mask = r.maskFor(start);
    final days = [for (var i = 0; i < 7; i++) if ((mask >> i) & 1 == 1) _byDay[i]];
    parts.add('WKST=SU');
    parts.add('BYDAY=${days.join(',')}');
  }
  if (r.count != null) {
    parts.add('COUNT=${r.count}');
  } else if (r.until != null) {
    final u = r.until!;
    if (allDay) {
      parts.add('UNTIL=${u.year}${_two(u.month)}${_two(u.day)}');
    } else {
      final utc = DateTime(u.year, u.month, u.day, 23, 59, 59).toUtc();
      parts.add('UNTIL=${utc.year}${_two(utc.month)}${_two(utc.day)}T${_two(utc.hour)}${_two(utc.minute)}${_two(utc.second)}Z');
    }
  }
  return parts.join(';');
}

/// Compact text form for storage: "weekly;1;5;2025-01-31;" (freq;interval;mask;until;count).
String encodeRecurrence(RecurrenceSpec r) =>
    '${r.freq.name};${r.interval};${r.weekdayMask};${r.until?.toIso() ?? ''};${r.count ?? ''}';

RecurrenceSpec? decodeRecurrence(String? s) {
  if (s == null || s.isEmpty) return null;
  final p = s.split(';');
  if (p.length != 5) return null;
  RecurFreq? f;
  for (final x in RecurFreq.values) {
    if (x.name == p[0]) f = x;
  }
  final interval = int.tryParse(p[1]);
  final mask = int.tryParse(p[2]);
  if (f == null || interval == null || interval < 1 || mask == null || mask < 0 || mask > 0x7F) return null;
  return RecurrenceSpec(f,
      interval: interval, weekdayMask: mask, until: Day.tryParse(p[3]), count: p[4].isEmpty ? null : int.tryParse(p[4]));
}

/// The occurrence after [current] for a repeating item anchored at [current]
/// (count includes [current]). Null when the rule has ended.
Day? nextOccurrence(RecurrenceSpec r, Day current) {
  if (r.count != null && r.count! <= 1) return null;
  final anchored = r.freq == RecurFreq.weekly && r.weekdayMask == 0
      ? r.copyWith(weekdayMask: 1 << current.weekdayIndex, clearCount: true)
      : r.copyWith(clearCount: true);
  final l = expandOccurrences(anchored, current, current.addDays(1), current.addDays(800), max: 1);
  return l.isEmpty ? null : l.first;
}

/// The rule carried to the next occurrence (one fewer when counted).
RecurrenceSpec carryRecurrence(RecurrenceSpec r) => r.count == null ? r : r.copyWith(count: r.count! - 1);
