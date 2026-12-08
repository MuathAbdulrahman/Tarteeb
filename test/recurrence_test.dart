import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/capture/recurrence.dart';
import 'package:tarteeb/core/day.dart';

void main() {
  test('weekly on chosen days', () {
    const r = RecurrenceSpec(RecurFreq.weekly, weekdayMask: (1 << 0) | (1 << 2));
    final occ = expandOccurrences(r, const Day(2026, 12, 13), const Day(2026, 12, 13), const Day(2026, 12, 27));
    expect(occ, [
      const Day(2026, 12, 13),
      const Day(2026, 12, 15),
      const Day(2026, 12, 20),
      const Day(2026, 12, 22),
      const Day(2026, 12, 27),
    ]);
  });

  test('every two weeks', () {
    const r = RecurrenceSpec(RecurFreq.weekly, interval: 2);
    final occ = expandOccurrences(r, const Day(2026, 12, 13), const Day(2026, 12, 1), const Day(2027, 1, 31));
    expect(occ, [const Day(2026, 12, 13), const Day(2026, 12, 27), const Day(2027, 1, 10), const Day(2027, 1, 24)]);
  });

  test('monthly on the 31st skips short months (RFC 5545)', () {
    const r = RecurrenceSpec(RecurFreq.monthly);
    final occ = expandOccurrences(r, const Day(2027, 1, 31), const Day(2027, 1, 1), const Day(2027, 6, 30));
    expect(occ, [const Day(2027, 1, 31), const Day(2027, 3, 31), const Day(2027, 5, 31)]);
  });

  test('yearly on Feb 29 only in leap years', () {
    const r = RecurrenceSpec(RecurFreq.yearly);
    final occ = expandOccurrences(r, const Day(2028, 2, 29), const Day(2028, 1, 1), const Day(2036, 12, 31));
    expect(occ, [const Day(2028, 2, 29), const Day(2032, 2, 29), const Day(2036, 2, 29)]);
  });

  test('count and until', () {
    const c = RecurrenceSpec(RecurFreq.daily, count: 3);
    expect(expandOccurrences(c, const Day(2026, 12, 8), const Day(2026, 12, 1), const Day(2026, 12, 31)).length, 3);
    const u = RecurrenceSpec(RecurFreq.daily, until: Day(2026, 12, 10));
    expect(expandOccurrences(u, const Day(2026, 12, 8), const Day(2026, 12, 1), const Day(2026, 12, 31)).length, 3);
  });

  test('alignStart moves to the first matching weekday', () {
    const r = RecurrenceSpec(RecurFreq.weekly, weekdayMask: 1 << 6);
    expect(alignStart(r, const Day(2026, 12, 8)), const Day(2026, 12, 12));
  });

  test('RRULE strings', () {
    const w = RecurrenceSpec(RecurFreq.weekly, weekdayMask: (1 << 0) | (1 << 4), until: Day(2030, 12, 31));
    expect(toRRule(w, const Day(2026, 12, 13), allDay: true), 'FREQ=WEEKLY;WKST=SU;BYDAY=SU,TH;UNTIL=20301231');
    const m = RecurrenceSpec(RecurFreq.monthly, interval: 2, count: 5);
    expect(toRRule(m, const Day(2026, 12, 8), allDay: false), 'FREQ=MONTHLY;INTERVAL=2;COUNT=5');
    final timed = toRRule(w, const Day(2026, 12, 13), allDay: false);
    expect(timed, startsWith('FREQ=WEEKLY;WKST=SU;BYDAY=SU,TH;UNTIL=2030'));
    expect(timed, endsWith('Z'));
  });
}
