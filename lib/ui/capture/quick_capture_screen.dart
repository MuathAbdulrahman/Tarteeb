import 'package:flutter/material.dart';

import '../../calendar/calendar_service.dart';
import '../../calendar/phone_calendar.dart';
import '../../capture/capture_models.dart';
import '../../capture/capture_extras.dart';
import '../../capture/capture_parser.dart';
import '../../capture/free_query.dart';
import '../../capture/recurrence.dart';
import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../data/extras_repo.dart';
import '../../data/interval_reminder_repo.dart';
import '../../domain/task_models.dart';
import '../../platform/native_bridge.dart';
import '../app_scope.dart';
import '../common.dart';
import '../tasks/task_editor_screen.dart';
import '../theme.dart';
import 'recurrence_sheet.dart';

/// "فهمت…": type a sentence, check what was understood, then save.
class QuickCaptureScreen extends StatefulWidget {
  final Day? initialDate;
  final String initialText;
  final bool autoListen;

  /// Prefilled time (e.g. from a free slot on «يومي»), used while the text
  /// itself names no time.
  final int? initialStart;
  final int? initialDuration;
  const QuickCaptureScreen({
    super.key,
    this.initialDate,
    this.initialText = '',
    this.autoListen = false,
    this.initialStart,
    this.initialDuration,
  });

  @override
  State<QuickCaptureScreen> createState() => _QuickCaptureScreenState();
}

class _QuickCaptureScreenState extends State<QuickCaptureScreen> {
  late final TextEditingController _text = TextEditingController(text: widget.initialText);
  final _titleCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  CaptureDraft _parsed = CaptureDraft();

  /// Set when the text asks for free time («أبي ساعتين فاضية بكرة»).
  FreeQuery? _free;
  DeadlineHit? _deadline;
  WaitingHit? _waiting;

  /// Fields the person changed by hand. A present key wins over the parser.
  final Map<String, Object?> _ov = {};
  bool _unparsedAck = false;
  bool _conflictAck = false;
  SlotCheck? _check;
  bool _checkFailed = false;
  bool _busy = false;
  bool _listening = false;
  int? _calendarId;
  int? _categoryId;
  String? _opId;
  String? _opKey;
  CreateOutcome? _lastOutcome;

  @override
  void initState() {
    super.initState();
    _reparse();
    _text.addListener(() => setState(_reparse));
    if (widget.autoListen) WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  /// Speech → text through the phone's recognizer, then the same parser and
  /// the same confirmation as typed text. Nothing is saved without a tap.
  Future<void> _listen() async {
    if (_listening) return;
    final app = AppScope.read(context);
    setState(() => _listening = true);
    final lang = app.settings.language == 'en' ? 'en-US' : 'ar-SA';
    final (status, text) = await app.native.listen(lang: lang, prompt: tr.speakNow);
    if (!mounted) return;
    setState(() => _listening = false);
    if (status == 'ok') {
      _ov.clear();
      _text.text = text.trim();
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    } else if (status == 'unavailable') {
      showInfoSnack(context, tr.voiceUnavailable);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _titleCtrl.dispose();
    _locationCtrl.dispose();
    super.dispose();
  }

  void _reparse() {
    _parsed = parseCapture(_text.text, now: AppClock.now());
    _free = parseFreeQuery(_text.text, now: AppClock.now());
    _deadline = _free == null ? detectDeadline(_text.text, now: AppClock.now()) : null;
    _waiting = detectWaiting(_text.text);
    if (widget.initialDate != null && _parsed.date == null && _parsed.recurrence == null && !_ov.containsKey('date')) {
      _parsed.date = widget.initialDate;
    }
    if (widget.initialStart != null &&
        _parsed.startMin == null &&
        _parsed.kind != CaptureKind.reminder &&
        !(_parsed.kind == CaptureKind.task && _parsed.kindFromWords)) {
      // A free slot was tapped: the text is an appointment in that slot.
      _parsed.kind = CaptureKind.event;
      _parsed.date ??= widget.initialDate;
      _parsed.startMin = widget.initialStart;
      _parsed.durationMin ??= widget.initialDuration;
      _parsed.notes.removeAll({CaptureNote.noTimeAllDay, CaptureNote.defaultDuration});
    }
    if (!_ov.containsKey('title')) _titleCtrl.text = _parsed.title;
    if (!_ov.containsKey('location')) _locationCtrl.text = _parsed.location;
    _unparsedAck = false;
    _conflictAck = false;
    _check = null;
    _checkFailed = false;
    _lastOutcome = null;
  }

  void _set(String key, Object? value) {
    setState(() {
      _ov[key] = value;
      _conflictAck = false;
      _check = null;
      _lastOutcome = null;
    });
  }

  CaptureDraft get _d {
    final d = _parsed.copy();
    final today = Day.today();
    if (_ov.containsKey('kind')) d.kind = _ov['kind'] as CaptureKind;
    if (_ov.containsKey('title')) d.title = _ov['title'] as String;
    if (_ov.containsKey('location')) d.location = _ov['location'] as String;
    if (_ov.containsKey('date')) {
      d.date = _ov['date'] as Day?;
      d.altDate = null;
      d.notes.removeAll({CaptureNote.dayMonthGuess, CaptureNote.assumedTomorrow, CaptureNote.pastDate});
    }
    if (_ov.containsKey('start')) {
      d.startMin = _ov['start'] as int?;
      d.altStartMin = null;
      d.notes.removeAll({CaptureNote.ampmGuess, CaptureNote.approxTime});
    }
    if (_ov.containsKey('duration')) {
      d.durationMin = _ov['duration'] as int?;
      d.notes.remove(CaptureNote.defaultDuration);
    }
    if (_ov.containsKey('rec')) {
      d.recurrence = _ov['rec'] as RecurrenceSpec?;
      d.notes.remove(CaptureNote.assumedWeekly);
    }
    if (d.kind == CaptureKind.reminder) {
      d.intervalMin ??= 60;
      d.startMin ??= 8 * 60;
      d.windowEndMin ??= 22 * 60;
      if (_ov.containsKey('interval')) d.intervalMin = _ov['interval'] as int;
      if (_ov.containsKey('wend')) {
        d.windowEndMin = _ov['wend'] as int;
        d.notes.remove(CaptureNote.defaultWindow);
      }
      if (_ov.containsKey('start')) d.notes.remove(CaptureNote.defaultWindow);
      if (d.recurrence != null && d.recurrence!.freq != RecurFreq.weekly) d.recurrence = null;
      d.notes.removeAll({
        CaptureNote.noTimeAllDay,
        CaptureNote.defaultDuration,
        CaptureNote.taskCannotRepeat,
        CaptureNote.pastDate,
        CaptureNote.assumedTomorrow,
        CaptureNote.skipsSomeDates,
        CaptureNote.ampmGuess,
      });
      return d;
    }
    d.notes.remove(CaptureNote.defaultWindow);
    if (d.kind == CaptureKind.event) {
      d.date ??= today;
      if (d.recurrence != null) d.date = alignStart(d.recurrence!, d.date!);
      if (d.startMin != null && d.durationMin == null) {
        d.durationMin = 60;
        d.notes.add(CaptureNote.defaultDuration);
      }
      if (d.startMin == null) {
        d.notes.add(CaptureNote.noTimeAllDay);
      } else {
        d.notes.remove(CaptureNote.noTimeAllDay);
      }
      d.notes.remove(CaptureNote.taskCannotRepeat);
    } else {
      d.notes.removeAll({CaptureNote.noTimeAllDay, CaptureNote.defaultDuration, CaptureNote.taskCannotRepeat});
      // A repeating task needs a first due date.
      if (d.recurrence != null) d.date = alignStart(d.recurrence!, d.date ?? today);
    }
    final rec = d.recurrence;
    d.notes.remove(CaptureNote.skipsSomeDates);
    if (rec != null && d.date != null) {
      if ((rec.freq == RecurFreq.monthly && d.date!.day > 28) ||
          (rec.freq == RecurFreq.yearly && d.date!.month == 2 && d.date!.day == 29)) {
        d.notes.add(CaptureNote.skipsSomeDates);
      }
    }
    if (d.date != null && d.date!.isBefore(today)) {
      d.notes.add(CaptureNote.pastDate);
    } else {
      d.notes.remove(CaptureNote.pastDate);
    }
    return d;
  }

  // ------------------------------------------------------------------ save

  Future<PhoneCalendar?> _pickCalendar() async {
    final app = AppScope.read(context);
    final cals = app.writableCalendars;
    if (cals.isEmpty) {
      showInfoSnack(context, tr.noWritableCalendar);
      return null;
    }
    final picked = await showModalBottomSheet<PhoneCalendar>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(tr.chooseCalendarForNew, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            for (final c in cals)
              ListTile(
                leading: CircleAvatar(radius: 8, backgroundColor: Color((c.color & 0xFFFFFFFF) | 0xFF000000)),
                title: Text(c.name),
                subtitle: Text(c.account, textDirection: TextDirection.ltr),
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (picked != null) {
      _calendarId = picked.id;
      await app.setDefaultCalendar(picked.id);
      if (mounted) setState(() {});
    }
    return picked;
  }

  Future<bool> _ensureCalendarAccess() async {
    final app = AppScope.read(context);
    if (app.calRead == PermState.granted && app.calWrite == PermState.granted) return true;
    if (app.calRead == PermState.unavailable && app.calWrite == PermState.unavailable) {
      await app.refreshCalendars();
      if (app.calRead == PermState.granted && app.calWrite == PermState.granted) return true;
    }
    if (app.calRead == PermState.permanentlyDenied || app.calWrite == PermState.permanentlyDenied) {
      if (!mounted) return false;
      final go = await confirmDialog(context,
          title: tr.calendarPermissionTitle, body: tr.calendarDeniedBody, confirmLabel: tr.openAppSettings);
      if (go) await app.native.openAppSettings();
      return false;
    }
    final ok = await app.requestCalendarAccess();
    return ok && app.calWrite == PermState.granted;
  }

  Future<void> _save() async {
    final d = _d;
    final app = AppScope.read(context);
    if (d.title.trim().isEmpty) {
      showInfoSnack(context, tr.titleRequired);
      return;
    }
    if (d.unparsed.isNotEmpty && !_unparsedAck) {
      showInfoSnack(context, tr.confirmUnparsedFirst);
      return;
    }
    if (d.kind == CaptureKind.reminder) {
      await _saveReminder(d);
      return;
    }
    if (d.kind == CaptureKind.task) {
      await _saveTask(d);
      return;
    }
    setState(() => _busy = true);
    try {
      if (!await _ensureCalendarAccess()) {
        if (mounted) showInfoSnack(context, tr.calendarNeeded);
        return;
      }
      if (!mounted) return;
      var cal = app.calendarById(_calendarId ?? 0) ?? app.defaultCalendar;
      cal ??= await _pickCalendar();
      if (cal == null || !mounted) return;
      final plan = planEvent(d, cal.id);
      final key = '${plan.toArgs()}';
      if (_opKey != key) {
        _opKey = key;
        _opId = CalendarService.newOpId();
      }
      if (!_conflictAck) {
        final from = plan.slots.map((s) => s.$1).reduce((a, b) => a < b ? a : b);
        final to = plan.slots.map((s) => s.$2).reduce((a, b) => a > b ? a : b);
        final evs = await app.eventsBetween(from - 60000, to + 60000, alsoCalendar: cal.id);
        if (!mounted) return;
        if (evs == null) {
          setState(() {
            _checkFailed = true;
            _check = null;
          });
          return;
        }
        final check = checkSlots(plan.slots, plan.title, plan.allDay, evs);
        if (!check.clear) {
          setState(() {
            _check = check;
            _checkFailed = false;
          });
          return;
        }
      }
      final res = await app.createEvent(plan, _opId!);
      if (!mounted) return;
      setState(() => _lastOutcome = res.outcome);
      switch (res.outcome) {
        case CreateOutcome.saved:
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pop();
          messenger.showSnackBar(SnackBar(content: Text(tr.eventSavedIn(cal.name))));
          break;
        case CreateOutcome.savedUnverified:
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pop();
          messenger.showSnackBar(SnackBar(content: Text(tr.eventSavedUnverified)));
          break;
        case CreateOutcome.failed:
        case CreateOutcome.unknown:
          break;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveTask(CaptureDraft d) async {
    final app = AppScope.read(context);
    // «بانتظار»: the date said is when to follow up.
    final waiting = _waiting != null;
    setState(() => _busy = true);
    final now = AppClock.now().millisecondsSinceEpoch;
    final t = await app.addTask(TaskItem(
      title: d.title.trim(),
      categoryId: _categoryId,
      notes: d.location.isEmpty ? '' : '${tr.locationLabel}: ${d.location}',
      dueDate: waiting ? null : d.date,
      dueMinutes: waiting || d.date == null ? null : d.startMin,
      repeat: waiting || d.date == null ? null : d.recurrence,
      status: waiting ? TaskStatus.waiting : TaskStatus.notStarted,
      waitingOn: _waiting?.person ?? '',
      followUpDate: waiting ? d.date : null,
      createdAt: now,
      updatedAt: now,
    ));
    if (!mounted) return;
    setState(() => _busy = false);
    final saved = t.id != null && app.taskById(t.id!) != null;
    if (!saved) {
      showInfoSnack(context, tr.taskNotSaved);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(tr.taskSaved)));
  }

  Future<void> _saveReminder(CaptureDraft d) async {
    final app = AppScope.read(context);
    if (d.windowEndMin! < d.startMin!) {
      showInfoSnack(context, tr.windowEndBeforeStart);
      return;
    }
    setState(() => _busy = true);
    var perm = await app.native.notificationPermission();
    if (perm == PermState.denied) perm = await app.native.requestNotificationPermission();
    final r = await app.addIntervalReminder(IntervalReminder(
      title: d.title.trim(),
      intervalMin: d.intervalMin!,
      startMin: d.startMin!,
      endMin: d.windowEndMin!,
      weekdayMask: d.recurrence?.weekdayMask ?? 0x7F,
    ));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!app.intervalReminders.any((x) => x.id == r.id)) {
      showInfoSnack(context, tr.taskNotSaved);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(
      content: Text(perm == PermState.granted || perm == PermState.unavailable
          ? tr.intervalSaved(tr.everyInterval(r.intervalMin), formatMinutes(r.startMin), formatMinutes(r.endMin))
          : tr.intervalSavedNoNotifications),
    ));
  }

  Future<void> _openInCalendarApp() async {
    final d = _d;
    final app = AppScope.read(context);
    final plan = planEvent(d, 0);
    final ok = await app.native.openInsertEditor(plan.toArgs());
    if (!ok && mounted) showInfoSnack(context, tr.noCalendarApp);
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final app = AppScope.of(context);
    final d = _d;
    final hasText = _text.text.trim().isNotEmpty;
    final isEvent = d.kind == CaptureKind.event;
    final cal = app.calendarById(_calendarId ?? 0) ?? app.defaultCalendar;
    final blocked = _busy || !hasText;
    final tpl = hasText && _free == null ? detectTemplate(_text.text, app.templates, now: AppClock.now()) : null;
    final special = _free != null || tpl != null || _deadline != null;

    String saveLabel;
    if (_check != null && !_check!.clear && !_conflictAck) {
      saveLabel = tr.saveAnyway;
    } else {
      saveLabel = isEvent
          ? tr.saveAppointment
          : (d.kind == CaptureKind.reminder ? tr.saveReminder : tr.saveTask);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(tr.quickAdd),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => TaskEditorScreen(initialDueDate: widget.initialDate))),
            child: Text(tr.detailedForm),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  TextField(
                    controller: _text,
                    autofocus: widget.initialText.isEmpty && !widget.autoListen,
                    minLines: 2,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    style: const TextStyle(fontSize: 17, height: 1.4),
                    decoration: InputDecoration(
                      hintText: tr.quickAddHint,
                      border: const OutlineInputBorder(),
                      suffixIcon: hasText
                          ? IconButton(
                              tooltip: tr.clear,
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _ov.clear();
                                _text.clear();
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: FilledButton.tonalIcon(
                      onPressed: _listening ? null : _listen,
                      style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                      icon: const Icon(Icons.mic),
                      label: Text(hasText ? tr.speakAgain : tr.talk),
                    ),
                  ),
                  if (!hasText) ...[
                    const SizedBox(height: 6),
                    Text(tr.voiceNote, textAlign: TextAlign.center, style: TextStyle(color: p.textMuted, fontSize: 12, height: 1.4)),
                    const SizedBox(height: 14),
                    Text(tr.examples, style: TextStyle(color: p.textMuted, fontSize: 13)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in tr.captureExamples)
                        ActionChip(label: Text(e), onPressed: () => _text.text = e),
                    ]),
                  ],
                  if (!hasText && widget.initialStart != null) ...[
                    const SizedBox(height: 10),
                    _prefillBanner(p),
                  ],
                  if (hasText && _free != null) ...[
                    const SizedBox(height: 14),
                    _freeCard(_free!, p),
                  ] else if (hasText && tpl != null) ...[
                    const SizedBox(height: 14),
                    _templateCard(tpl, p),
                  ] else if (hasText && _deadline != null) ...[
                    const SizedBox(height: 14),
                    _deadlineCard(_deadline!, p),
                  ] else if (hasText) ...[
                    if (_waiting != null && d.kind == CaptureKind.task) ...[
                      const SizedBox(height: 14),
                      _waitingBanner(_waiting!, d, p),
                    ],
                    const SizedBox(height: 14),
                    _understoodCard(d, p, cal),
                    ..._notesAndWarnings(d, p),
                  ],
                ],
              ),
            ),
            if (hasText && !special)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                decoration: BoxDecoration(color: p.card, border: Border(top: BorderSide(color: p.cardBorder))),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: blocked ? null : _save,
                        icon: _busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.check),
                        label: Text(saveLabel),
                      ),
                    ),
                    if (isEvent) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: tr.openInCalendarApp,
                        onPressed: _busy ? null : _openInCalendarApp,
                        icon: const Icon(Icons.open_in_new),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  BoxDecoration _cardBox(Palette p) =>
      BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.cardBorder));

  Widget _waitingBanner(WaitingHit w, CaptureDraft d, Palette p) {
    final follow = d.date == null ? '' : ' · ${tr.followUpOn(formatDayRelative(d.date!))}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: p.followUpSoft, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.hourglass_empty, color: p.followUp),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${tr.savedToWaiting}${w.person.isEmpty ? '' : ' · ${tr.waitingOnName(w.person)}'}$follow',
            style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }

  /// «جهّزني للسفر بكرة» → a task with the template's checklist.
  Widget _templateCard(TemplateHit h, Palette p) {
    final app = AppScope.of(context);
    Future<void> use(ChecklistTemplate t) async {
      setState(() => _busy = true);
      await app.useTemplate(t, due: h.date);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text(tr.checklistCreated(t.name))));
    }

    final t = h.template;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardBox(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.checklist, color: p.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(t == null ? tr.pickChecklist : tr.prepareTaskTitle(t.name),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.text)),
          ),
        ]),
        if (h.date != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(formatDayLong(h.date!), style: TextStyle(color: p.textMuted)),
          ),
        const SizedBox(height: 8),
        if (t != null) ...[
          for (final i in t.items.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Icon(Icons.check_box_outline_blank, size: 18, color: p.textMuted),
                const SizedBox(width: 8),
                Expanded(child: Text(i, style: TextStyle(color: p.text))),
              ]),
            ),
          if (t.items.length > 8) Text('+${t.items.length - 8}', style: TextStyle(color: p.textMuted)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : () => use(t),
              icon: const Icon(Icons.check),
              label: Text(tr.createChecklist),
            ),
          ),
        ] else if (app.templates.isEmpty)
          Text(tr.noTemplates, style: TextStyle(color: p.textMuted))
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in app.templates) ActionChip(label: Text(x.name), onPressed: _busy ? null : () => use(x)),
          ]),
      ]),
    );
  }

  /// «جوازي ينتهي 15 مارس 2027» → «لا يفوتك».
  Widget _deadlineCard(DeadlineHit h, Palette p) {
    final app = AppScope.of(context);
    final today = Day.today();
    final left = h.date.differenceInDays(today);
    const days = [30, 7, 1];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardBox(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.event_busy_outlined, color: p.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${tr.dontMissTitle}: ${h.title}',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.text)),
          ),
        ]),
        const SizedBox(height: 6),
        Text('${tr.expiresOn(formatDayLong(h.date))} · ${tr.daysLeftText(left)}', style: TextStyle(color: p.text)),
        const SizedBox(height: 2),
        Text(tr.remindBefore(days.where((x) => x < left || left <= 0).toList()), style: TextStyle(fontSize: 12, color: p.textMuted)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await app.addDeadline(Deadline(title: h.title, expiresOn: h.date));
                    if (!mounted) return;
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.of(context).pop();
                    messenger.showSnackBar(SnackBar(content: Text(tr.deadlineSaved)));
                  },
            icon: const Icon(Icons.check),
            label: Text(tr.saveToDontMiss),
          ),
        ),
      ]),
    );
  }

  Widget _prefillBanner(Palette p) {
    final day = widget.initialDate ?? Day.today();
    final when = '${formatDayRelative(day)} · ${formatMinutes(widget.initialStart!)}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: p.successSoft, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.event_available, color: p.success),
        const SizedBox(width: 10),
        Expanded(child: Text(tr.slotPrefill(when), style: TextStyle(color: p.text, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  /// Answers a free-time question from the phone calendar.
  Widget _freeCard(FreeQuery q, Palette p) {
    final app = AppScope.of(context);
    final now = AppClock.now();
    final today = Day.fromDateTime(now);
    if (!app.calendarReady) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.cardBorder)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.freeQueryNeedsCalendar, style: TextStyle(color: p.text)),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => app.requestCalendarAccess(), child: Text(tr.connect)),
        ]),
      );
    }
    final range = DayRange(q.from, q.from.addDays(q.days - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) app.ensureEvents(range);
    });
    final slots = findFreeSlots(q, app.phoneEvents,
        now: now,
        availStart: app.settings.availStart,
        availEnd: app.settings.availEnd,
        routineFor: app.routineFor);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.cardBorder)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.search, color: p.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr.freeQueryTitle(q.minMinutes),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.text)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(slots.isEmpty ? tr.noFreeSlots : tr.freeQueryHint, style: TextStyle(fontSize: 12, color: p.textMuted)),
        const SizedBox(height: 6),
        for (final s in slots)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.add_circle_outline, color: p.success),
            title: Text('${formatDayRelative(s.day, today: today)} · ${formatMinutes(s.start)} – ${formatMinutes(s.end % 1440)}'),
            subtitle: Text(tr.durationText(s.length)),
            onTap: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
              builder: (_) => QuickCaptureScreen(
                initialDate: s.day,
                initialStart: s.start,
                initialDuration: q.minMinutes,
              ),
            )),
          ),
      ]),
    );
  }

  String _durationText(int m) {
    if (m % 60 == 0) return tr.hoursN(m ~/ 60);
    if (m > 60) return tr.hoursMinutes(m ~/ 60, m % 60);
    return tr.minutesN(m);
  }

  Widget _understoodCard(CaptureDraft d, Palette p, PhoneCalendar? cal) {
    final isEvent = d.kind == CaptureKind.event;
    final timeText = d.startMin == null
        ? (isEvent ? tr.allDay : tr.noTime)
        : (isEvent && d.durationMin != null
            ? '${formatMinutes(d.startMin!)} – ${formatMinutes((d.startMin! + d.durationMin!) % 1440)}'
            : formatMinutes(d.startMin!));
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.auto_awesome, size: 18, color: p.accent),
            const SizedBox(width: 6),
            Text(tr.understood, style: TextStyle(fontWeight: FontWeight.w700, color: p.accent)),
          ]),
          const SizedBox(height: 10),
          SegmentedButton<CaptureKind>(
            segments: [
              ButtonSegment(value: CaptureKind.event, label: Text(tr.kindAppointment), icon: const Icon(Icons.event)),
              ButtonSegment(value: CaptureKind.task, label: Text(tr.kindTask), icon: const Icon(Icons.task_alt)),
              ButtonSegment(
                  value: CaptureKind.reminder, label: Text(tr.kindReminder), icon: const Icon(Icons.notifications_active_outlined)),
            ],
            selected: {d.kind},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _set('kind', s.first),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _titleCtrl,
            onChanged: (v) => _set('title', v),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            decoration: InputDecoration(labelText: tr.taskTitle, isDense: true, border: const OutlineInputBorder()),
          ),
          if (d.kind == CaptureKind.reminder) ..._reminderFields(d, p) else ...[
          FormRow(
            icon: Icons.event_outlined,
            label: tr.date,
            value: d.date == null ? null : formatDayLong(d.date!),
            onTap: () async {
              final x = await pickDay(context, initial: d.date ?? Day.today());
              if (x != null) _set('date', x);
            },
            onClear: isEvent ? null : () => _set('date', null),
          ),
          if (d.altDate != null)
            _altChip(p, tr.didYouMean(formatDayLong(d.altDate!)), () => _set('date', d.altDate)),
          FormRow(
            icon: Icons.schedule,
            label: tr.time,
            value: timeText,
            onTap: () async {
              final x = await pickMinutes(context, initial: d.startMin);
              if (x != null) _set('start', x);
            },
            onClear: d.startMin == null ? null : () => _set('start', null),
          ),
          if (d.altStartMin != null)
            _altChip(p, tr.didYouMean(formatMinutes(d.altStartMin!)), () => _set('start', d.altStartMin)),
          if (isEvent && d.startMin != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
              child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(tr.duration, style: TextStyle(color: p.textMuted, fontSize: 13)),
                for (final m in {30, 60, 90, 120, if (d.durationMin != null) d.durationMin!})
                  ChoiceChip(
                    label: Text(_durationText(m)),
                    selected: d.durationMin == m,
                    onSelected: (_) => _set('duration', m),
                  ),
              ]),
            ),
          if (isEvent || d.recurrence != null)
            FormRow(
              icon: Icons.repeat,
              label: tr.repeat,
              value: d.recurrence == null ? tr.noRepeat : tr.recurrenceText(d.recurrence!),
              onTap: () async {
                final r = await showRecurrenceSheet(context, d.recurrence, d.date ?? Day.today());
                if (r != null) _set('rec', r.spec);
              },
              onClear: d.recurrence == null ? null : () => _set('rec', null),
            ),
          if (isEvent) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4, right: 4, left: 4),
              child: TextField(
                controller: _locationCtrl,
                onChanged: (v) => _set('location', v),
                decoration: InputDecoration(
                  labelText: tr.locationOptional,
                  isDense: true,
                  prefixIcon: const Icon(Icons.place_outlined),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            FormRow(
              icon: Icons.calendar_month_outlined,
              label: tr.saveInCalendar,
              value: cal?.name ?? tr.chooseCalendar,
              onTap: _pickCalendar,
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                ChoiceChip(
                  label: Text(tr.noCategory),
                  selected: _categoryId == null,
                  onSelected: (_) => setState(() => _categoryId = null),
                ),
                for (final c in AppScope.of(context).taskCategories)
                  ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: Color(c.color), radius: 6),
                    label: Text(tr.categoryName(c)),
                    selected: _categoryId == c.id,
                    onSelected: (_) => setState(() => _categoryId = c.id),
                  ),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _reminderFields(CaptureDraft d, Palette p) {
    final slots = <int>[for (var m = d.startMin!; m <= d.windowEndMin!; m += d.intervalMin!) m];
    return [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, top: 10, bottom: 4),
        child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(tr.remindEvery, style: TextStyle(color: p.textMuted, fontSize: 13)),
          for (final m in {15, 30, 60, 120, 180, d.intervalMin!})
            ChoiceChip(
              label: Text(tr.everyInterval(m)),
              selected: d.intervalMin == m,
              onSelected: (_) => _set('interval', m),
            ),
        ]),
      ),
      FormRow(
        icon: Icons.wb_sunny_outlined,
        label: tr.fromTime,
        value: formatMinutes(d.startMin!),
        onTap: () async {
          final x = await pickMinutes(context, initial: d.startMin);
          if (x != null) _set('start', x);
        },
      ),
      FormRow(
        icon: Icons.nightlight_outlined,
        label: tr.toTime,
        value: formatMinutes(d.windowEndMin!),
        onTap: () async {
          final x = await pickMinutes(context, initial: d.windowEndMin);
          if (x != null) _set('wend', x);
        },
      ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, top: 2, bottom: 6),
        child: Text(
          '${d.recurrence == null ? tr.everyDay : tr.recurrenceText(d.recurrence!)} · ${tr.timesPerDay(slots.length)}',
          style: TextStyle(color: p.textMuted, fontSize: 13),
        ),
      ),
    ];
  }

  Widget _altChip(Palette p, String text, VoidCallback onTap) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 44, bottom: 6),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ActionChip(
            avatar: Icon(Icons.swap_horiz, size: 18, color: p.warning),
            label: Text(text),
            onPressed: onTap,
          ),
        ),
      );

  List<Widget> _notesAndWarnings(CaptureDraft d, Palette p) {
    final out = <Widget>[];
    Widget note(IconData icon, String text, Color c) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: c),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: p.text, height: 1.4))),
          ]),
        );
    final notes = d.notes.where((n) => n != CaptureNote.ampmGuess && n != CaptureNote.dayMonthGuess).toList();
    if (notes.isNotEmpty) {
      out.add(const SizedBox(height: 6));
      for (final n in notes) {
        final warn = n == CaptureNote.pastDate || n == CaptureNote.taskCannotRepeat || n == CaptureNote.skipsSomeDates;
        out.add(note(warn ? Icons.info_outline : Icons.lightbulb_outline, tr.captureNote(n), warn ? p.warning : p.textMuted));
      }
    }
    if (d.unparsed.isNotEmpty) {
      out.add(Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 4),
        decoration: BoxDecoration(color: p.warningSoft, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.notUnderstood, style: TextStyle(color: p.warning, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          for (final u in d.unparsed) Text('«$u»', style: TextStyle(color: p.text, fontSize: 14)),
          const SizedBox(height: 4),
          Text(tr.notUnderstoodHelp, style: TextStyle(color: p.textMuted, fontSize: 12, height: 1.4)),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _unparsedAck,
            onChanged: (v) => setState(() => _unparsedAck = v ?? false),
            title: Text(tr.saveWithoutIt, style: const TextStyle(fontSize: 14)),
          ),
        ]),
      ));
    }
    if (_checkFailed) {
      out.add(Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 4),
        decoration: BoxDecoration(color: p.warningSoft, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.conflictCheckFailed, style: TextStyle(color: p.text, fontSize: 14)),
          TextButton(
            onPressed: () => setState(() {
              _conflictAck = true;
              _checkFailed = false;
            }),
            child: Text(tr.continueWithoutCheck),
          ),
        ]),
      ));
    }
    final ch = _check;
    if (ch != null && !ch.clear) {
      final app = AppScope.read(context);
      String line(PhoneEvent e) {
        final day = formatDayShort(e.startDay);
        final when = e.allDay ? day : '$day · ${formatTimeOf(DateTime.fromMillisecondsSinceEpoch(e.begin))}';
        final calName = app.calendarById(e.calendarId)?.name ?? '';
        return '${isolate(e.title.isEmpty ? tr.untitled : e.title)} — $when${calName.isEmpty ? '' : ' · $calName'}';
      }

      out.add(Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: p.dangerSoft, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ch.duplicates.isNotEmpty) ...[
            Text(tr.looksDuplicate, style: TextStyle(color: p.danger, fontWeight: FontWeight.w700)),
            for (final e in ch.duplicates.take(5)) Text('• ${line(e)}', style: TextStyle(color: p.text, fontSize: 13)),
            const SizedBox(height: 6),
          ],
          if (ch.conflicts.isNotEmpty) ...[
            Text(tr.conflictsWith(ch.conflicts.length), style: TextStyle(color: p.danger, fontWeight: FontWeight.w700)),
            for (final e in ch.conflicts.take(5)) Text('• ${line(e)}', style: TextStyle(color: p.text, fontSize: 13)),
          ],
          const SizedBox(height: 6),
          Text(tr.conflictHelp, style: TextStyle(color: p.textMuted, fontSize: 12)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => setState(() => _conflictAck = true),
              child: Text(tr.iUnderstand),
            ),
          ),
        ]),
      ));
    }
    final o = _lastOutcome;
    if (o == CreateOutcome.failed || o == CreateOutcome.unknown) {
      out.add(Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: p.dangerSoft, borderRadius: BorderRadius.circular(12)),
        child: Text(o == CreateOutcome.failed ? tr.eventNotSaved : tr.eventOutcomeUnknown,
            style: TextStyle(color: p.text, fontSize: 14, height: 1.4)),
      ));
    }
    return out;
  }
}

/// Opens the quick capture screen.
Future<void> openQuickCapture(
  BuildContext context, {
  Day? date,
  String text = '',
  bool listen = false,
  int? start,
  int? duration,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => QuickCaptureScreen(
        initialDate: date,
        initialText: text,
        autoListen: listen,
        initialStart: start,
        initialDuration: duration,
      ),
    ),
  );
}
