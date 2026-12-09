import 'package:flutter/material.dart';

import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../data/extras_repo.dart';
import '../app_scope.dart';
import '../capture/quick_capture_screen.dart';
import '../common.dart';
import '../theme.dart';

/// «لا يفوتك»: expiry and renewal dates, soonest first.
class DeadlinesScreen extends StatelessWidget {
  const DeadlinesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final today = Day.today();
    final active = app.deadlines.where((d) => !d.done).toList();
    final done = app.deadlines.where((d) => d.done).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr.dontMissTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editDeadline(context, null),
        icon: const Icon(Icons.add),
        label: Text(tr.add),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(tr.dontMissHint, style: TextStyle(fontSize: 13, color: Palette.of(context).textMuted, height: 1.4)),
          ),
          if (app.deadlines.isEmpty)
            EmptyState(
              icon: Icons.event_busy_outlined,
              title: tr.noDeadlinesTitle,
              body: tr.noDeadlinesBody,
              action: OutlinedButton.icon(
                onPressed: () => openQuickCapture(context, listen: true),
                icon: const Icon(Icons.mic),
                label: Text(tr.speak),
              ),
            ),
          for (final d in active) DeadlineTile(d: d, today: today),
          if (done.isNotEmpty) SectionLabel(tr.renewedOrDone),
          for (final d in done) DeadlineTile(d: d, today: today),
        ],
      ),
    );
  }
}

class DeadlineTile extends StatelessWidget {
  final Deadline d;
  final Day today;
  const DeadlineTile({super.key, required this.d, required this.today});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final left = d.daysLeft(today);
    final color = d.done ? p.textMuted : (left < 0 ? p.danger : (left <= 30 ? p.warning : p.success));
    return AppCard(
      onTap: () => editDeadline(context, d),
      child: Row(children: [
        Container(
          width: 56,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            Text(d.done ? '✓' : (left < 0 ? '!' : '$left'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
            Text(d.done ? '' : tr.daysShort, style: TextStyle(fontSize: 10, color: color)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isolate(d.title),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                    decoration: d.done ? TextDecoration.lineThrough : null)),
            const SizedBox(height: 2),
            Text('${tr.expiresOn(formatDayShort(d.expiresOn, today: today))} · ${tr.daysLeftText(left)}',
                style: TextStyle(fontSize: 12, color: p.textMuted)),
          ]),
        ),
        Icon(Icons.chevron_left, color: p.textMuted),
      ]),
    );
  }
}

/// Add or edit a «لا يفوتك» item.
Future<void> editDeadline(BuildContext context, Deadline? existing) async {
  final app = AppScope.read(context);
  final title = TextEditingController(text: existing?.title ?? '');
  final notes = TextEditingController(text: existing?.notes ?? '');
  var date = existing?.expiresOn;
  var finished = existing?.done ?? false;
  final days = {...(existing?.remindDays ?? const [30, 7, 1])};
  const choices = [90, 60, 30, 14, 7, 3, 1, 0];
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final p = Palette.of(ctx);
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(existing == null ? tr.newDeadline : tr.editDeadline,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: p.text)),
            const SizedBox(height: 12),
            TextField(
              controller: title,
              autofocus: existing == null,
              decoration: InputDecoration(labelText: tr.deadlineWhat, hintText: tr.deadlineWhatHint, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            FormRow(
              icon: Icons.event_busy_outlined,
              label: tr.expiryDate,
              value: date == null ? null : formatDayLong(date!),
              onTap: () async {
                final d = await pickDay(ctx, initial: date ?? Day.today().addDays(30));
                if (d != null) setS(() => date = d);
              },
            ),
            const SizedBox(height: 8),
            Text(tr.remindMeBefore, style: TextStyle(color: p.textMuted, fontSize: 13)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in choices)
                FilterChip(
                  label: Text(tr.beforeDays(c)),
                  selected: days.contains(c),
                  onSelected: (v) => setS(() => v ? days.add(c) : days.remove(c)),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: notes,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(labelText: tr.notes, border: const OutlineInputBorder()),
            ),
            if (existing != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr.deadlineFinished),
                subtitle: Text(tr.deadlineFinishedHint),
                value: finished,
                onChanged: (v) => setS(() => finished = v),
              ),
            const SizedBox(height: 14),
            Row(children: [
              if (existing != null)
                IconButton(
                  tooltip: tr.delete,
                  icon: Icon(Icons.delete_outline, color: p.danger),
                  onPressed: () async {
                    final ok = await confirmDialog(ctx,
                        title: tr.deleteDeadlineQ, body: existing.title, confirmLabel: tr.delete, destructive: true);
                    if (!ok) return;
                    await app.deleteDeadline(existing.id!);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              if (existing != null && !existing.done)
                TextButton.icon(
                  onPressed: () async {
                    // Renewed: pick the new expiry date; reminders move with it.
                    final d = await pickDay(ctx, initial: existing.expiresOn.addMonths(12));
                    if (d == null) return;
                    existing.expiresOn = d;
                    await app.saveDeadline(existing);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                      showInfoSnack(context, tr.renewedTo(formatDayShort(d)));
                    }
                  },
                  icon: const Icon(Icons.autorenew),
                  label: Text(tr.renewed),
                ),
              const Spacer(),
              FilledButton(
                onPressed: () async {
                  final t = title.text.trim();
                  if (t.isEmpty || date == null) {
                    showInfoSnack(ctx, tr.deadlineNeedsTitleDate);
                    return;
                  }
                  final rd = days.toList()..sort((a, b) => b.compareTo(a));
                  if (existing == null) {
                    await app.addDeadline(Deadline(title: t, expiresOn: date!, remindDays: rd, notes: notes.text.trim()));
                  } else {
                    existing
                      ..title = t
                      ..expiresOn = date!
                      ..remindDays = rd
                      ..done = finished
                      ..notes = notes.text.trim();
                    await app.saveDeadline(existing);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text(tr.save),
              ),
            ]),
          ]),
        ),
      );
    }),
  );
}
