import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../calendar/calendar_service.dart';
import '../calendar/calendar_sync.dart';
import '../calendar/phone_calendar.dart';
import '../core/day.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../data/backup_service.dart';
import '../data/database.dart';
import '../data/demo_data.dart';
import '../data/extras_repo.dart';
import '../data/habit_repo.dart';
import '../data/interval_reminder_repo.dart';
import '../data/personal_data.dart';
import '../data/settings_repo.dart';
import '../data/task_repo.dart';
import '../domain/habit_logic.dart';
import '../domain/habit_models.dart';
import '../domain/task_models.dart';
import '../notifications/reminder_planner.dart';
import '../platform/native_bridge.dart';
import 'snapshot.dart';

/// Central app controller. UI widgets listen to it; all writes go through it
/// so reminders and derived state stay consistent.
class AppState extends ChangeNotifier {
  final AppDatabase db;
  final NativeBridge native;
  late final SettingsRepo settingsRepo = SettingsRepo(db.main);
  late final TaskRepo taskRepo = TaskRepo(db.main);
  late final HabitRepo habitRepo = HabitRepo(db.main);
  late final IntervalReminderRepo intervalRepo = IntervalReminderRepo(db.main);
  late final ExtrasRepo extrasRepo = ExtrasRepo(db.main);
  late final BackupService backup = BackupService(db);
  late final CalendarService calendarService = CalendarService(native, db.main);

  AppSettings settings = AppSettings();
  List<TaskCategory> taskCategories = [];
  List<TaskItem> tasks = [];
  List<HabitWithData> habits = [];
  List<IntervalReminder> intervalReminders = [];
  List<Deadline> deadlines = [];
  List<ChecklistTemplate> templates = [];
  bool loaded = false;

  // Phone calendar (read only, except creating new events).
  PermState calRead = PermState.unavailable;
  PermState calWrite = PermState.unavailable;
  List<PhoneCalendar> calendars = [];
  List<PhoneEvent> phoneEvents = [];
  DayRange? _eventsRange;
  bool eventsLoadFailed = false;

  /// Adds the built-in habits and schedule on first run (off in some tests).
  final bool seedPersonalData;

  AppState(this.db, this.native, {this.seedPersonalData = true});

  Day get today => Day.today();

  Future<void> init({bool resume = true}) async {
    settings = await settingsRepo.load();
    S.setLanguage(settings.language);
    if (settings.firstLaunchAt == 0) {
      settings.firstLaunchAt = AppClock.now().millisecondsSinceEpoch;
      await settingsRepo.save(settings);
    }
    await taskRepo.seedCategoriesIfEmpty();
    if (!settings.templatesSeeded) {
      await extrasRepo.seedTemplatesIfEmpty(settings.language != 'en');
      settings.templatesSeeded = true;
      await settingsRepo.save(settings);
    }
    if (seedPersonalData && !settings.personalSeeded) {
      await PersonalData.apply(
          habits: habitRepo, settings: settings, today: Day.today(), arabic: settings.language != 'en');
      settings.personalSeeded = true;
      await settingsRepo.save(settings);
    }
    await taskRepo.purgeDeleted();
    await reloadAll();
    await refreshCalendars();
    if (calRead == PermState.granted) await calendarService.resolvePending();
    loaded = true;
    notifyListeners();
    _calChanges ??= native.calendarChanges.listen((_) => _onCalendarChanged());
    if (resume) unawaited(onResumed());
  }

  Future<void> reloadAll() async {
    taskCategories = await taskRepo.categories();
    tasks = await taskRepo.allTasks();
    habits = await habitRepo.all();
    intervalReminders = await intervalRepo.all();
    deadlines = await extrasRepo.deadlines();
    templates = await extrasRepo.templates();
    notifyListeners();
  }

  /// Called on app start and whenever the app returns to the foreground.
  Future<void> onResumed() async {
    await refreshCalendars();
    await reloadEvents();
    if (syncCalendar != null) unawaited(native.requestCalendarRefresh(settings.syncCalendarId));
    await syncWithCalendar();
    await syncReminders();
    notifyListeners();
  }

  // ---------------------------------------------------------------- two-way calendar sync

  StreamSubscription<void>? _calChanges;
  Timer? _calSyncTimer;
  Timer? _calReloadTimer;
  bool _calSyncing = false;
  bool _calSyncAgain = false;

  /// When the last sync finished (ms), and whether it fully worked.
  int lastCalSyncAt = 0;
  bool lastCalSyncOk = true;

  /// The calendar tasks and habits sync with, if chosen, present and writable.
  PhoneCalendar? get syncCalendar {
    if (settings.syncCalendarId == 0) return null;
    final c = calendarById(settings.syncCalendarId);
    return (c != null && c.writable) ? c : null;
  }

  bool get _canSync => syncCalendar != null && calRead == PermState.granted && calWrite == PermState.granted;

  /// Chooses the sync calendar (0 = off). Links to the old one are forgotten;
  /// on the first sync, items with the same name are matched, not duplicated.
  Future<void> setSyncCalendar(int id) async {
    settings.syncCalendarId = id;
    if (settings.defaultCalendarId == id) settings.defaultCalendarId = 0;
    await settingsRepo.save(settings);
    await CalendarSyncEngine.clearLinks(db.main);
    await reloadEvents();
    notifyListeners();
    await syncWithCalendar();
    await pushSnapshot();
  }

  void _onCalendarChanged() {
    _calReloadTimer?.cancel();
    _calReloadTimer = Timer(const Duration(seconds: 2), () async {
      await reloadEvents();
      await syncWithCalendar();
    });
  }

  void _scheduleCalSync() {
    if (!_canSync || _calSyncing) return;
    _calSyncTimer?.cancel();
    _calSyncTimer = Timer(const Duration(seconds: 2), () => syncWithCalendar());
  }

  /// Runs one sync now. Null when sync is off or the calendar can't be read.
  Future<SyncReport?> syncWithCalendar() async {
    if (!_canSync) return null;
    if (_calSyncing) {
      _calSyncAgain = true;
      return null;
    }
    _calSyncing = true;
    _calSyncTimer?.cancel();
    SyncReport? report;
    try {
      report = await CalendarSyncEngine(
        db: db.main,
        tasks: taskRepo,
        habits: habitRepo,
        native: native,
        calendarId: settings.syncCalendarId,
        today: Day.today(),
      ).run();
      lastCalSyncOk = report != null && report.failed == 0;
      if (report != null) lastCalSyncAt = AppClock.now().millisecondsSinceEpoch;
      if (report != null && report.localChanged) {
        tasks = await taskRepo.allTasks();
        habits = await habitRepo.all();
        await syncReminders();
      }
    } catch (_) {
      lastCalSyncOk = false;
    } finally {
      _calSyncing = false;
    }
    notifyListeners();
    if (_calSyncAgain) {
      _calSyncAgain = false;
      _scheduleCalSync();
    }
    return report;
  }

  // ---------------------------------------------------------------- settings

  /// Fixed busy stretches on [d] (working hours), in minutes after midnight.
  List<(int, int)> routineFor(Day d) {
    final w = settings.workOn(d.weekdayIndex);
    return w == null ? const [] : [w];
  }

  Future<void> updateSettings(void Function(AppSettings s) change) async {
    final oldLang = settings.language;
    change(settings);
    await settingsRepo.save(settings);
    if (settings.language != oldLang) S.setLanguage(settings.language);
    await syncReminders();
    notifyListeners();
  }

  // ---------------------------------------------------------------- reminders

  Future<void> syncReminders() async {
    final specs = planReminders(
      tasks: tasks,
      habits: habits,
      taskReminders: settings.taskReminders,
      habitReminders: settings.habitReminders,
      now: AppClock.now(),
      taskBody: (t) => t.dueDate == null ? tr.reminderTaskBody : tr.dueOn(formatDayShort(t.dueDate!)),
      habitBody: (h) => tr.habitReminderBody,
      intervalReminders: intervalReminders,
      intervalBody: (r) => tr.intervalReminderBody(r.intervalMin),
      deadlines: deadlines,
      deadlineBody: (d, n) => tr.deadlineReminderBody(n, formatDayShort(d.expiresOn)),
      briefMorningAt: settings.briefMorning ? settings.briefMorningMin : null,
      briefEveningAt: settings.briefEvening ? settings.briefEveningMin : null,
      briefTitle: tr.tabMyDay,
    );
    await native.syncReminders(specs);
    await pushSnapshot();
    // Every change to tasks/habits ends here: send it to the sync calendar soon.
    _scheduleCalSync();
  }

  /// Keeps the widget and the day summaries in step with the app's data.
  Future<void> pushSnapshot() async {
    await native.pushSnapshot(buildSnapshot(
      language: settings.language,
      calendarIds: calendarReady ? shownCalendars.map((c) => c.id).toList() : const [],
      availStart: settings.availStart,
      availEnd: settings.availEnd,
      work: settings.workMask == 0 ? null : (settings.workMask, settings.workStart, settings.workEnd),
      tasks: tasks,
      habits: habits,
      today: Day.today(),
    ));
  }

  // ---------------------------------------------------------------- «لا يفوتك»

  Future<Deadline> addDeadline(Deadline d) async {
    await extrasRepo.insertDeadline(d);
    deadlines = await extrasRepo.deadlines();
    await syncReminders();
    notifyListeners();
    return d;
  }

  Future<void> saveDeadline(Deadline d) async {
    await extrasRepo.updateDeadline(d);
    deadlines = await extrasRepo.deadlines();
    await syncReminders();
    notifyListeners();
  }

  Future<void> deleteDeadline(int id) async {
    await extrasRepo.deleteDeadline(id);
    deadlines = await extrasRepo.deadlines();
    await syncReminders();
    notifyListeners();
  }

  // ---------------------------------------------------------------- «جهّزني»

  Future<void> saveTemplate(ChecklistTemplate t) async {
    if (t.id == null) {
      await extrasRepo.insertTemplate(t);
    } else {
      await extrasRepo.updateTemplate(t);
    }
    templates = await extrasRepo.templates();
    notifyListeners();
  }

  Future<void> deleteTemplate(int id) async {
    await extrasRepo.deleteTemplate(id);
    templates = await extrasRepo.templates();
    notifyListeners();
  }

  /// Creates a task whose subtasks are the template's items.
  Future<TaskItem> useTemplate(ChecklistTemplate t, {Day? due}) async {
    final now = AppClock.now().millisecondsSinceEpoch;
    return addTask(TaskItem(
      title: tr.prepareTaskTitle(t.name),
      dueDate: due,
      subtasks: [for (var i = 0; i < t.items.length; i++) Subtask(taskId: 0, title: t.items[i], sortOrder: i)],
      createdAt: now,
      updatedAt: now,
    ));
  }

  // ---------------------------------------------------------------- «بانتظار»

  /// "تابعت": notes the follow-up and asks again in a few days.
  Future<void> followedUp(TaskItem t, {int days = 3}) async {
    final before = t.copy();
    final edited = t.copy()..followUpDate = Day.today().addDays(days);
    if (edited.status == TaskStatus.notStarted) edited.status = TaskStatus.waiting;
    await taskRepo.updateTask(edited, before);
    await taskRepo.addUpdate(t.id!, tr.followedUpNote);
    tasks = await taskRepo.allTasks();
    await syncReminders();
    notifyListeners();
  }

  // ---------------------------------------------------------------- repeating reminders

  Future<IntervalReminder> addIntervalReminder(IntervalReminder r) async {
    await intervalRepo.insert(r);
    intervalReminders = await intervalRepo.all();
    await syncReminders();
    notifyListeners();
    return r;
  }

  Future<void> setIntervalReminderEnabled(int id, bool enabled) async {
    await intervalRepo.setEnabled(id, enabled);
    intervalReminders = await intervalRepo.all();
    await syncReminders();
    notifyListeners();
  }

  Future<void> deleteIntervalReminder(int id) async {
    await intervalRepo.delete(id);
    intervalReminders = await intervalRepo.all();
    await syncReminders();
    notifyListeners();
  }

  // ---------------------------------------------------------------- phone calendar

  bool get calendarReady => calRead == PermState.granted;

  /// Calendars shown in Tarteeb: the person's choice, or the phone's visible ones.
  List<PhoneCalendar> get shownCalendars {
    // The sync calendar holds tasks and habits, shown as such, not as appointments.
    final sync = settings.syncCalendarId;
    final ids = settings.shownCalendarIds;
    if (ids == null) return calendars.where((c) => c.visible && c.id != sync).toList();
    return calendars.where((c) => ids.contains(c.id) && c.id != sync).toList();
  }

  List<PhoneCalendar> get writableCalendars =>
      calendars.where((c) => c.writable && c.id != settings.syncCalendarId).toList();

  PhoneCalendar? calendarById(int id) {
    for (final c in calendars) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The destination for new appointments, only if the person chose one and
  /// it still exists and is writable.
  PhoneCalendar? get defaultCalendar {
    final c = calendarById(settings.defaultCalendarId);
    return (c != null && c.writable && c.id != settings.syncCalendarId) ? c : null;
  }

  Future<void> refreshCalendars() async {
    final (r, w) = await native.calendarPermission();
    calRead = r;
    calWrite = w;
    if (r == PermState.granted) {
      final l = await native.listCalendars();
      calendars = l == null ? calendars : l.map(PhoneCalendar.fromMap).toList();
    } else {
      calendars = [];
      phoneEvents = [];
      _eventsRange = null;
    }
    notifyListeners();
    unawaited(pushSnapshot());
  }

  Future<bool> requestCalendarAccess() async {
    final (r, w) = await native.requestCalendarPermission();
    calRead = r;
    calWrite = w;
    await refreshCalendars();
    await reloadEvents();
    return r == PermState.granted;
  }

  Future<void> setShownCalendars(Set<int>? ids) async {
    settings.shownCalendarIds = ids;
    await settingsRepo.save(settings);
    await reloadEvents();
    await pushSnapshot();
  }

  Future<void> setDefaultCalendar(int id) async {
    settings.defaultCalendarId = id;
    await settingsRepo.save(settings);
    notifyListeners();
  }

  /// Loads events covering [range] (cached; widened to avoid reloads).
  Future<void> ensureEvents(DayRange range) async {
    final have = _eventsRange;
    if (have != null && !range.start.isBefore(have.start) && !range.end.isAfter(have.end)) return;
    var want = DayRange(range.start.addDays(-7), range.end.addDays(42));
    // Several screens may ask for different ranges (e.g. «يومي» under an open
    // month view). Grow the cached range instead of replacing it, so they do
    // not keep reloading each other's range.
    if (have != null) {
      final s = have.start.isBefore(want.start) ? have.start : want.start;
      final e = have.end.isAfter(want.end) ? have.end : want.end;
      if (e.differenceInDays(s) <= 400) want = DayRange(s, e);
    }
    await _loadEvents(want);
  }

  Future<void> reloadEvents() async {
    final r = _eventsRange ?? DayRange(Day.today().addDays(-7), Day.today().addDays(42));
    await _loadEvents(r);
  }

  Future<void> _loadEvents(DayRange r) async {
    if (!calendarReady) {
      phoneEvents = [];
      _eventsRange = null;
      notifyListeners();
      return;
    }
    final ids = shownCalendars.map((c) => c.id).toList();
    final from = r.start.addDays(-1).startLocal.millisecondsSinceEpoch;
    final to = r.end.addDays(1).endLocalExclusive.millisecondsSinceEpoch;
    final l = await native.queryInstances(from, to, ids);
    if (l == null) {
      // Keep what we had; remember the range so a failing read is not retried in a loop.
      eventsLoadFailed = true;
      _eventsRange = r;
    } else {
      eventsLoadFailed = false;
      phoneEvents = l.map(PhoneEvent.fromMap).toList();
      _eventsRange = r;
    }
    notifyListeners();
  }

  /// Fresh read of busy events for conflict checks (not cached).
  Future<List<PhoneEvent>?> eventsBetween(int from, int to, {int? alsoCalendar}) async {
    final ids = {...shownCalendars.map((c) => c.id), if (alsoCalendar != null) alsoCalendar}.toList();
    final l = await native.queryInstances(from, to, ids);
    return l?.map(PhoneEvent.fromMap).toList();
  }

  Future<CreateResult> createEvent(NewEventPlan plan, String opId) async {
    final r = await calendarService.create(plan, opId);
    await reloadEvents();
    return r;
  }

  // ---------------------------------------------------------------- tasks

  TaskCategory? categoryById(int? id) {
    if (id == null) return null;
    for (final c in taskCategories) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<TaskItem> addTask(TaskItem t) async {
    await taskRepo.insertTask(t);
    tasks = await taskRepo.allTasks();
    await syncReminders();
    notifyListeners();
    return t;
  }

  Future<void> saveTask(TaskItem edited, TaskItem before) async {
    await taskRepo.updateTask(edited, before);
    tasks = await taskRepo.allTasks();
    await syncReminders();
    notifyListeners();
  }

  Future<void> setTaskCompleted(TaskItem t, bool done, {bool completeSubtasks = false}) async {
    await taskRepo.setCompleted(t, done, completeSubtasks: completeSubtasks);
    tasks = await taskRepo.allTasks();
    await syncReminders();
    notifyListeners();
  }

  Future<void> setSubtaskDone(TaskItem t, Subtask st, bool done) async {
    await taskRepo.setSubtaskDone(t, st, done);
    tasks = await taskRepo.allTasks();
    notifyListeners();
  }

  Future<void> addSubtask(TaskItem t, String title) async {
    await taskRepo.addSubtask(t, title);
    tasks = await taskRepo.allTasks();
    notifyListeners();
  }

  Future<void> reorderSubtasks(TaskItem t, List<Subtask> ordered) async {
    await taskRepo.reorderSubtasks(ordered);
    tasks = await taskRepo.allTasks();
    notifyListeners();
  }

  Future<void> reorderTasks(List<int> ids) async {
    await taskRepo.reorderTasks(ids);
    tasks = await taskRepo.allTasks();
    notifyListeners();
  }

  /// Soft delete; [undoDeleteTask] restores it. Purged on next start.
  Future<void> deleteTask(TaskItem t) async {
    await taskRepo.softDelete(t.id!);
    tasks = await taskRepo.allTasks();
    await syncReminders();
    notifyListeners();
  }

  Future<void> undoDeleteTask(int id) async {
    await taskRepo.restore(id);
    tasks = await taskRepo.allTasks();
    await syncReminders();
    notifyListeners();
  }

  Future<void> addTaskUpdate(int taskId, String body) async {
    await taskRepo.addUpdate(taskId, body);
    tasks = await taskRepo.allTasks();
    notifyListeners();
  }

  TaskItem? taskById(int id) {
    for (final t in tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> addTaskCategory(String name, int color) async {
    await taskRepo.insertCategory(TaskCategory(name: name, color: color, sortOrder: 0));
    taskCategories = await taskRepo.categories();
    notifyListeners();
  }

  Future<void> updateTaskCategory(TaskCategory c) async {
    await taskRepo.updateCategory(c);
    taskCategories = await taskRepo.categories();
    notifyListeners();
  }

  Future<void> deleteTaskCategory(int id) async {
    await taskRepo.deleteCategory(id);
    taskCategories = await taskRepo.categories();
    tasks = await taskRepo.allTasks();
    notifyListeners();
  }

  Future<void> reorderTaskCategories(List<int> ids) async {
    await taskRepo.reorderCategories(ids);
    taskCategories = await taskRepo.categories();
    notifyListeners();
  }

  // ---------------------------------------------------------------- habits

  Future<void> addHabit(Habit h, int mask) async {
    await habitRepo.insert(h, mask);
    habits = await habitRepo.all();
    await syncReminders();
    notifyListeners();
  }

  Future<void> saveHabit(Habit h, int mask) async {
    await habitRepo.update(h, mask, today: today);
    habits = await habitRepo.all();
    await syncReminders();
    notifyListeners();
  }

  Future<void> deleteHabit(int id) async {
    await habitRepo.delete(id);
    habits = await habitRepo.all();
    await syncReminders();
    notifyListeners();
  }

  Future<void> setHabitArchived(int id, bool archived) async {
    await habitRepo.setArchived(id, archived);
    habits = await habitRepo.all();
    await syncReminders();
    notifyListeners();
  }

  HabitWithData? habitById(int id) {
    for (final h in habits) {
      if (h.habit.id == id) return h;
    }
    return null;
  }

  /// Toggles completion for [day]. Returns an error when completing is not allowed.
  Future<CompletionError?> toggleHabitDay(HabitWithData h, Day day) async {
    if (h.completions.contains(day)) {
      await habitRepo.removeCompletion(h.habit.id!, day);
    } else {
      final err = validateCompletion(h, day, today);
      if (err != null) return err;
      await habitRepo.addCompletion(h.habit.id!, day);
    }
    habits = await habitRepo.all();
    await syncReminders();
    notifyListeners();
    return null;
  }

  // ---------------------------------------------------------------- demo

  Future<void> insertDemoData() async {
    if (settings.demoInserted) return;
    final base = Day.fromDateTime(DateTime.fromMillisecondsSinceEpoch(settings.firstLaunchAt));
    await DemoData.insert(tasks: taskRepo, habits: habitRepo, base: base, arabic: settings.language == 'ar');
    settings.demoInserted = true;
    await settingsRepo.save(settings);
    await reloadAll();
    await syncReminders();
  }

  Future<void> removeDemoData() async {
    await DemoData.remove(tasks: taskRepo, habits: habitRepo);
    await reloadAll();
    await syncReminders();
  }

  bool get hasDemoData => tasks.any((t) => t.isDemo) || habits.any((h) => h.habit.isDemo);

  // ---------------------------------------------------------------- backup

  Future<Uint8List> buildBackup() async {
    final core = await backup.exportCore();
    return Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(core)));
  }

  Future<void> restore(CoreBackup core) async {
    await backup.restoreCore(core);
    // Ids may now mean other items: re-match with the calendar by name.
    await CalendarSyncEngine.clearLinks(db.main);
    await reloadAll();
    await syncReminders();
  }
}
