import 'package:flutter/material.dart';

import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../data/extras_repo.dart';
import '../app_scope.dart';
import '../common.dart';
import '../icons.dart';
import '../theme.dart';

/// «جهّزني»: reusable checklists. Using one creates a task with the items.
class TemplatesScreen extends StatelessWidget {
  const TemplatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr.prepareMe)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TemplateEditorScreen())),
        icon: const Icon(Icons.add),
        label: Text(tr.newChecklist),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(tr.prepareMeHint, style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.4)),
          ),
          if (app.templates.isEmpty) EmptyState(icon: Icons.checklist, title: tr.noTemplates),
          for (final t in app.templates)
            AppCard(
              onTap: () => useTemplateSheet(context, t),
              child: Row(children: [
                Icon(templateIcon(t.icon), color: p.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.text)),
                    Text(tr.itemsCount(t.items.length), style: TextStyle(fontSize: 12, color: p.textMuted)),
                  ]),
                ),
                IconButton(
                  tooltip: tr.edit,
                  icon: Icon(Icons.edit_outlined, color: p.textMuted),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => TemplateEditorScreen(template: t))),
                ),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Asks for an optional date, then creates the checklist task.
Future<void> useTemplateSheet(BuildContext context, ChecklistTemplate t) async {
  final app = AppScope.read(context);
  Day? due;
  final go = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final p = Palette.of(ctx);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.prepareTaskTitle(t.name), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: p.text)),
            const SizedBox(height: 4),
            Text(t.items.join(tr.listSeparator), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textMuted)),
            const SizedBox(height: 8),
            FormRow(
              icon: Icons.event_outlined,
              label: tr.forWhen,
              value: due == null ? null : formatDayLong(due!),
              onTap: () async {
                final d = await pickDay(ctx, initial: due ?? Day.today());
                if (d != null) setS(() => due = d);
              },
              onClear: () => setS(() => due = null),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.check),
                label: Text(tr.createChecklist),
              ),
            ),
          ]),
        ),
      );
    }),
  );
  if (go != true) return;
  await app.useTemplate(t, due: due);
  if (context.mounted) showInfoSnack(context, tr.checklistCreated(t.name));
}

class TemplateEditorScreen extends StatefulWidget {
  final ChecklistTemplate? template;
  const TemplateEditorScreen({super.key, this.template});

  @override
  State<TemplateEditorScreen> createState() => _TemplateEditorScreenState();
}

class _TemplateEditorScreenState extends State<TemplateEditorScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.template?.name ?? '');
  late final TextEditingController _items = TextEditingController(text: widget.template?.items.join('\n') ?? '');
  late String _icon = widget.template?.icon ?? 'check';

  @override
  void dispose() {
    _name.dispose();
    _items.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final app = AppScope.read(context);
    final name = _name.text.trim();
    final items = _items.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (name.isEmpty || items.isEmpty) {
      showInfoSnack(context, tr.checklistNeedsNameItems);
      return;
    }
    final t = widget.template ?? ChecklistTemplate(name: name, items: items);
    t
      ..name = name
      ..items = items
      ..icon = _icon;
    await app.saveTemplate(t);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final t = widget.template;
    return Scaffold(
      appBar: AppBar(
        title: Text(t == null ? tr.newChecklist : tr.editChecklist),
        actions: [
          if (t != null)
            IconButton(
              tooltip: tr.delete,
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await confirmDialog(context,
                    title: tr.deleteChecklistQ, body: t.name, confirmLabel: tr.delete, destructive: true);
                if (!ok) return;
                await app.deleteTemplate(t.id!);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton(onPressed: _save, child: Text(tr.save)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            autofocus: t == null,
            decoration: InputDecoration(labelText: tr.checklistName, hintText: tr.checklistNameHint, border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in kTemplateIcons.keys)
              ChoiceChip(
                label: Icon(kTemplateIcons[k], size: 20),
                selected: _icon == k,
                onSelected: (_) => setState(() => _icon = k),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _items,
            minLines: 8,
            maxLines: 20,
            decoration: InputDecoration(
              labelText: tr.checklistItems,
              hintText: tr.checklistItemsHint,
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(tr.checklistVoiceTip, style: TextStyle(fontSize: 12, color: p.textMuted)),
        ],
      ),
    );
  }
}
