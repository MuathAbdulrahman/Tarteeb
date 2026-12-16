import 'dart:async';

import 'package:flutter/material.dart';

import '../../calendar/phone_calendar.dart';
import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../domain/day_plan.dart';
import '../../domain/habit_logic.dart';
import '../../domain/task_models.dart';
import '../../platform/native_bridge.dart';
import '../app_scope.dart';
import '../calendar/calendar_screen.dart';
import '../capture/quick_capture_screen.dart';
import '../common.dart';
import '../extras/deadlines_screen.dart';
import '../extras/waiting_screen.dart';
import '../habits/habit_detail_screen.dart';
import '../icons.dart';
import '../tasks/task_card.dart';
import '../theme.dart';

/// «يومي»: one look at the day — what's on, what overlaps, how much time is
/// free, what is due, and the habits for today.
class MyDayScreen extends StatefulWidget {
  /// Whether this tab is the one on screen (events load only then).
  final bool visible;
  const MyDayScreen({super.key, this.visible = true});

  @override
  State<MyDayScreen> createState() => _MyDayScreenState();
}

enum _View { today, tomorrow, week, other }

class _MyDayScreenState extends State<MyDayScreen> {
  _View _view = _View.today;
  Day? _other;
  Timer? _tick;
  final Set<int> _expanded = {};

  @override
  void initState() {
    super.initState();
    // Keeps "starts in …" and free time ahead current.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && widget.visible) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Day get _day {
    final today = Day.today();
    return switch (_view) {
      _View.today => today,
      _View.tomorrow => today.addDays(1),
      _View.week => today,
      _View.other => _other ?? today,
    };
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final today = Day.today();
    final isTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (app.calendarReady && widget.visible && isTop) {
      final range = DayRange(today.addDays(-1), today.addDays(8));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) app.ensureEvents(range);
      });
    }

    final body = _view == _View.week ? _week(context) : _dayView(context, _day);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr.tabMyDay),
            Text(formatDayLong(_view == _View.week ? today : _day),
                style: TextStyle(fontSize: 13, color: Palette.of(context).textMuted)),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await app.refreshCalendars();
          await app.reloadEvents();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: SegmentedButton<_View>(
                segments: [
                  ButtonSegment(value: _View.today, label: Text(tr.today)),
                  ButtonSegment(value: _View.tomorrow, label: Text(tr.tomorrow)),
                  ButtonSegment(value: _View.week, label: Text(tr.thisWeek)),
                ],
                selected: _view == _View.other ? <_View>{} : {_view},
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  if (s.isNotEmpty) setState(() => _view = s.first);
                },
              ),
            ),
            if (!app.calendarReady) const _ConnectCalendarCard(),
            ...body,
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ one day

  List<Widget> _dayView(BuildContext context, Day day) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final now = AppClock.now();
    final today = Day.fromDateTime(now);
    final isToday = day == today;
    final plan = buildDayPlan(
      day,
      app.phoneEvents,
      app.tasks,
      now: now,
      availStart: app.settings.availStart,
      availEnd: app.settings.availEnd,
      routineBusy: app.routineFor(day),
    );
    final nowMin = now.hour * 60 + now.minute;
    final out = <Widget>[];

    // Now / next.
    if (isToday && (plan.current != null || plan.next != null)) {
      out.add(_NowNextCard(current: plan.current, next: plan.next, now: now));
    }

    // Time summary.
    if (app.calendarReady) out.add(_TimeSummary(plan: plan, isToday: isToday));

    // Overdue.
    if (plan.overdue.isNotEmpty) {
      out.add(SectionLabel(tr.overdueTasks));
      for (final t in plan.overdue.take(5)) {
        out.add(_task(t));
      }
      if (plan.overdue.length > 5) {
        out.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('+${plan.overdue.length - 5}', style: TextStyle(color: p.textMuted)),
        ));
      }
    }

    // «لا يفوتك» within a month, and follow-ups due («بانتظار»).
    if (isToday) {
      final soon = app.deadlines.where((d) => !d.done && d.daysLeft(today) <= 30).toList();
      if (soon.isNotEmpty) {
        out.add(SectionLabel(tr.dontMissTitle));
        for (final d in soon.take(3)) {
          out.add(DeadlineTile(d: d, today: today));
        }
      }
      final follow = app.tasks
          .where((t) => isWaitingTask(t) && t.followUpDate != null && !t.followUpDate!.isAfter(today))
          .toList();
      if (follow.isNotEmpty) {
        out.add(SectionLabel(tr.followUpToday));
        for (final t in follow.take(3)) {
          out.add(WaitingTile(t: t));
        }
      }
    }

    // Agenda with free slots between items.
    final slots = <(int, int)>[
      for (final (s, e) in plan.free)
        if (!isToday || e > nowMin + 15) (isToday && s < nowMin ? _roundUp(nowMin, 15) : s, e),
    ].where((x) => x.$2 - x.$1 >= 30).toList();
    if (plan.allDay.isNotEmpty || plan.timed.isNotEmpty || slots.isNotEmpty) {
      out.add(SectionLabel(tr.agenda,
          trailing: slots.isEmpty
              ? null
              : Text(tr.tapSlotToAdd, style: TextStyle(fontSize: 11, color: p.textMuted))));
      for (final e in plan.allDay) {
        out.add(PhoneEventTile(event: e));
      }
      final rows = <(int, Widget)>[
        for (final x in plan.timed)
          (x.start, x.isEvent ? _eventRow(x, isToday && x.end! <= nowMin) : _task(x.task!)),
        for (final (s, e) in slots)
          (s, _FreeSlotRow(start: s, end: e, onTap: () => _addInSlot(context, day, s, e))),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      out.addAll(rows.map((r) => r.$2));
    }

    // Tasks for the day (untimed) + progress.
    final untimed = plan.dueOpen.where((t) => t.dueMinutes == null).toList();
    if (plan.dueTotal > 0) {
      out.add(SectionLabel(tr.dueTasks,
          trailing: Text(tr.tasksProgress(plan.dueDone.length, plan.dueTotal),
              style: TextStyle(fontSize: 12, color: p.textMuted))));
      out.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: plan.dueDone.length / plan.dueTotal,
            minHeight: 6,
            backgroundColor: p.chip,
            color: p.success,
          ),
        ),
      ));
      for (final t in untimed) {
        out.add(_task(t));
      }
    }

    // Habits.
    final habits = app.habits.where((h) => !h.habit.archived && isScheduledOn(h, day)).toList();
    if (habits.isNotEmpty && !day.isAfter(today)) {
      final done = habits.where((h) => h.completions.contains(day)).length;
      out.add(SectionLabel(tr.habitsToday,
          trailing: Text('$done / ${habits.length}', style: TextStyle(fontSize: 12, color: p.textMuted))));
      out.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final h in habits)
              GestureDetector(
                onLongPress: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: h.habit.id!))),
                child: FilterChip(
                avatar: Icon(habitIcon(h.habit.icon), size: 18, color: Color(h.habit.color)),
                label: Text(h.habit.name),
                selected: h.completions.contains(day),
                onSelected: (_) async {
                  final err = await app.toggleHabitDay(h, day);
                  if (err != null && context.mounted) showInfoSnack(context, tr.completionError(err));
                },
                ),
              ),
          ],
        ),
      ));
    }

    if (plan.isEmpty && slots.isEmpty) {
      out.add(EmptyState(
        icon: Icons.wb_sunny_outlined,
        title: tr.dayEmptyTitle,
        body: tr.dayEmptyBody,
        action: FilledButton.icon(
          onPressed: () => openQuickCapture(context, date: day),
          icon: const Icon(Icons.add),
          label: Text(tr.add),
        ),
      ));
    }
    return out;
  }

  static int _roundUp(int m, int step) => ((m + step - 1) ~/ step) * step;

  Widget _task(TaskItem t) => TaskCard(
        key: ValueKey('myday-task-${t.id}'),
        task: t,
        expanded: _expanded.contains(t.id),
        onToggleExpand: () => setState(() => _expanded.contains(t.id) ? _expanded.remove(t.id) : _expanded.add(t.id!)),
      );

  Widget _eventRow(AgendaItem x, bool past) {
    final tile = PhoneEventTile(event: x.event!);
    final p = Palette.of(context);
    Widget w = tile;
    if (x.conflict) {
      w = Stack(children: [
        tile,
        PositionedDirectional(
          top: 8,
          end: 52,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: p.warningSoft, borderRadius: BorderRadius.circular(10)),
            child: Text(tr.conflictTag, style: TextStyle(fontSize: 11, color: p.warning, fontWeight: FontWeight.w700)),
          ),
        ),
      ]);
    }
    return Opacity(opacity: past ? 0.55 : 1, child: w);
  }

  void _addInSlot(BuildContext context, Day day, int s, int e) {
    final len = e - s;
    openQuickCapture(context, date: day, start: s, duration: len >= 60 ? 60 : len);
  }

  // ------------------------------------------------------------ week

  List<Widget> _week(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final now = AppClock.now();
    final today = Day.fromDateTime(now);
    final out = <Widget>[];
    for (var i = 0; i < 7; i++) {
      final d = today.addDays(i);
      final plan = buildDayPlan(d, app.phoneEvents, app.tasks,
          now: now,
          availStart: app.settings.availStart,
          availEnd: app.settings.availEnd,
          routineBusy: app.routineFor(d));
      final events = plan.allDay.length + plan.timed.where((x) => x.isEvent).length;
      final summary = tr.weekDaySummary(events, plan.dueOpen.length);
      out.add(AppCard(
        onTap: () => setState(() {
          if (d == today) {
            _view = _View.today;
          } else if (d == today.addDays(1)) {
            _view = _View.tomorrow;
          } else {
            _view = _View.other;
            _other = d;
          }
        }),
        child: Row(
          children: [
            SizedBox(
              width: 70,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i == 0 ? tr.today : (i == 1 ? tr.tomorrow : weekdayName(d.weekdayIndex)),
                    style: TextStyle(fontWeight: FontWeight.w700, color: i == 0 ? p.accent : p.text),
                  ),
                  Text(formatDayShort(d, today: today), style: TextStyle(fontSize: 12, color: p.textMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(summary.isEmpty ? tr.dayEmptyTitle : summary, style: TextStyle(color: p.text)),
                  if (app.calendarReady)
                    Text(
                      '${tr.freeTime}: ${tr.durationText(plan.freeAheadMinutes)}'
                      '${plan.conflicts > 0 ? ' · ${tr.conflictsCount(plan.conflicts)}' : ''}',
                      style: TextStyle(fontSize: 12, color: plan.conflicts > 0 ? p.warning : p.textMuted),
                    ),
                ],
              ),
            ),
            if (app.calendarReady)
              SizedBox(
                width: 54,
                child: _BusyBar(plan: plan, availStart: app.settings.availStart, availEnd: app.settings.availEnd),
              ),
            Icon(Icons.chevron_left, color: p.textMuted),
          ],
        ),
      ));
    }
    return out;
  }
}

// ------------------------------------------------------------ pieces

class _ConnectCalendarCard extends StatelessWidget {
  const _ConnectCalendarCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final blocked = app.calRead == PermState.permanentlyDenied;
    return AppCard(
      child: Row(
        children: [
          Icon(Icons.event_available_outlined, color: p.accent, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr.calendarCardTitle, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                const SizedBox(height: 2),
                Text(tr.calendarCardBody, style: TextStyle(fontSize: 12, color: p.textMuted, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () async {
              if (blocked) {
                await app.native.openAppSettings();
              } else {
                await app.requestCalendarAccess();
              }
            },
            child: Text(blocked ? tr.openAppSettings : tr.connect),
          ),
        ],
      ),
    );
  }
}

class _NowNextCard extends StatelessWidget {
  final PhoneEvent? current;
  final PhoneEvent? next;
  final DateTime now;
  const _NowNextCard({required this.current, required this.next, required this.now});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final nowMs = now.millisecondsSinceEpoch;
    int mins(int ms) => ((ms - nowMs) / 60000).ceil();

    Widget line(String label, PhoneEvent e, String when, Color c) => InkWell(
          onTap: () => showPhoneEventSheet(context, e),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                  child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(isolate(e.title.isEmpty ? tr.untitled : e.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.text)),
                      Text(when, style: TextStyle(fontSize: 13, color: p.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

    return AppCard(
      child: Column(
        children: [
          if (current != null)
            line(tr.nowLabel, current!,
                '${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(current!.end))} · ${tr.endsIn(mins(current!.end))}',
                p.success),
          if (next != null)
            line(
                tr.nextLabel,
                next!,
                '${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(next!.begin))} · ${tr.startsIn(mins(next!.begin))}'
                '${next!.location.isNotEmpty ? ' · ${isolate(next!.location)}' : ''}',
                p.accent),
        ],
      ),
    );
  }
}

class _TimeSummary extends StatelessWidget {
  final DayPlan plan;
  final bool isToday;
  const _TimeSummary({required this.plan, required this.isToday});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final app = AppScope.of(context);

    Widget stat(String label, String value, Color c, {String? sub}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: p.textMuted)),
              const SizedBox(height: 2),
              Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c)),
              if (sub != null) Text(sub, style: TextStyle(fontSize: 11, color: p.textMuted)),
            ],
          ),
        );

    return AppCard(
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat(
                tr.freeTime,
                tr.durationText(plan.freeAheadMinutes),
                p.success,
                sub: isToday && plan.freeAheadMinutes != plan.freeMinutes ? tr.freeOfTotal(plan.freeMinutes) : null,
              ),
              stat(tr.busyTime, tr.durationText(plan.busyMinutes), p.text),
              if (plan.conflicts > 0)
                stat(tr.conflictTag, '${plan.conflicts}', p.warning),
            ],
          ),
          const SizedBox(height: 10),
          _BusyBar(plan: plan, availStart: app.settings.availStart, availEnd: app.settings.availEnd, height: 10),
          if (app.eventsLoadFailed) ...[
            const SizedBox(height: 8),
            Text(tr.eventsLoadFailed, style: TextStyle(fontSize: 12, color: p.warning)),
          ],
        ],
      ),
    );
  }
}

/// The availability window as a bar: busy stretches filled, a line at "now".
class _BusyBar extends StatelessWidget {
  final DayPlan plan;
  final int availStart;
  final int availEnd;
  final double height;
  const _BusyBar({required this.plan, required this.availStart, required this.availEnd, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final now = AppClock.now();
    final isToday = plan.day == Day.fromDateTime(now);
    final nowMin = now.hour * 60 + now.minute;
    final span = (availEnd - availStart).clamp(1, 1440).toDouble();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      double x(int m) {
        final f = ((m - availStart) / span).clamp(0.0, 1.0);
        return (rtl ? 1 - f : f) * w;
      }

      return SizedBox(
        height: height,
        child: Stack(children: [
          Container(decoration: BoxDecoration(color: p.successSoft, borderRadius: BorderRadius.circular(height / 2))),
          for (final (s, e) in plan.busy)
            if (e > availStart && s < availEnd)
              Positioned(
                left: rtl ? x(e) : x(s),
                width: ((x(e) - x(s)).abs()).clamp(1.0, w),
                top: 0,
                bottom: 0,
                child: Container(
                    decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(height / 2))),
              ),
          if (isToday && nowMin > availStart && nowMin < availEnd)
            Positioned(left: x(nowMin) - 1, width: 2, top: 0, bottom: 0, child: Container(color: p.danger)),
        ]),
      );
    });
  }
}

class _FreeSlotRow extends StatelessWidget {
  final int start;
  final int end;
  final VoidCallback onTap;
  const _FreeSlotRow({required this.start, required this.end, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.success.withValues(alpha: 0.5)),
              color: p.successSoft.withValues(alpha: 0.5),
            ),
            child: Row(
              children: [
                Icon(Icons.add_circle_outline, size: 20, color: p.success),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${tr.freeTime} · ${formatMinutes(start)} – ${formatMinutes(end % 1440)}',
                    style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(tr.durationText(end - start), style: TextStyle(fontSize: 12, color: p.success)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
