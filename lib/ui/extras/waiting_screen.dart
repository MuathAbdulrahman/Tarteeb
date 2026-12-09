import 'package:flutter/material.dart';

import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../domain/task_models.dart';
import '../app_scope.dart';
import '../capture/quick_capture_screen.dart';
import '../common.dart';
import '../tasks/task_card.dart';
import '../tasks/task_detail_screen.dart';
import '../theme.dart';

/// Tasks that wait on someone else. Whose turn is it to follow up?
bool isWaitingTask(TaskItem t) => !t.isCompleted && (t.status == TaskStatus.waiting || t.waitingOn.trim().isNotEmpty);

/// «بانتظار»: things you are waiting for, follow-ups due first.
class WaitingScreen extends StatelessWidget {
  const WaitingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final today = Day.today();
    final items = app.tasks.where(isWaitingTask).toList()
      ..sort((a, b) {
        final fa = a.followUpDate;
        final fb = b.followUpDate;
        if (fa == null && fb == null) return a.createdAt.compareTo(b.createdAt);
        if (fa == null) return 1;
        if (fb == null) return -1;
        return fa.compareTo(fb);
      });
    final due = items.where((t) => t.followUpDate != null && !t.followUpDate!.isAfter(today)).toList();
    final later = items.where((t) => !due.contains(t)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr.waitingTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openQuickCapture(context, text: tr.isArabic ? 'بانتظار ' : 'waiting for '),
        icon: const Icon(Icons.add),
        label: Text(tr.add),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(tr.waitingHint, style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.4)),
          ),
          if (items.isEmpty) EmptyState(icon: Icons.hourglass_empty, title: tr.noWaitingTitle, body: tr.noWaitingBody),
          if (due.isNotEmpty) SectionLabel(tr.followUpToday),
          for (final t in due) WaitingTile(t: t),
          if (later.isNotEmpty && due.isNotEmpty) SectionLabel(tr.laterLabel),
          for (final t in later) WaitingTile(t: t),
        ],
      ),
    );
  }
}

class WaitingTile extends StatelessWidget {
  final TaskItem t;
  const WaitingTile({super.key, required this.t});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final today = Day.today();
    final f = t.followUpDate;
    final late = f != null && !f.isAfter(today);
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TaskDetailScreen(taskId: t.id!))),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.hourglass_empty, size: 20, color: p.followUp),
          const SizedBox(width: 8),
          Expanded(
            child: Text(isolate(t.title), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.text)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            if (t.waitingOn.isNotEmpty) tr.waitingOnName(t.waitingOn),
            if (f != null) tr.followUpOn(formatDayRelative(f, today: today)),
            tr.sinceText(formatDayRelative(Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(t.createdAt)), today: today)),
          ].join(' · '),
          style: TextStyle(fontSize: 12, color: late ? p.danger : p.textMuted),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton.icon(
            onPressed: () async {
              await app.followedUp(t);
              if (context.mounted) showInfoSnack(context, tr.followedUpSnack);
            },
            icon: const Icon(Icons.phone_forwarded_outlined, size: 18),
            label: Text(tr.followedUp),
          ),
          TextButton.icon(
            onPressed: () => toggleTaskCompletion(context, t),
            icon: const Icon(Icons.done_all, size: 18),
            label: Text(tr.arrived),
          ),
        ]),
      ]),
    );
  }
}
