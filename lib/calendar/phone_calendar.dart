import '../capture/capture_models.dart';
import '../capture/recurrence.dart';
import '../core/day.dart';
import '../domain/finance_logic.dart' show normalizeMerchant;

/// A calendar on the phone (Google account, Samsung, local…).
class PhoneCalendar {
  final int id;
  final String name;
  final String account;
  final int color;
  final bool writable;
  final bool visible;
  final bool primary;

  const PhoneCalendar({
    required this.id,
    required this.name,
    required this.account,
    required this.color,
    required this.writable,
    required this.visible,
    required this.primary,
  });

  factory PhoneCalendar.fromMap(Map<Object?, Object?> m) => PhoneCalendar(
        id: (m['id'] as num).toInt(),
        name: (m['name'] as String?) ?? '',
        account: (m['account'] as String?) ?? '',
        color: (m['color'] as num?)?.toInt() ?? 0xFF3B7DD8,
        writable: m['writable'] == true,
        visible: m['visible'] == true,
        primary: m['primary'] == true,
      );
}

/// One occurrence of a phone calendar event. Read only: Tarteeb never changes it.
class PhoneEvent {
  final int eventId;
  final int begin;
  final int end;
  final String title;
  final bool allDay;
  final int calendarId;
  final String location;
  final bool recurring;

  /// 0 busy, 1 free, 2 tentative.
  final int availability;
  final int color;

  const PhoneEvent({
    required this.eventId,
    required this.begin,
    required this.end,
    required this.title,
    required this.allDay,
    required this.calendarId,
    required this.location,
    required this.recurring,
    required this.availability,
    required this.color,
  });

  factory PhoneEvent.fromMap(Map<Object?, Object?> m) => PhoneEvent(
        eventId: (m['eventId'] as num).toInt(),
        begin: (m['begin'] as num).toInt(),
        end: (m['end'] as num).toInt(),
        title: (m['title'] as String?) ?? '',
        allDay: m['allDay'] == true,
        calendarId: (m['calendarId'] as num).toInt(),
        location: (m['location'] as String?) ?? '',
        recurring: m['recurring'] == true,
        availability: (m['availability'] as num?)?.toInt() ?? 0,
        color: (m['color'] as num?)?.toInt() ?? 0,
      );

  /// All-day events are stored at UTC midnight; timed events in local time.
  Day get startDay => allDay
      ? Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(begin, isUtc: true))
      : Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(begin));

  Day get lastDay {
    if (allDay) {
      final e = Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(end, isUtc: true)).addDays(-1);
      return e.isBefore(startDay) ? startDay : e;
    }
    final e = Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(end > begin ? end - 1 : begin));
    return e;
  }

  bool occursOn(Day d) => !d.isBefore(startDay) && !d.isAfter(lastDay);

  /// Counts as busy time for conflicts and free time.
  bool get busy => !allDay && availability != 1;
}

/// Events on [day], all-day first, then by start.
List<PhoneEvent> eventsOnDay(Iterable<PhoneEvent> events, Day day) {
  final l = events.where((e) => e.occursOn(day)).toList();
  l.sort((a, b) {
    if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
    return a.begin.compareTo(b.begin);
  });
  return l;
}

class SlotCheck {
  final List<PhoneEvent> conflicts;
  final List<PhoneEvent> duplicates;
  const SlotCheck(this.conflicts, this.duplicates);
  bool get clear => conflicts.isEmpty && duplicates.isEmpty;
}

/// Overlaps with busy events, and events that look like the same appointment
/// (same title at the same start).
SlotCheck checkSlots(List<(int, int)> slots, String title, bool allDay, Iterable<PhoneEvent> events) {
  final conflicts = <PhoneEvent>{};
  final dups = <PhoneEvent>{};
  final t = normalizeMerchant(title);
  for (final (s, e) in slots) {
    for (final ev in events) {
      final sameTitle = t.isNotEmpty && normalizeMerchant(ev.title) == t;
      if (allDay) {
        final day = Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(s, isUtc: true));
        if (sameTitle && ev.occursOn(day)) dups.add(ev);
        continue;
      }
      if (sameTitle && ev.begin == s) {
        dups.add(ev);
        continue;
      }
      if (ev.busy && s < ev.end && ev.begin < e) conflicts.add(ev);
    }
  }
  return SlotCheck(conflicts.toList(), dups.toList());
}

/// What will be written to the phone calendar for a confirmed draft.
class NewEventPlan {
  final int calendarId;
  final String title;
  final String location;
  final int start;
  final int end;
  final bool allDay;
  final String? rrule;

  /// Occurrences to check for conflicts (first ones, at most 30 in 120 days).
  final List<(int, int)> slots;

  const NewEventPlan({
    required this.calendarId,
    required this.title,
    required this.location,
    required this.start,
    required this.end,
    required this.allDay,
    required this.rrule,
    required this.slots,
  });

  Map<String, Object?> toArgs() => {
        'calendarId': calendarId,
        'title': title,
        'location': location,
        'start': start,
        'end': end,
        'allDay': allDay,
        'rrule': rrule,
      };
}

(int, int) _bounds(Day d, int? startMin, int? durationMin) {
  if (startMin == null) {
    final s = DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch;
    return (s, s + const Duration(days: 1).inMilliseconds);
  }
  final s = d.atMinutes(startMin).millisecondsSinceEpoch;
  final e = d.atMinutes(startMin + (durationMin ?? 60)).millisecondsSinceEpoch;
  return (s, e);
}

NewEventPlan planEvent(CaptureDraft d, int calendarId) {
  final date = d.date!;
  final allDay = d.startMin == null;
  final (s, e) = _bounds(date, d.startMin, d.durationMin);
  final rec = d.recurrence;
  final slots = <(int, int)>[];
  if (rec == null) {
    slots.add((s, e));
  } else {
    for (final day in expandOccurrences(rec, date, date, date.addDays(120), max: 30)) {
      slots.add(_bounds(day, d.startMin, d.durationMin));
    }
  }
  return NewEventPlan(
    calendarId: calendarId,
    title: d.title.trim(),
    location: d.location.trim(),
    start: s,
    end: e,
    allDay: allDay,
    rrule: rec == null ? null : toRRule(rec, date, allDay: allDay),
    slots: slots,
  );
}
