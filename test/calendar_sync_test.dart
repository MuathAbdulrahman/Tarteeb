// Two-way sync with the chosen calendar, against real SQLite and the in-memory
// calendar of FakeNativeBridge.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tarteeb/calendar/calendar_sync.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/data/database.dart';
import 'package:tarteeb/domain/habit_logic.dart';
import 'package:tarteeb/domain/habit_models.dart';
import 'package:tarteeb/domain/task_models.dart';
import 'package:tarteeb/state/app_state.dart';

import 'fakes.dart';

late Directory tmp;
const syncCal = 3;

Future<AppState> openApp(FakeNativeBridge native) async {
  final db = await AppDatabase.open(factory: databaseFactoryFfi, directory: tmp.path);
  final app = AppState(db, native, seedPersonalData: false);
  await app.init(resume: false);
  return app;
}

FakeNativeBridge withSyncCalendar() => FakeNativeBridge()
  ..calendarsList.add({
    'id': syncCal,
    'name': 'ترتيب',
    'account': 'me@gmail.com',
    'color': 0xFF7E57C2,
    'writable': true,
    'visible': true,
    'primary': false,
  });

Map<String, Object?> eventTitled(FakeNativeBridge n, String title) =>
    n.events.singleWhere((e) => e['calendarId'] == syncCal && e['title'] == title);

void addRemote(FakeNativeBridge n, Map<String, Object?> e) {
  n.events.add({'id': 900 + n.events.length, 'calendarId': syncCal, 'description': '', 'rrule': '', ...e});
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tarteeb_sync');
    AppClock.now = () => DateTime(2026, 12, 16, 10, 0);
  });

  tearDown(() async {
    AppClock.now = DateTime.now;
    await tmp.delete(recursive: true);
  });

  group('mapping', () {
    test('repeat rules', () {
      expect(buildRrule(kAllWeekdaysMask), 'FREQ=DAILY');
      expect(buildRrule(1 | 4 | 8), 'FREQ=WEEKLY;BYDAY=SU,TU,WE');
      expect(parseRrule('FREQ=WEEKLY;WKST=SU;BYDAY=SU,TU,WE', 0), 1 | 4 | 8);
      expect(parseRrule('FREQ=DAILY', 3), kAllWeekdaysMask);
      expect(parseRrule('FREQ=WEEKLY', 2), 1 << 2, reason: 'weekday of the start');
      expect(parseRrule('FREQ=WEEKLY;UNTIL=20271231T000000Z;BYDAY=MO', 0), 1 << 1);
      expect(parseRrule('FREQ=MONTHLY;BYMONTHDAY=1', 0), isNull);
      expect(parseRrule('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO', 0), isNull);
      expect(parseRrule('FREQ=MONTHLY;BYDAY=1MO', 0), isNull);
    });

    test('done mark', () {
      expect(splitDone('✓ اشتري حليب'), ('اشتري حليب', true));
      expect(splitDone('✔️اشتري  حليب '), ('اشتري حليب', true));
      expect(splitDone('اشتري حليب'), ('اشتري حليب', false));
    });

    test('events become tasks or habits; round trip keeps every field', () {
      final allDay = itemFromEvent({
        'title': '✓ تجديد الهوية',
        'start': DateTime.utc(2026, 12, 20).millisecondsSinceEpoch,
        'allDay': true,
        'description': ' مكتب الأحوال ',
        'alarm': 30,
      })!;
      expect((allDay.kind, allDay.title, allDay.done, allDay.date, allDay.minutes, allDay.alarm, allDay.notes),
          ('t', 'تجديد الهوية', true, const Day(2026, 12, 20), null, null, 'مكتب الأحوال'));

      final habit = itemFromEvent({
        'title': 'قراءة',
        'start': DateTime(2026, 12, 1, 21, 0).millisecondsSinceEpoch,
        'allDay': false,
        'rrule': 'FREQ=WEEKLY;BYDAY=MO,TH',
        'alarm': 15,
      })!;
      expect((habit.kind, habit.mask, habit.minutes, habit.alarm), ('h', 2 | 16, 21 * 60, 15));
      final h = Habit(name: 'x', icon: 'check', color: 0, startDate: const Day(2026, 1, 1), createdAt: 0);
      applyToHabit(h, habit);
      expect((h.timeMinutes, h.reminderMinutes, h.startDate), (21 * 60, 20 * 60 + 45, const Day(2026, 12, 1)));

      // Through the event arguments and back.
      for (final i in [allDay, habit]) {
        final ev = i.toEvent(syncCal);
        final back = itemFromEvent({...ev, 'alarm': ev['alarm']})!;
        expect(back.canon, i.canon);
      }
      expect(habit.toEvent(syncCal)['rrule'], 'FREQ=WEEKLY;BYDAY=MO,TH');
      expect(allDay.toEvent(syncCal)['title'], '✓ تجديد الهوية');
    });

    test('unsupported events are ignored', () {
      expect(itemFromEvent({'title': 'راتب', 'start': 0, 'allDay': true, 'rrule': 'FREQ=MONTHLY'}), isNull);
      expect(itemFromEvent({'title': '  ', 'start': 0, 'allDay': true}), isNull);
    });
  });

  test('off until a calendar is chosen; nothing is written anywhere', () async {
    final native = withSyncCalendar();
    final app = await openApp(native);
    await app.addTask(TaskItem(title: 'x', dueDate: const Day(2026, 12, 17), createdAt: 0, updatedAt: 0));
    expect(await app.syncWithCalendar(), isNull);
    expect(native.syncWrites, 0);
    await app.db.close();
  });

  test('two-way: push, import, edits both ways, deletes both ways, idempotent', () async {
    final native = withSyncCalendar();
    // An appointment in another calendar must never be touched.
    native.events.add({
      'id': 1,
      'calendarId': 1,
      'title': 'موعد الأسنان',
      'start': DateTime(2026, 12, 17, 9).millisecondsSinceEpoch,
      'end': DateTime(2026, 12, 17, 10).millisecondsSinceEpoch,
      'allDay': false,
    });
    final app = await openApp(native);

    // Existing items before sync is turned on.
    final task = await app.addTask(TaskItem(
      title: 'إرسال التقرير',
      dueDate: const Day(2026, 12, 17),
      dueMinutes: 11 * 60,
      reminderAt: DateTime(2026, 12, 17, 10, 45).millisecondsSinceEpoch,
      notes: 'للمدير',
      createdAt: 0,
      updatedAt: 0,
    ));
    await app.addTask(TaskItem(title: 'بدون تاريخ', createdAt: 0, updatedAt: 0));
    await app.addHabit(
        Habit(
            name: 'المشي',
            icon: 'walk',
            color: 0,
            startDate: const Day(2026, 12, 16),
            reminderMinutes: 15 * 60 + 50,
            timeMinutes: 16 * 60,
            createdAt: 0),
        kAllWeekdaysMask);

    await app.setSyncCalendar(syncCal);
    expect(app.syncCalendar?.name, 'ترتيب');
    final t = eventTitled(native, 'إرسال التقرير');
    expect(t['start'], DateTime(2026, 12, 17, 11).millisecondsSinceEpoch);
    expect((t['alarm'], t['description'], t['rrule']), (15, 'للمدير', ''));
    final h = eventTitled(native, 'المشي');
    expect((h['rrule'], h['start'], h['alarm']), ('FREQ=DAILY', DateTime(2026, 12, 16, 16).millisecondsSinceEpoch, 10));
    expect(native.events.where((e) => e['calendarId'] == syncCal), hasLength(2), reason: 'undated task is not sent');
    // The sync calendar is not shown as appointments, nor offered for new ones.
    expect(app.shownCalendars.map((c) => c.id), isNot(contains(syncCal)));
    expect(app.writableCalendars.map((c) => c.id), isNot(contains(syncCal)));

    // Nothing changed: nothing written.
    var writes = native.syncWrites;
    var r = (await app.syncWithCalendar())!;
    expect((r.pushed, r.pulled, r.imported), (0, 0, 0));
    expect(native.syncWrites, writes);

    // Added from the chat: a task and a habit.
    addRemote(native, {
      'title': 'اشتري حليب',
      'start': DateTime.utc(2026, 12, 18).millisecondsSinceEpoch,
      'allDay': true,
    });
    addRemote(native, {
      'title': 'تمرين منزلي',
      'start': DateTime(2026, 12, 20, 17, 30).millisecondsSinceEpoch,
      'allDay': false,
      'rrule': 'FREQ=WEEKLY;BYDAY=SU,TU,WE',
      'alarm': 10,
    });
    addRemote(native, {'title': 'الراتب', 'start': 0, 'allDay': true, 'rrule': 'FREQ=MONTHLY'});
    r = (await app.syncWithCalendar())!;
    expect(r.imported, 2);
    final milk = app.tasks.singleWhere((x) => x.title == 'اشتري حليب');
    expect((milk.dueDate, milk.dueMinutes), (const Day(2026, 12, 18), null));
    final workout = app.habits.singleWhere((x) => x.habit.name == 'تمرين منزلي');
    expect(currentMask(workout), 1 | 4 | 8);
    expect((workout.habit.timeMinutes, workout.habit.reminderMinutes), (17 * 60 + 30, 17 * 60 + 20));
    expect(app.habits.where((x) => x.habit.name == 'الراتب'), isEmpty, reason: 'monthly is not a habit');
    expect(native.reminders.where((x) => x.title == 'تمرين منزلي').single.minutes, 17 * 60 + 20);

    // Changed from the chat: marked done and moved.
    eventTitled(native, 'اشتري حليب')
      ..['title'] = '✓ اشتري حليب'
      ..['start'] = DateTime.utc(2026, 12, 19).millisecondsSinceEpoch;
    eventTitled(native, 'تمرين منزلي')['rrule'] = 'FREQ=WEEKLY;BYDAY=SU,TH';
    r = (await app.syncWithCalendar())!;
    expect(r.pulled, 2);
    final milk2 = app.taskById(milk.id!)!;
    expect((milk2.isCompleted, milk2.dueDate), (true, const Day(2026, 12, 19)));
    expect(currentMask(app.habitById(workout.habit.id!)!), 1 | 16);

    // Changed in the app: goes to the calendar.
    await app.saveTask(app.taskById(task.id!)!.copy()..title = 'إرسال التقرير النهائي', app.taskById(task.id!)!);
    await app.setTaskCompleted(app.taskById(task.id!)!, true);
    await app.syncWithCalendar();
    expect(eventTitled(native, '✓ إرسال التقرير النهائي')['start'], DateTime(2026, 12, 17, 11).millisecondsSinceEpoch);

    // Both changed: the app wins.
    eventTitled(native, '✓ إرسال التقرير النهائي')['title'] = 'عنوان من الجوال';
    await app.saveTask(app.taskById(task.id!)!.copy()..notes = 'نسخة التطبيق', app.taskById(task.id!)!);
    await app.syncWithCalendar();
    expect(eventTitled(native, '✓ إرسال التقرير النهائي')['description'], 'نسخة التطبيق');

    // Deleted in the calendar: deleted here. Deleted here: deleted there.
    native.events.remove(eventTitled(native, '✓ اشتري حليب'));
    await app.deleteHabit(app.habits.singleWhere((x) => x.habit.name == 'المشي').habit.id!);
    r = (await app.syncWithCalendar())!;
    expect((r.removedHere, r.removedThere), (1, 1));
    expect(app.taskById(milk.id!), isNull);
    expect(native.events.where((e) => e['title'] == 'المشي'), isEmpty);

    // Idempotent again, and the other calendar is untouched.
    writes = native.syncWrites;
    r = (await app.syncWithCalendar())!;
    expect((r.pushed, r.pulled, r.imported, r.failed), (0, 0, 0, 0));
    expect(native.syncWrites, writes);
    expect(native.events.singleWhere((e) => e['id'] == 1)['title'], 'موعد الأسنان');
    await app.db.close();
  });

  test('after a restore or a new install, items are matched by name, not duplicated', () async {
    final native = withSyncCalendar();
    addRemote(native, {
      'title': 'المشي',
      'start': DateTime(2026, 12, 1, 16).millisecondsSinceEpoch,
      'allDay': false,
      'rrule': 'FREQ=DAILY',
      'alarm': 10,
    });
    final app = await openApp(native);
    await app.addHabit(Habit(name: 'المشي', icon: 'walk', color: 0, startDate: const Day(2026, 12, 16), createdAt: 0),
        kAllWeekdaysMask);
    await app.setSyncCalendar(syncCal);
    expect(app.habits, hasLength(1));
    expect(native.events.where((e) => e['calendarId'] == syncCal), hasLength(1));
    await app.db.close();
  });

  test('stopping sync leaves the calendar as it is', () async {
    final native = withSyncCalendar();
    final app = await openApp(native);
    await app.addTask(TaskItem(title: 'x', dueDate: const Day(2026, 12, 17), createdAt: 0, updatedAt: 0));
    await app.setSyncCalendar(syncCal);
    expect(native.events, hasLength(1));
    await app.setSyncCalendar(0);
    await app.deleteTask(app.tasks.single);
    expect(await app.syncWithCalendar(), isNull);
    expect(native.events, hasLength(1));
    expect(app.shownCalendars.map((c) => c.id), contains(syncCal));
    await app.db.close();
  });
}
