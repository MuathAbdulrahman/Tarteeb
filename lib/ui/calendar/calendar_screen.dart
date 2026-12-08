import 'package:flutter/material.dart';

import '../../calendar/phone_calendar.dart';
import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../domain/task_logic.dart';
import '../app_scope.dart';
import '../capture/quick_capture_screen.dart';
import '../common.dart';
import '../habits/habit_detail_screen.dart';
import '../icons.dart';
import '../tasks/task_card.dart';
import '../theme.dart';
import 'month_grid.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  Day _month = Day.today().firstOfMonth;
  Day _selected = Day.today();
  int? _categoryId;
  final Set<int> _expanded = {};

  void _goToday() => setState(() {
        _selected = Day.today();
        _month = _selected.firstOfMonth;
      });

  void _shift(int months) => setState(() => _month = _month.addMonths(months).firstOfMonth);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final today = Day.today();
    final weekStart = app.settings.weekStart;
    final gridStart = startOfWeek(_month, weekStart);
    final markers = markersForRange(
      DayRange(gridStart, gridStart.addDays(41)),
      app.tasks,
      app.habits,
      categoryId: _categoryId,
    );
    final entries = entriesForDay(_selected, app.tasks, app.habits, categoryId: _categoryId);
    final gridRange = DayRange(gridStart, gridStart.addDays(41));
    if (app.calendarReady) {
      WidgetsBinding.instance.addPostFrameCallback((_) => app.ensureEvents(gridRange));
    }
    final eventDays = <Day>{};
    for (final e in app.phoneEvents) {
      var d = e.startDay;
      var guard = 0;
      while (!d.isAfter(e.lastDay) && guard < 62) {
        if (gridRange.contains(d)) eventDays.add(d);
        d = d.addDays(1);
        guard++;
      }
    }
    final dayEvents = eventsOnDay(app.phoneEvents, _selected);

    return Scaffold(
      appBar: AppBar(title: Text(tr.tabCalendar)),
      floatingActionButton: FloatingActionButton(
        tooltip: tr.addTaskOnDay,
        onPressed: () => openQuickCapture(context, date: _selected),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          SizedBox(
            height: 16 + 32 * MediaQuery.textScalerOf(context).scale(1),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(tr.allCategories),
                    selected: _categoryId == null,
                    onSelected: (_) => setState(() => _categoryId = null),
                  ),
                ),
                for (final c in app.taskCategories)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      avatar: CircleAvatar(backgroundColor: Color(c.color), radius: 6),
                      label: Text(tr.categoryName(c)),
                      selected: _categoryId == c.id,
                      onSelected: (_) => setState(() => _categoryId = c.id),
                    ),
                  ),
              ],
            ),
          ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: GestureDetector(
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v.abs() < 250) return;
                final rtl = Directionality.of(context) == TextDirection.rtl;
                // Swiping toward the reading direction's end moves forward in time.
                final forward = rtl ? v > 0 : v < 0;
                _shift(forward ? 1 : -1);
              },
              child: Column(
                children: [
                  MonthHeader(
                    month: _month,
                    onPrev: () => _shift(-1),
                    onNext: () => _shift(1),
                    onToday: _goToday,
                    todayLabel: tr.today,
                    prevTooltip: tr.previousMonth,
                    nextTooltip: tr.nextMonth,
                  ),
                  MonthGrid(
                    month: _month,
                    weekStart: weekStart,
                    cellBuilder: (ctx, d, inMonth) {
                      final m = markers[d];
                      final isToday = d == today;
                      final isSel = d == _selected;
                      return Semantics(
                        button: true,
                        selected: isSel,
                        label: formatDayLong(d),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() {
                            _selected = d;
                            if (!inMonth) _month = d.firstOfMonth;
                          }),
                          child: SizedBox(
                            height: 14 + 34 * MediaQuery.textScalerOf(ctx).scale(1),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 32 * MediaQuery.textScalerOf(ctx).scale(1),
                                  height: 32 * MediaQuery.textScalerOf(ctx).scale(1),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSel ? p.accent : Colors.transparent,
                                    border: isToday && !isSel ? Border.all(color: p.accent, width: 1.6) : null,
                                  ),
                                  child: Text(
                                    '${d.day}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: isToday || isSel ? FontWeight.w700 : FontWeight.w400,
                                      color: isSel
                                          ? Theme.of(ctx).colorScheme.onPrimary
                                          : (inMonth ? (isToday ? p.accent : p.text) : p.textMuted.withValues(alpha: 0.5)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                SizedBox(
                                  height: 6,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (eventDays.contains(d)) _dot(p.warning),
                                      if (m != null && m.due) _dot(p.accent),
                                      if (m != null && m.followUp) _dot(p.followUp),
                                      if (m != null && m.habitDone) _dot(p.success),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 14,
                      alignment: WrapAlignment.center,
                      children: [
                        _legend(p.accent, tr.labelDue, p),
                        _legend(p.followUp, tr.labelFollowUp, p),
                        _legend(p.success, tr.labelHabitDone, p),
                        if (app.calendarReady) _legend(p.warning, tr.labelPhoneEvent, p),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SectionLabel(formatDayLong(_selected)),
          if (!app.calendarReady)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: OutlinedButton.icon(
                onPressed: () async {
                  final ok = await app.requestCalendarAccess();
                  if (!ok && context.mounted) showInfoSnack(context, tr.calendarDeniedShort);
                },
                icon: const Icon(Icons.calendar_month),
                label: Text(tr.showPhoneCalendar),
              ),
            ),
          for (final e in dayEvents) PhoneEventTile(event: e),
          if (entries.isEmpty && dayEvents.isEmpty)
            EmptyState(icon: Icons.event_available, title: tr.nothingScheduled),
          for (final e in entries.tasks)
            TaskCard(
              task: e.task,
              expanded: _expanded.contains(e.task.id),
              onToggleExpand: () => setState(() {
                _expanded.contains(e.task.id) ? _expanded.remove(e.task.id) : _expanded.add(e.task.id!);
              }),
              extraPills: [
                if (e.isDue) Pill(text: tr.labelDue, fg: Colors.white, bg: p.accent, icon: Icons.event),
                if (e.isFollowUp) Pill(text: tr.labelFollowUp, fg: Colors.white, bg: p.followUp, icon: Icons.reply),
              ],
            ),
          if (entries.habits.isNotEmpty) SectionLabel(tr.habitsForDay),
          for (final h in entries.habits)
            AppCard(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: h.habit.habit.id!))),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: Color(h.habit.habit.color).withValues(alpha: 0.15),
                    child: Icon(habitIcon(h.habit.habit.icon), color: Color(h.habit.habit.color), size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(h.habit.habit.name,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text)),
                        const SizedBox(height: 4),
                        Pill(text: tr.labelHabit, fg: p.success, bg: p.successSoft, icon: Icons.repeat),
                      ],
                    ),
                  ),
                  if (!_selected.isAfter(today))
                    CompletionCircle(
                      done: h.done,
                      color: h.done ? p.success : Color(h.habit.habit.color),
                      semanticLabel: h.done ? tr.markNotDone : tr.markDone,
                      onTap: () async {
                        final err = await app.toggleHabitDay(h.habit, _selected);
                        if (err != null && context.mounted) showInfoSnack(context, tr.completionError(err));
                      },
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(Icons.schedule, color: p.textMuted),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dot(Color c) => Container(
        width: 5,
        height: 5,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      );

  Widget _legend(Color c, String label, Palette p) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dot(c),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 12, color: p.textMuted)),
        ],
      );
}

/// A phone calendar occurrence. Tapping opens details; changes are made in the
/// calendar app's own editor, never by Tarteeb.
class PhoneEventTile extends StatelessWidget {
  final PhoneEvent event;
  const PhoneEventTile({super.key, required this.event});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final app = AppScope.of(context);
    final cal = app.calendarById(event.calendarId);
    final color = Color(((event.color != 0 ? event.color : (cal?.color ?? 0xFF3B7DD8)) & 0xFFFFFFFF) | 0xFF000000);
    final time = event.allDay
        ? tr.allDay
        : '${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(event.begin))} – ${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(event.end))}';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      onTap: () => showPhoneEventSheet(context, event),
      child: Row(
        children: [
          Container(width: 4, height: 40, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isolate(event.title.isEmpty ? tr.untitled : event.title),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text)),
                const SizedBox(height: 2),
                Text(
                  [time, if (cal != null) cal.name, if (event.recurring) tr.repeats].join(' · '),
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_left, color: p.textMuted),
        ],
      ),
    );
  }
}

Future<void> showPhoneEventSheet(BuildContext context, PhoneEvent e) {
  final app = AppScope.read(context);
  final p = Palette.of(context);
  final cal = app.calendarById(e.calendarId);
  final when = e.allDay
      ? formatDayLong(e.startDay)
      : '${formatDayLong(e.startDay)} · ${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(e.begin))} – ${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(e.end))}';
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isolate(e.title.isEmpty ? tr.untitled : e.title),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: p.text)),
            const SizedBox(height: 8),
            Text(when, style: TextStyle(color: p.text)),
            if (cal != null) Text(cal.name, style: TextStyle(color: p.textMuted)),
            if (e.location.isNotEmpty) Text(isolate(e.location), style: TextStyle(color: p.textMuted)),
            if (e.recurring) Text(tr.repeatingEventNote, style: TextStyle(color: p.textMuted, fontSize: 13)),
            const SizedBox(height: 12),
            Text(tr.editInCalendarNote, style: TextStyle(fontSize: 12, color: p.textMuted, height: 1.45)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  final ok = await app.native.openEvent(e.eventId, e.begin, e.end, edit: true);
                  if (!ok && context.mounted) showInfoSnack(context, tr.noCalendarApp);
                },
                icon: const Icon(Icons.edit_calendar_outlined),
                label: Text(tr.editOrCancelInCalendar),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
