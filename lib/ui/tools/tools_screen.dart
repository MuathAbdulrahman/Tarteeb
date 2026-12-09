import 'package:flutter/material.dart';

import '../../core/day.dart';
import '../../core/strings.dart';
import '../app_scope.dart';
import '../calendar/calendar_screen.dart';
import '../extras/deadlines_screen.dart';
import '../extras/templates_screen.dart';
import '../extras/waiting_screen.dart';
import '../habits/habits_screen.dart';
import '../reminders/reminders_screen.dart';
import '../settings/settings_screen.dart';
import '../tasks/tasks_screen.dart';
import '../theme.dart';

/// «أدواتي»: everything that is not part of the daily view.
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final openTasks = app.tasks.where((t) => !t.isCompleted).length;
    final activeHabits = app.habits.where((h) => !h.habit.archived).length;
    final reminders = app.intervalReminders.where((r) => r.enabled).length +
        app.tasks.where((t) => !t.isCompleted && t.reminderAt != null && t.reminderAt! > DateTime.now().millisecondsSinceEpoch).length +
        app.habits.where((h) => !h.habit.archived && h.habit.reminderMinutes != null).length;

    Widget tile(IconData icon, Color color, String title, String hint, Widget screen, {int? count}) => AppCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.text)),
                    const SizedBox(height: 2),
                    Text(hint, style: TextStyle(fontSize: 12, color: p.textMuted)),
                  ],
                ),
              ),
              if (count != null && count > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: p.chip, borderRadius: BorderRadius.circular(12)),
                  child: Text('$count', style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_left, color: p.textMuted),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr.tabTools)),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          tile(Icons.check_circle_outline, p.accent, tr.allTasks, tr.allTasksHint, const TasksScreen(), count: openTasks),
          tile(Icons.calendar_month_outlined, const Color(0xFF2E9E8F), tr.monthCalendar, tr.monthCalendarHint,
              const CalendarScreen()),
          tile(Icons.repeat, const Color(0xFF7E57C2), tr.tabHabits, tr.habitsHint, const HabitsScreen(),
              count: activeHabits),
          tile(Icons.event_busy_outlined, const Color(0xFFD9534F), tr.dontMissTitle, tr.dontMissShort,
              const DeadlinesScreen(),
              count: app.deadlines.where((d) => !d.done && d.daysLeft(Day.today()) <= 30).length),
          tile(Icons.hourglass_empty, const Color(0xFF8D6E63), tr.waitingTitle, tr.waitingShort, const WaitingScreen(),
              count: app.tasks.where(isWaitingTask).length),
          tile(Icons.checklist, const Color(0xFF00838F), tr.prepareMe, tr.prepareMeShort, const TemplatesScreen(),
              count: app.templates.length),
          tile(Icons.notifications_active_outlined, const Color(0xFFC77D2E), tr.remindersTitle, tr.remindersHint,
              const RemindersScreen(),
              count: reminders),
          tile(Icons.settings_outlined, p.textMuted, tr.tabSettings, tr.settingsHint, const SettingsScreen()),
        ],
      ),
    );
  }
}
