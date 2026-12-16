import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../data/backup_service.dart';
import '../../data/settings_repo.dart';
import '../../platform/native_bridge.dart';
import '../../state/app_state.dart';
import '../app_scope.dart';
import '../common.dart';
import '../theme.dart';
import 'categories_screen.dart';
import 'phone_calendars_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  PermState _notifPerm = PermState.unavailable;
  bool _exact = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPerms());
  }

  Future<void> _refreshPerms() async {
    final app = AppScope.read(context);
    final n = await app.native.notificationPermission();
    final e = await app.native.canScheduleExact();
    if (!mounted) return;
    setState(() {
      _notifPerm = n;
      _exact = e;
    });
  }

  String _permText(PermState s) => switch (s) {
        PermState.granted => tr.permGranted,
        PermState.denied => tr.permNotGranted,
        PermState.permanentlyDenied => tr.permBlocked,
        PermState.unavailable => tr.permUnavailable,
      };

  // ------------------------------------------------------------ backup

  Future<void> _export() async {
    final app = AppScope.read(context);
    final go = await confirmDialog(context, title: tr.exportBackup, body: tr.exportContentsBody, confirmLabel: tr.save);
    if (!go || !mounted) return;
    try {
      final bytes = await app.buildBackup();
      final d = Day.today();
      final name = 'tarteeb-backup-${d.toIso()}.json';
      final ok = await app.native.saveDocument(name, 'application/json', bytes);
      if (mounted) showInfoSnack(context, ok ? tr.backupSaved : tr.backupNotSaved);
    } catch (_) {
      if (mounted) showInfoSnack(context, tr.backupFailed);
    }
  }

  Future<void> _restore() async {
    final app = AppScope.read(context);
    final bytes = await app.native.openDocument();
    if (bytes == null || !mounted) return;
    CoreBackup core;
    try {
      core = BackupService.parse(utf8.decode(bytes, allowMalformed: false));
    } on BackupException catch (e) {
      showInfoSnack(context, tr.backupInvalid(e.code));
      return;
    } on FormatException {
      showInfoSnack(context, tr.backupInvalid('not_json'));
      return;
    }

    final lines = <String>[
      tr.previewLine(tr.tabTasks, core.count('tasks')),
      tr.previewLine(tr.subtasks, core.count('subtasks')),
      tr.previewLine(tr.followUpUpdates, core.count('task_updates')),
      tr.previewLine(tr.taskCategories, core.count('task_categories')),
      tr.previewLine(tr.tabHabits, core.count('habits')),
      tr.previewLine(tr.habitCompletions, core.count('habit_completions')),
      tr.previewLine(tr.repeatingReminders, core.count('interval_reminders')),
    ];
    final ok = await confirmDialog(
      context,
      title: tr.restoreConfirmTitle,
      body: '${lines.join('\n')}\n\n${tr.restoreReplacesTasksHabits}',
      confirmLabel: tr.restore,
      destructive: true,
    );
    if (!ok) return;
    try {
      await app.restore(core);
      if (mounted) showInfoSnack(context, tr.restoreDone);
    } catch (_) {
      if (mounted) showInfoSnack(context, tr.restoreFailedUnchanged);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final st = app.settings;

    Widget header(String text) => SectionLabel(text);

    return Scaffold(
      appBar: AppBar(title: Text(tr.tabSettings)),
      body: RefreshIndicator(
        onRefresh: _refreshPerms,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            header(tr.appearance),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr.theme, style: TextStyle(color: p.textMuted, fontSize: 13)),
                  const SizedBox(height: 6),
                  SegmentedButton<ThemePref>(
                    segments: [
                      ButtonSegment(value: ThemePref.system, label: Text(tr.themeSystem)),
                      ButtonSegment(value: ThemePref.light, label: Text(tr.themeLight)),
                      ButtonSegment(value: ThemePref.dark, label: Text(tr.themeDark)),
                    ],
                    selected: {st.theme},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => app.updateSettings((x) => x.theme = s.first),
                  ),
                  const SizedBox(height: 12),
                  Text(tr.language, style: TextStyle(color: p.textMuted, fontSize: 13)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'ar', label: Text('العربية')),
                      ButtonSegment(value: 'en', label: Text('English')),
                    ],
                    selected: {st.language},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => app.updateSettings((x) => x.language = s.first),
                  ),
                  const SizedBox(height: 4),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr.weekStartsOn),
                    trailing: DropdownButton<int>(
                      value: st.weekStart,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final d in const [0, 1, 6]) DropdownMenuItem(value: d, child: Text(tr.weekdayFull(d))),
                      ],
                      onChanged: (v) => app.updateSettings((x) => x.weekStart = v ?? 0),
                    ),
                  ),
                ],
              ),
            ),
            header(tr.phoneCalendars),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text(tr.phoneCalendars),
                subtitle: Text(!app.calendarReady
                    ? tr.notConnected
                    : (app.defaultCalendar == null
                        ? tr.calendarsShownCount(app.shownCalendars.length)
                        : '${tr.calendarsShownCount(app.shownCalendars.length)} · ${tr.newGoesTo(app.defaultCalendar!.name)}')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PhoneCalendarsScreen())),
              ),
            ),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.schedule_outlined),
                title: Text(tr.availabilityHours),
                subtitle: Text(
                    '${tr.availabilityRange(formatMinutes(st.availStart), formatMinutes(st.availEnd % 1440))}\n${tr.availabilityHint}'),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final from = await pickMinutes(context, initial: st.availStart);
                  if (from == null || !context.mounted) return;
                  final to = await pickMinutes(context, initial: st.availEnd % 1440);
                  if (to == null) return;
                  // "Until 00:00" means the end of the day.
                  final end = to == 0 ? 1440 : to;
                  if (end <= from) {
                    if (context.mounted) showInfoSnack(context, tr.endBeforeStart);
                    return;
                  }
                  await app.updateSettings((x) {
                    x.availStart = from;
                    x.availEnd = end;
                  });
                },
              ),
            ),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.work_outline),
                title: Text(tr.workHours),
                subtitle: Text(st.workMask == 0
                    ? '${tr.workHoursOff}\n${tr.workHoursHint}'
                    : '${_daysText(st.workMask, st.weekStart)} · ${tr.availabilityRange(formatMinutes(st.workStart), formatMinutes(st.workEnd))}\n${tr.workHoursHint}'),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showDialog<void>(context: context, builder: (_) => _WorkHoursDialog(app: app)),
              ),
            ),
            header(tr.categoriesSection),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.label_outline),
                  title: Text(tr.taskCategories),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const CategoriesScreen())),
                ),
              ]),
            ),
            header(tr.notifications),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: Text(tr.notificationPermission),
                  subtitle: Text(_permText(_notifPerm)),
                  trailing: _notifPerm == PermState.granted
                      ? null
                      : TextButton(
                          onPressed: () async {
                            final r = await app.native.requestNotificationPermission();
                            if (r == PermState.permanentlyDenied) await app.native.openAppSettings();
                            await _refreshPerms();
                          },
                          child: Text(tr.allow),
                        ),
                ),
                ListTile(
                  leading: const Icon(Icons.alarm),
                  title: Text(tr.exactReminders),
                  subtitle: Text(_exact ? tr.exactOn : tr.exactOff),
                  trailing: _exact
                      ? null
                      : TextButton(
                          onPressed: () async {
                            await app.native.openExactAlarmSettings();
                          },
                          child: Text(tr.allow),
                        ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.task_alt),
                  title: Text(tr.taskRemindersSetting),
                  value: st.taskReminders,
                  onChanged: (v) => app.updateSettings((x) => x.taskReminders = v),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.repeat),
                  title: Text(tr.habitRemindersSetting),
                  value: st.habitReminders,
                  onChanged: (v) => app.updateSettings((x) => x.habitReminders = v),
                ),
              ]),
            ),
            header(tr.dataSection),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.upload_file_outlined),
                  title: Text(tr.exportBackup),
                  subtitle: Text(tr.exportBackupHint),
                  onTap: _export,
                ),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: Text(tr.restoreBackup),
                  subtitle: Text(tr.restoreBackupHint),
                  onTap: _restore,
                ),
                if (app.hasDemoData)
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: Text(tr.removeSampleData),
                    onTap: () async {
                      final ok = await confirmDialog(context,
                          title: tr.removeSampleData, body: tr.removeSampleDataBody, confirmLabel: tr.remove);
                      if (ok) await app.removeDemoData();
                    },
                  )
                else if (!st.demoInserted)
                  ListTile(
                    leading: const Icon(Icons.auto_awesome_outlined),
                    title: Text(tr.addSampleData),
                    subtitle: Text(tr.addSampleDataHint),
                    onTap: () => app.insertDemoData(),
                  ),
              ]),
            ),
            header(tr.privacy),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(tr.privacyText, style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.5)),
            ),
            const SizedBox(height: 16),
            Center(child: Text('ترتيب · Tarteeb 1.1.0', style: TextStyle(fontSize: 12, color: p.textMuted))),
          ],
        ),
      ),
    );
  }
}

String _daysText(int mask, int weekStart) => [
      for (var i = 0; i < 7; i++)
        if ((mask >> ((weekStart + i) % 7)) & 1 == 1) weekdayName((weekStart + i) % 7, short: true),
    ].join('، ');

/// Work days and hours. Saved as busy time for the day plan and free-time finder.
class _WorkHoursDialog extends StatefulWidget {
  final AppState app;
  const _WorkHoursDialog({required this.app});

  @override
  State<_WorkHoursDialog> createState() => _WorkHoursDialogState();
}

class _WorkHoursDialogState extends State<_WorkHoursDialog> {
  late int _mask;
  late int _start;
  late int _end;

  @override
  void initState() {
    super.initState();
    final st = widget.app.settings;
    _mask = st.workMask == 0 ? 0x1F : st.workMask;
    _start = st.workStart;
    _end = st.workEnd;
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.app.settings;
    return AlertDialog(
      title: Text(tr.workHours),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.workDays),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < 7; i++)
              Builder(builder: (_) {
                final wd = (st.weekStart + i) % 7;
                return FilterChip(
                  label: Text(weekdayName(wd, short: true)),
                  selected: (_mask >> wd) & 1 == 1,
                  onSelected: (v) => setState(() => _mask = v ? (_mask | (1 << wd)) : (_mask & ~(1 << wd))),
                );
              }),
          ]),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr.fromLabel),
            trailing: Text(formatMinutes(_start)),
            onTap: () async {
              final m = await pickMinutes(context, initial: _start);
              if (m != null) setState(() => _start = m);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr.toLabel),
            trailing: Text(formatMinutes(_end)),
            onTap: () async {
              final m = await pickMinutes(context, initial: _end);
              if (m != null) setState(() => _end = m);
            },
          ),
        ]),
      ),
      actions: [
        if (st.workMask != 0)
          TextButton(
            onPressed: () async {
              await widget.app.updateSettings((x) => x.workMask = 0);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(tr.clearWork),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr.cancel)),
        FilledButton(
          onPressed: () async {
            if (_end <= _start) {
              showInfoSnack(context, tr.endBeforeStart);
              return;
            }
            await widget.app.updateSettings((x) {
              x.workMask = _mask;
              x.workStart = _start;
              x.workEnd = _end;
            });
            if (context.mounted) Navigator.of(context).pop();
          },
          child: Text(tr.save),
        ),
      ],
    );
  }
}
