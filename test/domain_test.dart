import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/data/interval_reminder_repo.dart';
import 'package:tarteeb/domain/habit_logic.dart';
import 'package:tarteeb/domain/habit_models.dart';
import 'package:tarteeb/domain/task_logic.dart';
import 'package:tarteeb/domain/task_models.dart';
import 'package:tarteeb/notifications/reminder_planner.dart';

int ms(int y, int m, int d, [int h = 12, int mi = 0]) => DateTime(y, m, d, h, mi).millisecondsSinceEpoch;

void main() {
  group('habits', () {
    HabitWithData habit(Day start, int mask, Set<Day> done, {List<HabitSchedule>? schedules}) {
      final h = Habit(id: 1, name: 'h', icon: 'check', color: 0, startDate: start, createdAt: 0);
      return HabitWithData(h, schedules ?? [HabitSchedule(habitId: 1, effectiveFrom: start, weekdayMask: mask)], done);
    }

    const start = Day(2024, 10, 1); // Tuesday

    test('daily streak, unfinished today does not break it', () {
      final h = habit(start, kAllWeekdaysMask, {const Day(2024, 10, 1), const Day(2024, 10, 2), const Day(2024, 10, 3)});
      final s = computeHabitStats(h, const Day(2024, 10, 4));
      expect(s.currentStreak, 3);
      expect(s.longestStreak, 3);
      expect(s.totalCompleted, 3);
      expect(s.doneToday, isFalse);
    });

    test('a missed past day breaks the streak', () {
      final h = habit(start, kAllWeekdaysMask, {const Day(2024, 10, 1), const Day(2024, 10, 3)});
      final s = computeHabitStats(h, const Day(2024, 10, 4));
      expect(s.currentStreak, 1);
      expect(s.longestStreak, 1);
    });

    test('unscheduled days do not break the streak', () {
      // Sunday, Tuesday, Thursday.
      const mask = (1 << 0) | (1 << 2) | (1 << 4);
      final h = habit(start, mask, {const Day(2024, 10, 1), const Day(2024, 10, 3), const Day(2024, 10, 6)});
      final s = computeHabitStats(h, const Day(2024, 10, 7));
      expect(s.currentStreak, 3);
    });

    test('future and duplicate completions are rejected', () {
      final h = habit(start, kAllWeekdaysMask, {const Day(2024, 10, 1)});
      const today = Day(2024, 10, 2);
      expect(validateCompletion(h, const Day(2024, 10, 3), today), CompletionError.future);
      expect(validateCompletion(h, const Day(2024, 10, 1), today), CompletionError.duplicate);
      expect(validateCompletion(h, const Day(2024, 9, 30), today), CompletionError.beforeStart);
      expect(validateCompletion(h, today, today), isNull);
    });

    test('schedule change applies prospectively', () {
      // Daily until Oct 5, then Sundays only.
      final h = habit(start, kAllWeekdaysMask, {}, schedules: [
        HabitSchedule(habitId: 1, effectiveFrom: start, weekdayMask: kAllWeekdaysMask),
        HabitSchedule(habitId: 1, effectiveFrom: const Day(2024, 10, 5), weekdayMask: 1),
      ]);
      expect(isScheduledOn(h, const Day(2024, 10, 3)), isTrue); // Thursday, old schedule
      expect(isScheduledOn(h, const Day(2024, 10, 8)), isFalse); // Tuesday, new schedule
      expect(isScheduledOn(h, const Day(2024, 10, 6)), isTrue); // Sunday
    });
  });

  group('tasks', () {
    TaskItem t(int id, {Day? due, Day? follow, bool done = false}) => TaskItem(
          id: id,
          title: 't$id',
          dueDate: due,
          followUpDate: follow,
          status: done ? TaskStatus.completed : TaskStatus.notStarted,
          createdAt: id,
          updatedAt: id,
        );

    const today = Day(2024, 10, 12);

    test('sections; undated tasks are never overdue; follow-up never makes overdue', () {
      final g = groupTasks([
        t(1, due: const Day(2024, 10, 10)),
        t(2, due: today),
        t(3, due: const Day(2024, 10, 20)),
        t(4),
        t(5, follow: const Day(2024, 10, 1)),
        t(6, due: const Day(2024, 10, 1), done: true),
      ], today, const TaskFilter(), TaskSort.manual);
      expect(g[TaskSection.overdue]!.map((e) => e.id), [1]);
      expect(g[TaskSection.today]!.map((e) => e.id), [2]);
      expect(g[TaskSection.upcoming]!.map((e) => e.id), [3]);
      expect(g[TaskSection.noDate]!.map((e) => e.id), [4, 5]);
      expect(g[TaskSection.completed]!.map((e) => e.id), [6]);
    });

    test('calendar: separate due and follow-up dates show on both days; same day shows once', () {
      final a = t(1, due: const Day(2024, 10, 15), follow: const Day(2024, 10, 13));
      final b = t(2, due: const Day(2024, 10, 15), follow: const Day(2024, 10, 15));
      final d13 = entriesForDay(const Day(2024, 10, 13), [a, b], []);
      final d15 = entriesForDay(const Day(2024, 10, 15), [a, b], []);
      expect(d13.tasks.length, 1);
      expect(d13.tasks.first.isFollowUp, isTrue);
      expect(d13.tasks.first.isDue, isFalse);
      expect(d15.tasks.length, 2);
      final bEntry = d15.tasks.firstWhere((e) => e.task.id == 2);
      expect(bEntry.isDue && bEntry.isFollowUp, isTrue);
    });

    test('search covers subtasks and notes', () {
      final x = t(1)
        ..notes = 'call the vendor'
        ..subtasks = [Subtask(taskId: 1, title: 'prepare invoice', sortOrder: 0)];
      expect(const TaskFilter(query: 'invoice').matches(x), isTrue);
      expect(const TaskFilter(query: 'VENDOR').matches(x), isTrue);
      expect(const TaskFilter(query: 'zzz').matches(x), isFalse);
    });
  });

  group('reminders', () {
    test('completed or past reminders are cancelled; future ones scheduled', () {
      final now = DateTime(2024, 10, 12, 10);
      final future = TaskItem(id: 1, title: 'a', reminderAt: ms(2024, 10, 12, 11), createdAt: 0, updatedAt: 0);
      final past = TaskItem(id: 2, title: 'b', reminderAt: ms(2024, 10, 12, 9), createdAt: 0, updatedAt: 0);
      final done = TaskItem(
          id: 3, title: 'c', reminderAt: ms(2024, 10, 12, 11), status: TaskStatus.completed, createdAt: 0, updatedAt: 0);
      final specs = planReminders(
        tasks: [future, past, done],
        habits: [],
        taskReminders: true,
        habitReminders: true,
        now: now,
        taskBody: (_) => '',
        habitBody: (_) => '',
      );
      expect(specs.map((e) => e.id), [taskReminderId(1)]);

      // Rescheduling = new time in the next full sync.
      future.reminderAt = ms(2024, 10, 13, 8);
      final again = planReminders(
        tasks: [future],
        habits: [],
        taskReminders: true,
        habitReminders: true,
        now: now,
        taskBody: (_) => '',
        habitBody: (_) => '',
      );
      expect(again.single.at, ms(2024, 10, 13, 8));

      // Disabled setting removes all task reminders.
      expect(
          planReminders(
            tasks: [future],
            habits: [],
            taskReminders: false,
            habitReminders: true,
            now: now,
            taskBody: (_) => '',
            habitBody: (_) => '',
          ),
          isEmpty);
    });

    test('habit reminder skips today once completed', () {
      final now = DateTime(2024, 10, 12, 10);
      const today = Day(2024, 10, 12);
      final h = HabitWithData(
        Habit(id: 5, name: 'read', icon: 'book', color: 0, startDate: const Day(2024, 10, 1), reminderMinutes: 20 * 60, createdAt: 0),
        [HabitSchedule(habitId: 5, effectiveFrom: const Day(2024, 10, 1), weekdayMask: kAllWeekdaysMask)],
        {today},
      );
      final specs = planReminders(
        tasks: [],
        habits: [h],
        taskReminders: true,
        habitReminders: true,
        now: now,
        taskBody: (_) => '',
        habitBody: (_) => '',
      );
      expect(specs.single.kind, 'weekly');
      expect(specs.single.skipUntil, today.addDays(1).startLocal.millisecondsSinceEpoch);
    });
  });

  test('repeating reminders are planned; disabled ones are not', () {
    final on = IntervalReminder(id: 4, title: 'water', intervalMin: 60, startMin: 480, endMin: 1320);
    final off = IntervalReminder(id: 5, title: 'x', intervalMin: 60, startMin: 480, endMin: 1320, enabled: false);
    expect(on.slots.length, 15);
    final specs = planReminders(
      tasks: [],
      habits: [],
      taskReminders: true,
      habitReminders: true,
      now: DateTime(2024, 10, 12, 10),
      taskBody: (_) => '',
      habitBody: (_) => '',
      intervalReminders: [on, off],
    );
    expect(specs.length, 1);
    expect(specs.single.kind, 'interval');
    expect(specs.single.id, intervalReminderId(4));
    expect(specs.single.intervalMinutes, 60);
    expect(specs.single.endMinutes, 1320);
  });
}
