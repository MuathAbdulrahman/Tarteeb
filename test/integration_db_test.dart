// Integration tests against real SQLite (sqflite_common_ffi on the host).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tarteeb/calendar/calendar_service.dart';
import 'package:tarteeb/calendar/phone_calendar.dart';
import 'package:tarteeb/capture/capture_parser.dart';
import 'package:tarteeb/capture/recurrence.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/data/backup_service.dart';
import 'package:tarteeb/data/database.dart';
import 'package:tarteeb/data/extras_repo.dart';
import 'package:tarteeb/data/interval_reminder_repo.dart';
import 'package:tarteeb/data/personal_data.dart';
import 'package:tarteeb/domain/habit_logic.dart';
import 'package:tarteeb/domain/habit_models.dart';
import 'package:tarteeb/domain/task_models.dart';
import 'package:tarteeb/platform/native_bridge.dart';
import 'package:tarteeb/state/app_state.dart';

import 'fakes.dart';

late Directory tmp;

Future<AppState> openApp(FakeNativeBridge native, {bool personal = false}) async {
  final db = await AppDatabase.open(factory: databaseFactoryFfi, directory: tmp.path);
  final app = AppState(db, native, seedPersonalData: personal);
  await app.init(resume: false);
  return app;
}

int ms(int y, int m, int d, [int h = 12, int mi = 0]) => DateTime(y, m, d, h, mi).millisecondsSinceEpoch;

void main() {
  sqfliteFfiInit();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tarteeb_test');
    AppClock.now = () => DateTime(2024, 10, 12, 10, 0);
  });

  tearDown(() async {
    AppClock.now = DateTime.now;
    await tmp.delete(recursive: true);
  });

  test('tasks, subtasks and completion persist across restart', () async {
    final native = FakeNativeBridge();
    var app = await openApp(native);
    expect(app.taskCategories.length, 3); // Work, Personal, Wishlist

    final t = await app.addTask(TaskItem(
      title: 'Prepare report',
      dueDate: const Day(2024, 10, 15),
      followUpDate: const Day(2024, 10, 13),
      reminderAt: ms(2024, 10, 14, 9),
      createdAt: 0,
      updatedAt: 0,
      subtasks: [
        Subtask(taskId: 0, title: 'collect data', sortOrder: 0),
        Subtask(taskId: 0, title: 'write summary', sortOrder: 1),
      ],
    ));
    expect(native.reminders.where((r) => r.brief.isEmpty).length, 1);
    expect(native.reminders.where((r) => r.brief.isNotEmpty).length, 2, reason: 'morning and evening summaries');

    final loaded = app.taskById(t.id!)!;
    await app.setSubtaskDone(loaded, loaded.subtasks.first, true);
    await app.setTaskCompleted(app.taskById(t.id!)!, true, completeSubtasks: true);
    expect(native.reminders.where((r) => r.brief.isEmpty), isEmpty, reason: 'completing cancels the reminder');
    await app.addTaskUpdate(t.id!, 'Sent to manager');
    await app.addTaskUpdate(t.id!, 'Manager replied');
    await app.db.close();

    app = await openApp(native);
    final again = app.taskById(t.id!)!;
    expect(again.isCompleted, isTrue);
    expect(again.subtasks.every((s) => s.done), isTrue);
    expect(again.followUpDate, const Day(2024, 10, 13));
    expect(again.dueDate, const Day(2024, 10, 15));
    final updates = await app.taskRepo.updates(t.id!);
    expect(updates.map((u) => u.body), ['Manager replied', 'Sent to manager']);
    final activity = await app.taskRepo.activity(t.id!);
    expect(activity.any((a) => a.kind == ActivityKind.completed), isTrue);

    // Reopen restores the previous status.
    await app.setTaskCompleted(again, false);
    expect(app.taskById(t.id!)!.status, TaskStatus.notStarted);
    await app.db.close();
  });

  test('soft delete and undo', () async {
    final app = await openApp(FakeNativeBridge());
    final t = await app.addTask(TaskItem(title: 'x', createdAt: 0, updatedAt: 0));
    await app.deleteTask(t);
    expect(app.taskById(t.id!), isNull);
    await app.undoDeleteTask(t.id!);
    expect(app.taskById(t.id!), isNotNull);
    await app.db.close();
  });

  test('habit completion rules and prospective schedule change', () async {
    final app = await openApp(FakeNativeBridge());
    await app.addHabit(
      Habit(name: 'Read', icon: 'book', color: 0, startDate: const Day(2024, 10, 1), createdAt: 0),
      kAllWeekdaysMask,
    );
    var h = app.habits.single;
    expect(await app.toggleHabitDay(h, const Day(2024, 10, 13)), CompletionError.future);
    expect(await app.toggleHabitDay(h, const Day(2024, 10, 10)), isNull);
    expect(await app.toggleHabitDay(app.habits.single, const Day(2024, 10, 11)), isNull);
    h = app.habits.single;
    expect(computeHabitStats(h, const Day(2024, 10, 12)).currentStreak, 2);

    // Change to Sundays only from today: Oct 10/11 history stays valid.
    await app.saveHabit(h.habit, 1);
    h = app.habits.single;
    expect(h.schedules.length, 2);
    expect(isScheduledOn(h, const Day(2024, 10, 10)), isTrue);
    expect(isScheduledOn(h, const Day(2024, 10, 15)), isFalse);
    expect(computeHabitStats(h, const Day(2024, 10, 12)).currentStreak, 2);

    // Undo a day.
    await app.toggleHabitDay(h, const Day(2024, 10, 11));
    expect(app.habits.single.completions, {const Day(2024, 10, 10)});
    await app.db.close();
  });

  test('repeating task: completing adds the next one once; reopening takes it back', () async {
    final native = FakeNativeBridge();
    final app = await openApp(native);
    final due = const Day(2024, 10, 14);
    final remind = DateTime(2024, 10, 14, 8, 30).millisecondsSinceEpoch;
    final t = await app.addTask(TaskItem(
      title: 'سقي الزرع',
      dueDate: due,
      dueMinutes: 9 * 60,
      reminderAt: remind,
      repeat: const RecurrenceSpec(RecurFreq.weekly, weekdayMask: 1 << 1 | 1 << 4), // Mon, Thu
      subtasks: [Subtask(taskId: 0, title: 'الداخل', sortOrder: 0)],
      createdAt: 0,
      updatedAt: 0,
    ));
    await app.setTaskCompleted(app.taskById(t.id!)!, true, completeSubtasks: true);
    final next = app.tasks.where((x) => !x.isCompleted).toList();
    expect(next, hasLength(1));
    expect(next.single.dueDate, const Day(2024, 10, 17));
    expect(next.single.dueMinutes, 9 * 60);
    expect(next.single.reminderAt, DateTime(2024, 10, 17, 8, 30).millisecondsSinceEpoch);
    expect(next.single.subtasks.single.done, isFalse);
    expect(next.single.seriesId, t.id);
    expect(next.single.repeat, isNotNull);

    // Reopen: the untouched next one goes away; complete again: only one is created.
    await app.setTaskCompleted(app.taskById(t.id!)!, false);
    expect(app.tasks.where((x) => x.dueDate == const Day(2024, 10, 17)), isEmpty);
    await app.setTaskCompleted(app.taskById(t.id!)!, true);
    await app.setTaskCompleted(app.taskById(t.id!)!, false);
    await app.setTaskCompleted(app.taskById(t.id!)!, true);
    expect(app.tasks.where((x) => x.dueDate == const Day(2024, 10, 17)), hasLength(1));

    // Persisted across restart; the widget snapshot lists it.
    await app.db.close();
    final again = await openApp(native);
    expect(again.tasks.where((x) => x.dueDate == const Day(2024, 10, 17)).single.repeat!.freq, RecurFreq.weekly);
    expect(native.snapshot, contains('سقي الزرع'));
    await again.db.close();
  });

  test('«جهّزني», «لا يفوتك» and «بانتظار» persist and are backed up', () async {
    final native = FakeNativeBridge();
    final app = await openApp(native);
    expect(app.templates.map((t) => t.name), contains('سفر'), reason: 'starter checklists');
    final t = await app.useTemplate(app.templates.first, due: const Day(2024, 10, 20));
    expect(app.taskById(t.id!)!.subtasks.length, app.templates.first.items.length);
    expect(app.taskById(t.id!)!.title, contains(app.templates.first.name));

    await app.addDeadline(Deadline(title: 'الجواز', expiresOn: const Day(2024, 12, 1)));
    expect(native.reminders.where((r) => r.id > 1000000000 && r.id < 2000000000).length, 3);

    final w = await app.addTask(TaskItem(
        title: 'رد أحمد', status: TaskStatus.waiting, waitingOn: 'أحمد', createdAt: 0, updatedAt: 0));
    await app.followedUp(app.taskById(w.id!)!);
    expect(app.taskById(w.id!)!.followUpDate, Day.today().addDays(3));

    // Deleting every checklist does not bring the starters back on restart.
    for (final x in List.of(app.templates)) {
      await app.deleteTemplate(x.id!);
    }
    final bytes = await app.buildBackup();
    await app.db.close();
    final again = await openApp(native);
    expect(again.templates, isEmpty);
    expect(again.deadlines.single.title, 'الجواز');
    final core = BackupService.parse(utf8.decode(bytes));
    expect(core.count('deadlines'), 1);
    await again.db.close();
  });

  test('built-in habits and schedule are added once and never overwrite the person\'s own', () async {
    final native = FakeNativeBridge();
    // Existing install: the person already has a walking habit with the same
    // name and changed their day hours.
    var app = await openApp(native);
    await app.addHabit(
        Habit(name: kStarterHabits.first.ar, icon: 'run', color: 0xFF000000, startDate: const Day(2024, 1, 1), createdAt: 0),
        kAllWeekdaysMask);
    await app.updateSettings((s) {
      s.availStart = 6 * 60;
      s.availEnd = 21 * 60;
    });
    await app.db.close();

    app = await openApp(native, personal: true);
    final names = app.habits.map((h) => h.habit.name).toList();
    expect(names.where((n) => n == kStarterHabits.first.ar), hasLength(1), reason: 'no duplicate');
    expect(app.habits.firstWhere((h) => h.habit.name == kStarterHabits.first.ar).habit.icon, 'run', reason: 'kept as entered');
    expect(app.habits, hasLength(3));
    final workout = app.habits.firstWhere((h) => h.habit.icon == 'fitness');
    expect(workout.habit.reminderMinutes, 17 * 60 + 20);
    expect(currentMask(workout), 1 | 4 | 8, reason: 'Sunday, Tuesday, Wednesday');
    final bed = app.habits.firstWhere((h) => h.habit.icon == 'phone_off');
    expect(bed.habit.reminderMinutes, 22 * 60 + 30);
    expect(isScheduledOn(bed, Day.today()), isTrue);
    await app.syncReminders();
    expect(native.reminders.where((r) => r.title == workout.habit.name).single.minutes, 17 * 60 + 20);
    // Day hours were changed by the person: kept. Work hours were empty: filled.
    expect((app.settings.availStart, app.settings.availEnd), (6 * 60, 21 * 60));
    expect(app.settings.workMask, 0x1F);
    expect(app.routineFor(const Day(2024, 10, 13)), [(8 * 60, 14 * 60 + 30)], reason: 'Sunday');
    expect(app.routineFor(const Day(2024, 10, 11)), isEmpty, reason: 'Friday');
    expect(native.snapshot, contains('"work"'));

    // Deleted habits do not come back on the next start.
    await app.deleteHabit(workout.habit.id!);
    await app.db.close();
    app = await openApp(native, personal: true);
    expect(app.habits, hasLength(2));
    await app.db.close();
  });

  test('fresh install gets the habits, wake/sleep hours and work hours', () async {
    final native = FakeNativeBridge();
    final app = await openApp(native, personal: true);
    expect(app.habits, hasLength(3));
    expect(app.habits.first.habit.reminderMinutes, 15 * 60 + 50, reason: 'walk at 4:00, reminder 10 min before');
    expect((app.settings.availStart, app.settings.availEnd), (7 * 60, 23 * 60));
    expect(app.settings.briefMorningMin, 7 * 60);
    expect((app.settings.workStart, app.settings.workEnd), (8 * 60, 14 * 60 + 30));
    await app.db.close();
  });

  group('backup', () {
    test('round trip restores tasks, habits and repeating reminders; old finance sections are ignored', () async {
      final native = FakeNativeBridge();
      final app = await openApp(native);
      await app.insertDemoData();
      await app.addIntervalReminder(IntervalReminder(title: 'شرب الموية', intervalMin: 60, startMin: 480, endMin: 1320));
      final taskCount = app.tasks.length;
      final habitCount = app.habits.length;
      expect(taskCount, 5);
      expect(habitCount, 4);

      final bytes = await app.buildBackup();
      final json = utf8.decode(bytes);
      expect(json.contains('fin_txns'), isFalse);
      final core = BackupService.parse(json);
      expect(core.count('interval_reminders'), 1);

      await app.removeDemoData();
      await app.deleteIntervalReminder(app.intervalReminders.single.id!);
      expect(app.tasks, isEmpty);
      await app.restore(core);
      expect(app.tasks.length, taskCount);
      expect(app.habits.length, habitCount);
      expect(app.intervalReminders.single.title, 'شرب الموية');

      // A backup made by an older version with an encrypted finance section
      // still restores its tasks and habits.
      final old = jsonDecode(json) as Map<String, Object?>;
      old['finance'] = {'alg': 'AES-GCM', 'data': 'xxxx'};
      (old['data'] as Map).remove('interval_reminders');
      final oldCore = BackupService.parse(jsonEncode(old));
      expect(oldCore.count('tasks'), taskCount);
      expect(oldCore.count('interval_reminders'), 0);
      await app.db.close();
    });

    test('invalid files are rejected and do not change data', () async {
      final app = await openApp(FakeNativeBridge());
      await app.addTask(TaskItem(title: 'existing', createdAt: 0, updatedAt: 0));
      expect(() => BackupService.parse('not json'), throwsA(isA<BackupException>()));
      expect(() => BackupService.parse('{"format":"other"}'), throwsA(isA<BackupException>()));
      expect(
          () => BackupService.parse(jsonEncode({
                'format': kBackupFormat,
                'version': 99,
                'data': {},
              })),
          throwsA(isA<BackupException>()));
      // Subtask pointing at a missing task.
      final bad = jsonEncode({
        'format': kBackupFormat,
        'version': 1,
        'data': {
          'subtasks': [
            {'id': 1, 'task_id': 42, 'title': 'orphan', 'done': 0, 'sort_order': 0}
          ],
        },
      });
      expect(() => BackupService.parse(bad), throwsA(isA<BackupException>()));
      expect(app.tasks.single.title, 'existing');
      await app.db.close();
    });
  });

  group('phone calendar', () {
    test('never assumes a destination calendar; read-only calendars are not offered', () async {
      final native = FakeNativeBridge();
      final app = await openApp(native);
      expect(app.calendarReady, isTrue);
      expect(app.defaultCalendar, isNull);
      expect(app.writableCalendars.map((c) => c.id), [1]);
      await app.setDefaultCalendar(2); // read-only: ignored as a destination
      expect(app.defaultCalendar, isNull);
      await app.db.close();
    });

    test('creates once, reads back, and shows the new event', () async {
      final native = FakeNativeBridge();
      final app = await openApp(native);
      final d = parseCapture('اجتماع بكرة الساعة 10 صباح لمدة ساعة', now: AppClock.now());
      final plan = planEvent(d, 1);
      final op = CalendarService.newOpId();
      final r = await app.createEvent(plan, op);
      expect(r.outcome, CreateOutcome.saved);
      expect(native.insertCalls, 1);
      // Same operation again: answered from the journal, nothing written.
      final again = await app.createEvent(plan, op);
      expect(again.outcome, CreateOutcome.saved);
      expect(native.insertCalls, 1);
      await app.ensureEvents(DayRange(const Day(2024, 10, 13), const Day(2024, 10, 13)));
      expect(eventsOnDay(app.phoneEvents, const Day(2024, 10, 13)).map((e) => e.title), ['اجتماع']);
      // A second identical appointment is reported as a duplicate before saving.
      final evs = await app.eventsBetween(plan.start - 1, plan.end + 1);
      final check = checkSlots(plan.slots, plan.title, plan.allDay, evs!);
      expect(check.duplicates, isNotEmpty);
      await app.db.close();
    });

    test('a lost answer is resolved by reading the calendar, never by writing again', () async {
      final native = FakeNativeBridge()..insertMode = 'lost';
      final app = await openApp(native);
      final plan = planEvent(parseCapture('موعد بكرة الساعة 4 مساء', now: AppClock.now()), 1);
      final r = await app.createEvent(plan, 'op-lost');
      expect(r.outcome, CreateOutcome.saved);
      expect(native.events.length, 1);

      final native2 = FakeNativeBridge()..insertMode = 'lostNotWritten';
      final app2 = AppState(app.db, native2, seedPersonalData: false);
      await app2.init(resume: false);
      final plan2 = planEvent(parseCapture('موعد ثاني بكرة الساعة 5 مساء', now: AppClock.now()), 1);
      final r2 = await app2.createEvent(plan2, 'op-unknown');
      expect(r2.outcome, CreateOutcome.unknown);
      native2.insertMode = 'ok';
      final r3 = await app2.createEvent(plan2, 'op-unknown'); // the person taps save again
      expect(r3.outcome, CreateOutcome.unknown);
      expect(native2.insertCalls, 1, reason: 'an open outcome is never re-sent');
      expect(native2.events, isEmpty);
      await app.db.close();
    });

    test('a refused write is reported as failed', () async {
      final native = FakeNativeBridge()..insertMode = 'fail';
      final app = await openApp(native);
      final plan = planEvent(parseCapture('موعد بكرة الساعة 4 مساء', now: AppClock.now()), 1);
      expect((await app.createEvent(plan, 'op-f')).outcome, CreateOutcome.failed);
      await app.db.close();
    });

    test('permission denied: no events, tasks still work', () async {
      final native = FakeNativeBridge()..calPerm = (PermState.denied, PermState.denied);
      final app = await openApp(native);
      expect(app.calendarReady, isFalse);
      expect(app.phoneEvents, isEmpty);
      await app.addTask(TaskItem(title: 'still works', createdAt: 0, updatedAt: 0));
      expect(app.tasks.single.title, 'still works');
      await app.db.close();
    });

    test('upgrade from database v1 keeps tasks and adds the journal', () async {
      final native = FakeNativeBridge();
      var app = await openApp(native);
      await app.addTask(TaskItem(title: 'from v1', createdAt: 0, updatedAt: 0));
      await app.db.main.execute('DROP TABLE op_journal');
      await app.db.main.setVersion(1);
      await app.db.close();
      app = await openApp(native);
      expect(app.tasks.single.title, 'from v1');
      final r = await app.createEvent(planEvent(parseCapture('موعد بكرة الساعة 4 مساء', now: AppClock.now()), 1), 'op-v2');
      expect(r.outcome, CreateOutcome.saved);
      await app.db.close();
    });
  });
}
