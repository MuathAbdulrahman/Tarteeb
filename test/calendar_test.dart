import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/calendar/phone_calendar.dart';
import 'package:tarteeb/capture/capture_parser.dart';
import 'package:tarteeb/core/day.dart';

PhoneEvent ev(int id, DateTime s, DateTime e, {String title = 'x', bool allDay = false, int avail = 0}) => PhoneEvent(
      eventId: id,
      begin: s.millisecondsSinceEpoch,
      end: e.millisecondsSinceEpoch,
      title: title,
      allDay: allDay,
      calendarId: 1,
      location: '',
      recurring: false,
      availability: avail,
      color: 0,
    );

void main() {
  test('SAFETY: native calendar code never updates or deletes events', () {
    final kt = File('android/app/src/main/kotlin/com/tarteeb/tarteeb/CalendarBridge.kt').readAsStringSync();
    final main = File('android/app/src/main/kotlin/com/tarteeb/tarteeb/MainActivity.kt').readAsStringSync();
    for (final src in [kt, main]) {
      expect(src.contains('contentResolver.update'), isFalse);
      expect(src.contains('contentResolver.delete'), isFalse);
      expect(src.contains('applyBatch'), isFalse);
    }
    // Exactly one insert, of a new event.
    expect('contentResolver.insert'.allMatches(kt).length, 1);
    final dart = File('lib/calendar/calendar_service.dart').readAsStringSync();
    expect(dart.contains('deleteEvent'), isFalse);
    expect(dart.contains('updateEvent'), isFalse);
  });

  test('SAFETY: two-way sync only changes or deletes events after checking they are in the sync calendar', () {
    final kt = File('android/app/src/main/kotlin/com/tarteeb/tarteeb/CalendarSync.kt').readAsStringSync();
    expect(kt.contains('applyBatch'), isFalse);
    // Split into functions; each one that updates or deletes must check first.
    final funs = kt.split(RegExp(r'\n    (?:private )?fun '));
    var writers = 0;
    for (final f in funs.skip(1)) {
      final w = [f.indexOf('contentResolver.update'), f.indexOf('contentResolver.delete')].where((i) => i >= 0);
      if (w.isEmpty) continue;
      writers++;
      final guard = f.indexOf('requireInSyncCalendar(ctx, calendarId, eventId)');
      expect(guard, greaterThanOrEqualTo(0), reason: f.split('(').first);
      expect(w.every((i) => i > guard), isTrue, reason: f.split('(').first);
    }
    expect(writers, 2, reason: 'update and delete');
    // The guard compares the event's own calendar with the chosen one.
    expect(kt, contains('c.getLong(0) == calendarId'));
  });

  test('conflicts and duplicates', () {
    final events = [
      ev(1, DateTime(2026, 12, 9, 10), DateTime(2026, 12, 9, 11), title: 'اجتماع الفريق'),
      ev(2, DateTime(2026, 12, 9, 12), DateTime(2026, 12, 9, 13), title: 'free', avail: 1),
      ev(3, DateTime.utc(2026, 12, 9), DateTime.utc(2026, 12, 10), title: 'إجازة', allDay: true),
    ];
    final slot = (DateTime(2026, 12, 9, 10, 30).millisecondsSinceEpoch, DateTime(2026, 12, 9, 12, 30).millisecondsSinceEpoch);
    final r = checkSlots([slot], 'غداء', false, events);
    expect(r.conflicts.map((e) => e.eventId), [1]); // free and all-day events are not busy
    final dup = checkSlots(
        [(DateTime(2026, 12, 9, 10).millisecondsSinceEpoch, DateTime(2026, 12, 9, 11).millisecondsSinceEpoch)],
        'اجتماع  الفريق',
        false,
        events);
    expect(dup.duplicates.map((e) => e.eventId), [1]);
    final touching = checkSlots(
        [(DateTime(2026, 12, 9, 11).millisecondsSinceEpoch, DateTime(2026, 12, 9, 12).millisecondsSinceEpoch)],
        'b',
        false,
        events);
    expect(touching.clear, isTrue);
  });

  test('all-day events stay on their date', () {
    final e = ev(3, DateTime.utc(2026, 12, 9), DateTime.utc(2026, 12, 11), allDay: true);
    expect(e.occursOn(const Day(2026, 12, 9)), isTrue);
    expect(e.occursOn(const Day(2026, 12, 10)), isTrue);
    expect(e.occursOn(const Day(2026, 12, 11)), isFalse);
  });

  test('overnight timed event appears on both days', () {
    final e = ev(4, DateTime(2026, 12, 9, 22), DateTime(2026, 12, 10, 2));
    expect(e.occursOn(const Day(2026, 12, 9)), isTrue);
    expect(e.occursOn(const Day(2026, 12, 10)), isTrue);
    expect(e.occursOn(const Day(2026, 12, 11)), isFalse);
  });

  test('event plan from a parsed draft', () {
    final now = DateTime(2026, 12, 8, 13);
    final d = parseCapture('النادي كل سبت الساعة 6 مساء لمدة ساعتين إلى نهاية 2030', now: now);
    final plan = planEvent(d, 7);
    expect(plan.calendarId, 7);
    expect(plan.title, 'النادي');
    expect(plan.allDay, isFalse);
    expect(plan.start, DateTime(2026, 12, 12, 18).millisecondsSinceEpoch);
    expect(plan.end, DateTime(2026, 12, 12, 20).millisecondsSinceEpoch);
    expect(plan.rrule, startsWith('FREQ=WEEKLY;WKST=SU;BYDAY=SA;UNTIL='));
    expect(plan.slots.length, greaterThan(10));

    final allDay = planEvent(parseCapture('إجازة 25/12', now: now), 7);
    expect(allDay.allDay, isTrue);
    expect(allDay.start, DateTime.utc(2026, 12, 25).millisecondsSinceEpoch);
  });
}
