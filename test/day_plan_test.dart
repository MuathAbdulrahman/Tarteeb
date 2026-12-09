import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/calendar/phone_calendar.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/domain/day_plan.dart';
import 'package:tarteeb/domain/task_models.dart';

int at(int h, [int m = 0, int d = 14]) => DateTime(2024, 10, d, h, m).millisecondsSinceEpoch;

PhoneEvent ev(String title, int begin, int end, {bool allDay = false, int availability = 0}) => PhoneEvent(
      eventId: title.hashCode,
      begin: begin,
      end: end,
      title: title,
      allDay: allDay,
      calendarId: 1,
      location: '',
      recurring: false,
      availability: availability,
      color: 0,
    );

TaskItem task(String title, {Day? due, int? minutes, bool done = false}) => TaskItem(
      title: title,
      dueDate: due,
      dueMinutes: minutes,
      status: done ? TaskStatus.completed : TaskStatus.notStarted,
      createdAt: 0,
      updatedAt: 0,
    )..id = title.hashCode;

void main() {
  const day = Day(2024, 10, 14);

  test('merge and gaps', () {
    expect(mergeIntervals([(600, 660), (630, 700), (800, 900)]), [(600, 700), (800, 900)]);
    expect(mergeIntervals([(600, 660), (660, 700)]), [(600, 700)]);
    expect(freeGaps([(600, 700), (800, 900)], 480, 1320), [(480, 600), (700, 800), (900, 1320)]);
    // Gaps under 30 minutes are not offered.
    expect(freeGaps([(600, 700), (710, 900)], 600, 900), isEmpty);
  });

  test('busy, free, conflicts, now and next', () {
    final events = [
      ev('Standup', at(9), at(9, 30)),
      ev('Review', at(9, 15), at(10)), // overlaps standup
      ev('Lunch', at(13), at(14)),
      ev('Holiday', DateTime.utc(2024, 10, 14).millisecondsSinceEpoch,
          DateTime.utc(2024, 10, 15).millisecondsSinceEpoch,
          allDay: true),
      ev('Optional', at(16), at(17), availability: 1), // marked free
    ];
    final plan = buildDayPlan(day, events, const [], now: DateTime(2024, 10, 14, 9, 20));
    expect(plan.allDay.map((e) => e.title), ['Holiday']);
    expect(plan.conflicts, 1);
    expect(plan.timed.where((x) => x.conflict).map((x) => x.event!.title), containsAll(['Standup', 'Review']));
    expect(plan.busy, [(540, 600), (780, 840)]);
    expect(plan.busyMinutes, 120);
    // 8:00–22:00 is 840 minutes; 120 busy.
    expect(plan.freeMinutes, 720);
    // After 9:20: 10:00–13:00 (180) + 14:00–22:00 (480).
    expect(plan.freeAheadMinutes, 660);
    expect(plan.current!.title, 'Standup');
    expect(plan.next!.title, 'Lunch');
  });

  test('tomorrow has no now/next and counts all free time', () {
    final plan = buildDayPlan(day, [ev('A', at(10), at(11))], const [], now: DateTime(2024, 10, 13, 20));
    expect(plan.current, isNull);
    expect(plan.next, isNull);
    expect(plan.freeAheadMinutes, plan.freeMinutes);
    expect(plan.freeMinutes, 840 - 60);
  });

  test('availability hours are respected', () {
    final plan = buildDayPlan(day, [ev('A', at(7), at(9))], const [],
        now: DateTime(2024, 10, 13), availStart: 8 * 60, availEnd: 12 * 60);
    expect(plan.free, [(540, 720)]);
  });

  test('event crossing midnight is clipped to the day', () {
    final plan = buildDayPlan(day, [ev('Night', at(23, 0, 13), at(1, 0, 14))], const [], now: DateTime(2024, 10, 13));
    expect(plan.busy, [(0, 60)]);
  });

  test('tasks: timed ones join the agenda, overdue only on today, progress', () {
    final tasks = [
      task('timed', due: day, minutes: 11 * 60),
      task('untimed', due: day),
      task('done', due: day, done: true),
      task('late', due: const Day(2024, 10, 10)),
      task('late but done', due: const Day(2024, 10, 9), done: true),
      task('someday'),
    ];
    final plan = buildDayPlan(day, const [], tasks, now: DateTime(2024, 10, 14, 8));
    expect(plan.timed.single.task!.title, 'timed');
    expect(plan.dueOpen.map((t) => t.title), ['timed', 'untimed']);
    expect(plan.dueDone.single.title, 'done');
    expect(plan.dueTotal, 3);
    expect(plan.overdue.single.title, 'late');
    // Tasks never take up time.
    expect(plan.busyMinutes, 0);

    final tomorrow = buildDayPlan(day.addDays(1), const [], tasks, now: DateTime(2024, 10, 14, 8));
    expect(tomorrow.overdue, isEmpty);
  });

  test('empty day', () {
    final plan = buildDayPlan(day, const [], const [], now: DateTime(2024, 10, 14, 8));
    expect(plan.isEmpty, isTrue);
    expect(plan.free, [(480, 1320)]);
  });
}
