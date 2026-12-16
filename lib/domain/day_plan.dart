// "يومي": what a day looks like, computed only from real data (phone
// calendar occurrences and Tarteeb tasks). Pure functions, no I/O.
import '../calendar/phone_calendar.dart';
import '../core/day.dart';
import 'task_models.dart';

/// A timed item on the day's agenda.
class AgendaItem {
  final PhoneEvent? event;
  final TaskItem? task;

  /// Minutes from the start of the day (may be negative or > 1440 for events
  /// that started the day before or end the day after).
  final int start;
  final int? end;
  bool conflict = false;

  AgendaItem.event(PhoneEvent e, this.start, this.end) : event = e, task = null;
  AgendaItem.task(TaskItem t, this.start) : task = t, event = null, end = null;

  bool get isEvent => event != null;
}

class DayPlan {
  final Day day;
  final List<PhoneEvent> allDay;
  final List<AgendaItem> timed;

  /// Merged busy intervals (minutes in 0..1440).
  final List<(int, int)> busy;

  /// Free gaps inside the availability hours, at least [minGap] minutes.
  final List<(int, int)> free;
  final int busyMinutes;
  final int freeMinutes;

  /// Free minutes still ahead (today only; equals [freeMinutes] otherwise).
  final int freeAheadMinutes;
  final int conflicts;
  final PhoneEvent? current;
  final PhoneEvent? next;
  final List<TaskItem> overdue;
  final List<TaskItem> dueOpen;
  final List<TaskItem> dueDone;

  DayPlan({
    required this.day,
    required this.allDay,
    required this.timed,
    required this.busy,
    required this.free,
    required this.busyMinutes,
    required this.freeMinutes,
    required this.freeAheadMinutes,
    required this.conflicts,
    required this.current,
    required this.next,
    required this.overdue,
    required this.dueOpen,
    required this.dueDone,
  });

  int get dueTotal => dueOpen.length + dueDone.length;
  bool get isEmpty => allDay.isEmpty && timed.isEmpty && dueTotal == 0 && overdue.isEmpty;
}

int _minOf(Day day, int ms) => (ms - day.startLocal.millisecondsSinceEpoch) ~/ 60000;

/// Merges overlapping intervals.
List<(int, int)> mergeIntervals(Iterable<(int, int)> xs) {
  final l = xs.where((x) => x.$2 > x.$1).toList()..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(int, int)>[];
  for (final x in l) {
    if (out.isNotEmpty && x.$1 <= out.last.$2) {
      final last = out.removeLast();
      out.add((last.$1, x.$2 > last.$2 ? x.$2 : last.$2));
    } else {
      out.add(x);
    }
  }
  return out;
}

/// Gaps of at least [minGap] minutes inside [from, to] not covered by [busy].
List<(int, int)> freeGaps(List<(int, int)> busy, int from, int to, {int minGap = 30}) {
  final out = <(int, int)>[];
  var cur = from;
  for (final (s, e) in busy) {
    if (e <= cur) continue;
    if (s >= to) break;
    if (s - cur >= minGap) out.add((cur, s));
    if (e > cur) cur = e;
  }
  if (to - cur >= minGap) out.add((cur, to));
  return out;
}

int _sum(List<(int, int)> xs) => xs.fold(0, (a, x) => a + (x.$2 - x.$1));

DayPlan buildDayPlan(
  Day day,
  Iterable<PhoneEvent> events,
  Iterable<TaskItem> tasks, {
  required DateTime now,
  int availStart = 8 * 60,
  int availEnd = 22 * 60,
  int minGap = 30,
  List<(int, int)> routineBusy = const [],
}) {
  final today = Day.fromDateTime(now);
  final nowMin = day == today ? now.hour * 60 + now.minute : (day.isBefore(today) ? 1440 : -1);
  final dayEvents = eventsOnDay(events, day);
  final allDay = dayEvents.where((e) => e.allDay).toList();
  final timed = <AgendaItem>[];
  for (final e in dayEvents.where((e) => !e.allDay)) {
    timed.add(AgendaItem.event(e, _minOf(day, e.begin), _minOf(day, e.end)));
  }
  for (final t in tasks) {
    if (t.dueDate == day && t.dueMinutes != null && !t.isCompleted) {
      timed.add(AgendaItem.task(t, t.dueMinutes!));
    }
  }
  timed.sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : (a.isEvent ? 0 : 1) - (b.isEvent ? 0 : 1));

  // Conflicts: overlapping busy events.
  final busyItems = timed.where((x) => x.isEvent && x.event!.busy).toList();
  var conflicts = 0;
  for (var i = 0; i < busyItems.length; i++) {
    for (var j = i + 1; j < busyItems.length; j++) {
      final a = busyItems[i];
      final b = busyItems[j];
      if (a.start < b.end! && b.start < a.end!) {
        a.conflict = true;
        b.conflict = true;
        conflicts++;
      }
    }
  }

  final busy = mergeIntervals([
    for (final x in busyItems) (x.start < 0 ? 0 : x.start, x.end! > 1440 ? 1440 : x.end!),
    // Fixed routine such as working hours.
    ...routineBusy,
  ]);
  final lo = availStart < availEnd ? availStart : availEnd;
  final hi = availStart < availEnd ? availEnd : availStart;
  final free = freeGaps(busy, lo, hi, minGap: minGap);
  final freeMinutes = _sum(free);
  var ahead = 0;
  for (final (s, e) in free) {
    if (e <= nowMin) continue;
    ahead += e - (s > nowMin ? s : nowMin);
  }
  // Gaps shorter than minGap after trimming still count as real free time ahead.

  PhoneEvent? current;
  PhoneEvent? next;
  if (day == today) {
    for (final x in timed.where((x) => x.isEvent)) {
      if (x.start <= nowMin && nowMin < x.end!) current ??= x.event;
      if (x.start > nowMin) {
        next ??= x.event;
      }
    }
  }

  final dueToday = tasks.where((t) => t.dueDate == day).toList();
  return DayPlan(
    day: day,
    allDay: allDay,
    timed: timed,
    busy: busy,
    free: free,
    busyMinutes: _sum(busy),
    freeMinutes: freeMinutes,
    freeAheadMinutes: day == today ? ahead : (day.isBefore(today) ? 0 : freeMinutes),
    conflicts: conflicts,
    current: current,
    next: next,
    overdue: day == today
        ? (tasks.where((t) => !t.isCompleted && t.dueDate != null && t.dueDate!.isBefore(today)).toList()
          ..sort((a, b) => a.dueDate!.compareTo(b.dueDate!)))
        : const [],
    dueOpen: dueToday.where((t) => !t.isCompleted).toList()
      ..sort((a, b) => (a.dueMinutes ?? 2000).compareTo(b.dueMinutes ?? 2000)),
    dueDone: dueToday.where((t) => t.isCompleted).toList(),
  );
}
