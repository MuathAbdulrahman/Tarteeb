import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/calendar/phone_calendar.dart';
import 'package:tarteeb/capture/free_query.dart';
import 'package:tarteeb/capture/recurrence.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/domain/habit_models.dart';
import 'package:tarteeb/domain/task_models.dart';
import 'package:tarteeb/notifications/reminder_planner.dart';
import 'package:tarteeb/state/snapshot.dart';

// Monday 14 Oct 2024, 9:20.
final now = DateTime(2024, 10, 14, 9, 20);
const today = Day(2024, 10, 14);

int at(int d, int h, [int m = 0]) => DateTime(2024, 10, d, h, m).millisecondsSinceEpoch;

PhoneEvent ev(int d, int h1, int h2) => PhoneEvent(
      eventId: d * 100 + h1,
      begin: at(d, h1),
      end: at(d, h2),
      title: 'x',
      allDay: false,
      calendarId: 1,
      location: '',
      recurring: false,
      availability: 0,
      color: 0,
    );

void main() {
  group('free-time questions', () {
    FreeQuery? q(String s) => parseFreeQuery(s, now: now);

    test('only questions about free time are recognized', () {
      expect(q('اجتماع بكرة الساعة 10'), isNull);
      expect(q('ذكرني أشرب موية كل ساعة'), isNull);
      expect(q('أبي ساعتين فاضية بكرة'), isNotNull);
      expect(q('متى أكون فاضي الخميس؟'), isNotNull);
      expect(q('find 2 hours free time tomorrow'), isNotNull);
    });

    test('length, day and part of day', () {
      final a = q('أبي ساعتين فاضية بكرة')!;
      expect(a.minMinutes, 120);
      expect(a.from, today.addDays(1));
      expect(a.days, 1);

      final b = q('أبي نص ساعة فاضية اليوم')!;
      expect(b.minMinutes, 30);
      expect(b.from, today);

      final c = q('ابغى 3 ساعات فاضي هالأسبوع')!;
      expect(c.minMinutes, 180);
      expect(c.days, 7);

      final d = q('وقت فاضي ساعة ونص بكرة العصر')!;
      expect(d.minMinutes, 90);
      expect(d.winStart, 900);
      expect(d.winEnd, 1080);

      final e = q('متى فاضي؟')!;
      expect(e.minMinutes, 60);
      expect(e.anyDay, isTrue);
      expect(e.from, today);
    });

    test('slots respect appointments, length, now and the day hours', () {
      final events = [ev(14, 10, 12), ev(14, 13, 18), ev(15, 9, 17)];
      final today2h = findFreeSlots(const FreeQuery(from: today, days: 1, minMinutes: 120), events, now: now);
      // 9:30-10:00 too short, 12-13 too short, 18:00-22:00 fits.
      expect(today2h, [const FreeSlot(today, 1080, 1320)]);

      final tomorrow = findFreeSlots(FreeQuery(from: today.addDays(1), days: 1, minMinutes: 60), events, now: now);
      expect(tomorrow, [FreeSlot(today.addDays(1), 480, 540), FreeSlot(today.addDays(1), 1020, 1320)]);

      final afternoon = findFreeSlots(
          FreeQuery(from: today.addDays(2), days: 1, minMinutes: 60, winStart: 900, winEnd: 1080), events,
          now: now);
      expect(afternoon, [FreeSlot(today.addDays(2), 900, 1080)]);
    });
  });

  group('repeating tasks: rules', () {
    test('encode/decode round trip and bad input', () {
      final r = RecurrenceSpec(RecurFreq.weekly, interval: 2, weekdayMask: 5, until: const Day(2025, 1, 31));
      expect(decodeRecurrence(encodeRecurrence(r)), r);
      const m = RecurrenceSpec(RecurFreq.monthly, count: 3);
      expect(decodeRecurrence(encodeRecurrence(m)), m);
      expect(decodeRecurrence('nonsense'), isNull);
      expect(decodeRecurrence(null), isNull);
    });

    test('next occurrence', () {
      expect(nextOccurrence(const RecurrenceSpec(RecurFreq.daily), today), today.addDays(1));
      // Sunday and Tuesday; from Monday the next is Tuesday.
      expect(nextOccurrence(const RecurrenceSpec(RecurFreq.weekly, weekdayMask: 1 | 4), today), const Day(2024, 10, 15));
      expect(nextOccurrence(const RecurrenceSpec(RecurFreq.monthly), const Day(2024, 1, 25)), const Day(2024, 2, 25));
      // Ends.
      expect(nextOccurrence(RecurrenceSpec(RecurFreq.daily, until: today), today), isNull);
      expect(nextOccurrence(const RecurrenceSpec(RecurFreq.daily, count: 1), today), isNull);
      expect(carryRecurrence(const RecurrenceSpec(RecurFreq.daily, count: 3)).count, 2);
    });
  });

  test('snapshot holds open dated tasks and habits only', () {
    final tasks = [
      TaskItem(title: 'due', dueDate: today, dueMinutes: 600, createdAt: 0, updatedAt: 0),
      TaskItem(title: 'late', dueDate: today.addDays(-3), createdAt: 0, updatedAt: 0),
      TaskItem(title: 'done', dueDate: today, status: TaskStatus.completed, createdAt: 0, updatedAt: 0),
      TaskItem(title: 'far', dueDate: today.addDays(30), createdAt: 0, updatedAt: 0),
      TaskItem(title: 'someday', createdAt: 0, updatedAt: 0),
    ];
    final h = HabitWithData(
      Habit(id: 1, name: 'موية', icon: 'water', color: 0, startDate: today.addDays(-10), createdAt: 0),
      [HabitSchedule(id: 1, habitId: 1, effectiveFrom: today.addDays(-10), weekdayMask: 0x7F)],
      {today},
    );
    final j = jsonDecode(buildSnapshot(
      language: 'ar',
      calendarIds: [1],
      availStart: 480,
      availEnd: 1320,
      tasks: tasks,
      habits: [h],
      today: today,
    )) as Map<String, Object?>;
    expect((j['tasks'] as List).map((e) => (e as Map)['t']), ['due', 'late']);
    expect(((j['habits'] as List).single as Map)['done'], [today.toIso()]);
    expect(j['cals'], [1]);
  });

  test('day summaries are planned as daily reminders worded on the phone', () {
    final specs = planReminders(
      tasks: const [],
      habits: const [],
      taskReminders: true,
      habitReminders: true,
      now: now,
      taskBody: (_) => '',
      habitBody: (_) => '',
      briefMorningAt: 450,
      briefEveningAt: null,
    );
    final m = specs.single;
    expect(m.id, kBriefMorningId);
    expect(m.brief, 'morning');
    expect(m.kind, 'weekly');
    expect(m.weekdayMask, 0x7F);
    expect(m.minutes, 450);
  });
}
