import 'dart:convert';

import '../core/day.dart';
import '../domain/habit_logic.dart';
import '../domain/habit_models.dart';
import '../domain/task_models.dart';

/// What the phone needs to word the widget and the morning/evening summary
/// without opening the app: open dated tasks (next 8 days and overdue),
/// habits' weekdays and recent completions, calendars to read, day hours.
String buildSnapshot({
  required String language,
  required List<int> calendarIds,
  required int availStart,
  required int availEnd,
  (int, int, int)? work,
  required List<TaskItem> tasks,
  required List<HabitWithData> habits,
  required Day today,
}) {
  final horizon = today.addDays(8);
  return jsonEncode({
    'lang': language,
    'cals': calendarIds,
    'availStart': availStart,
    'availEnd': availEnd,
    if (work != null) 'work': {'mask': work.$1, 's': work.$2, 'e': work.$3},
    'tasks': [
      for (final t in tasks)
        if (!t.isCompleted && t.dueDate != null && !t.dueDate!.isAfter(horizon))
          {'t': t.title, 'd': t.dueDate!.toIso(), 'm': t.dueMinutes ?? -1},
    ],
    'habits': [
      for (final h in habits)
        if (!h.habit.archived && !h.habit.startDate.isAfter(today.addDays(1)))
          {
            'n': h.habit.name,
            'mask': currentMask(h),
            'done': [
              for (final d in [today.addDays(-1), today, today.addDays(1)])
                if (h.completions.contains(d)) d.toIso(),
            ],
          },
    ],
  });
}
