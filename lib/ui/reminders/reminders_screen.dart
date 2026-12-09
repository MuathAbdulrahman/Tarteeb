import 'package:flutter/material.dart';

import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../data/extras_repo.dart';
import '../../domain/habit_models.dart';
import '../../domain/task_models.dart';
import '../../notifications/reminder_planner.dart';
import '../app_scope.dart';
import '../capture/quick_capture_screen.dart';
import '../common.dart';
import '../extras/deadlines_screen.dart';
import '../habits/habit_detail_screen.dart';
import '../icons.dart';
import '../tasks/task_detail_screen.dart';
import '../theme.dart';

/// Every reminder in one place: repeating ("every hour"), task reminders and
/// habit reminders. New ones are added by typing or speaking.
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final nowMs = AppClock.now().millisecondsSinceEpoch;
    final taskRem = app.tasks.where((t) => !t.isCompleted && t.reminderAt != null && t.reminderAt! > nowMs).toList()
      ..sort((a, b) => a.reminderAt!.compareTo(b.reminderAt!));
    final habitRem = app.habits.where((h) => !h.habit.archived && h.habit.reminderMinutes != null).toList()
      ..sort((a, b) => a.habit.reminderMinutes!.compareTo(b.habit.reminderMinutes!));
    final deadlineRem = <(Deadline, int)>[];
    for (final d in app.deadlines.where((d) => !d.done)) {
      final next = d.remindDays
          .map((n) => d.expiresOn.addDays(-n).atMinutes(kDeadlineReminderMinutes).millisecondsSinceEpoch)
          .where((ms) => ms > nowMs)
          .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
      if (next != null) deadlineRem.add((d, next));
    }
    deadlineRem.sort((a, b) => a.$2.compareTo(b.$2));
    final empty = app.intervalReminders.isEmpty && taskRem.isEmpty && habitRem.isEmpty && deadlineRem.isEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(tr.remindersTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openQuickCapture(context, text: tr.isArabic ? 'ذكرني ' : 'remind me '),
        icon: const Icon(Icons.add_alert_outlined),
        label: Text(tr.addReminder),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          SectionLabel(tr.daySummaries),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              _briefRow(context, morning: true),
              _briefRow(context, morning: false),
            ]),
          ),
          if (empty) EmptyState(icon: Icons.notifications_none, title: tr.noRemindersTitle, body: tr.noRemindersBody),
          if (app.intervalReminders.isNotEmpty) SectionLabel(tr.repeatingReminders),
          for (final r in app.intervalReminders)
            AppCard(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
              child: Row(children: [
                Icon(Icons.notifications_active_outlined, color: r.enabled ? p.accent : p.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text)),
                    Text(
                      '${tr.everyInterval(r.intervalMin)} · ${formatMinutes(r.startMin)} – ${formatMinutes(r.endMin % 1440)}',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ]),
                ),
                Switch(value: r.enabled, onChanged: (v) => app.setIntervalReminderEnabled(r.id!, v)),
                IconButton(
                  tooltip: tr.delete,
                  icon: Icon(Icons.delete_outline, color: p.textMuted),
                  onPressed: () async {
                    final ok = await confirmDialog(context,
                        title: tr.deleteReminderQ, body: r.title, confirmLabel: tr.delete, destructive: true);
                    if (ok) await app.deleteIntervalReminder(r.id!);
                  },
                ),
              ]),
            ),
          if (deadlineRem.isNotEmpty) SectionLabel(tr.dontMissTitle),
          for (final (d, at) in deadlineRem)
            AppCard(
              onTap: () => editDeadline(context, d),
              child: Row(children: [
                Icon(Icons.event_busy_outlined, color: p.warning),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(isolate(d.title), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text)),
                    Text('${tr.nextReminder}: ${formatDateTimeMs(at)}', style: TextStyle(fontSize: 12, color: p.textMuted)),
                  ]),
                ),
                Icon(Icons.chevron_left, color: p.textMuted),
              ]),
            ),
          if (taskRem.isNotEmpty)
            SectionLabel(tr.taskReminders,
                trailing: app.settings.taskReminders ? null : _offTag(p)),
          for (final t in taskRem) _taskTile(context, t),
          if (habitRem.isNotEmpty)
            SectionLabel(tr.habitReminders, trailing: app.settings.habitReminders ? null : _offTag(p)),
          for (final h in habitRem) _habitTile(context, h),
        ],
      ),
    );
  }

  Widget _briefRow(BuildContext context, {required bool morning}) {
    final app = AppScope.of(context);
    final st = app.settings;
    final on = morning ? st.briefMorning : st.briefEvening;
    final at = morning ? st.briefMorningMin : st.briefEveningMin;
    return SwitchListTile(
      secondary: Icon(morning ? Icons.wb_sunny_outlined : Icons.nights_stay_outlined),
      title: Text(morning ? tr.morningSummary : tr.eveningSummary),
      subtitle: InkWell(
        onTap: () async {
          final m = await pickMinutes(context, initial: at);
          if (m == null) return;
          await app.updateSettings((x) {
            if (morning) {
              x.briefMorningMin = m;
            } else {
              x.briefEveningMin = m;
            }
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text('${formatMinutes(at)} · ${morning ? tr.morningSummaryHint : tr.eveningSummaryHint}',
              style: const TextStyle(decoration: TextDecoration.underline)),
        ),
      ),
      value: on,
      onChanged: (v) => app.updateSettings((x) {
        if (morning) {
          x.briefMorning = v;
        } else {
          x.briefEvening = v;
        }
      }),
    );
  }

  Widget _offTag(Palette p) => Text(tr.remindersOff, style: TextStyle(fontSize: 11, color: p.warning));

  Widget _taskTile(BuildContext context, TaskItem t) {
    final p = Palette.of(context);
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TaskDetailScreen(taskId: t.id!))),
      child: Row(children: [
        Icon(Icons.task_alt, color: p.accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isolate(t.title), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text)),
            Text(formatDateTimeMs(t.reminderAt!), style: TextStyle(fontSize: 12, color: p.textMuted)),
          ]),
        ),
        Icon(Icons.chevron_left, color: p.textMuted),
      ]),
    );
  }

  Widget _habitTile(BuildContext context, HabitWithData h) {
    final p = Palette.of(context);
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: h.habit.id!))),
      child: Row(children: [
        Icon(habitIcon(h.habit.icon), color: Color(h.habit.color)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(h.habit.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text)),
            Text(formatMinutes(h.habit.reminderMinutes!), style: TextStyle(fontSize: 12, color: p.textMuted)),
          ]),
        ),
        Icon(Icons.chevron_left, color: p.textMuted),
      ]),
    );
  }
}
