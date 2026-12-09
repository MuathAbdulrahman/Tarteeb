// Opens the real app UI on a real (host) database and walks through every
// screen, so layout errors and missing wiring show up in CI.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/core/strings.dart';
import 'package:tarteeb/data/database.dart';
import 'package:tarteeb/data/interval_reminder_repo.dart';
import 'package:tarteeb/main.dart' show TarteebApp;
import 'package:tarteeb/state/app_state.dart';

import 'fakes.dart';

int at(int h, [int m = 0]) => DateTime(2024, 10, 14, h, m).millisecondsSinceEpoch;

/// Like pumpAndSettle, but bounded (some screens may animate continuously).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  sqfliteFfiInit();

  testWidgets('My Day, add sheet, Tools and every tool screen open without errors', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    AppClock.now = () => DateTime(2024, 10, 14, 9, 20);
    addTearDown(() => AppClock.now = DateTime.now);
    S.setLanguage('ar');

    late AppState app;
    late Directory tmp;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('tarteeb_smoke');
      final native = FakeNativeBridge();
      native.events.addAll([
        {'id': 1, 'calendarId': 1, 'title': 'اجتماع الفريق', 'start': at(9), 'end': at(9, 45), 'allDay': false},
        {'id': 2, 'calendarId': 1, 'title': 'مراجعة', 'start': at(9, 30), 'end': at(10, 30), 'allDay': false},
        {'id': 3, 'calendarId': 1, 'title': 'غداء', 'start': at(13), 'end': at(14), 'allDay': false},
        {
          'id': 4,
          'calendarId': 2,
          'title': 'إجازة',
          'start': DateTime.utc(2024, 10, 14).millisecondsSinceEpoch,
          'end': DateTime.utc(2024, 10, 15).millisecondsSinceEpoch,
          'allDay': true,
        },
      ]);
      final db = await AppDatabase.open(factory: databaseFactoryFfi, directory: tmp.path);
      app = AppState(db, native);
      await app.init(resume: false);
      await app.updateSettings((s) => s.onboardingDone = true);
      await app.insertDemoData();
      await app.addIntervalReminder(IntervalReminder(title: 'شرب الموية', intervalMin: 60, startMin: 480, endMin: 1320));
      await app.ensureEvents(DayRange(const Day(2024, 10, 13), const Day(2024, 10, 22)));
    });

    await tester.pumpWidget(TarteebApp(state: app));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // My Day: now/next, overlaps and a free slot.
    expect(find.text(tr.nowLabel), findsOneWidget);
    expect(find.text(tr.nextLabel), findsOneWidget);
    expect(find.text(tr.conflictTag), findsWidgets);
    expect(find.textContaining('إجازة'), findsOneWidget);
    // Lunch is further down the agenda, after a free slot.
    await tester.scrollUntilVisible(find.textContaining('غداء'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining(tr.freeTime), findsWidgets);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in [tr.tomorrow, tr.thisWeek, tr.today]) {
      await tester.tap(find.text(label).first);
      await tester.pump(const Duration(milliseconds: 300));
    }

    // Middle button opens the add sheet.
    await tester.tap(find.byType(NavigationDestination).at(1));
    await settle(tester);
    expect(find.text(tr.speak), findsOneWidget);
    expect(find.text(tr.write), findsOneWidget);
    await tester.tapAt(const Offset(20, 40));
    await settle(tester);

    // Tools and every screen behind it.
    await tester.tap(find.text(tr.tabTools));
    await settle(tester);
    for (final title in [
      tr.allTasks,
      tr.monthCalendar,
      tr.tabHabits,
      tr.dontMissTitle,
      tr.waitingTitle,
      tr.prepareMe,
      tr.remindersTitle,
      tr.tabSettings,
    ]) {
      await tester.ensureVisible(find.text(title).first);
      await tester.pump();
      await tester.tap(find.text(title).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (title == tr.remindersTitle) expect(find.text('شرب الموية'), findsNWidgets(2)); // repeating + the demo habit's reminder
      await tester.tap(find.byType(BackButton)); // pageBack() looks for the English tooltip
      await settle(tester);
    }

    // Dispose the tree (stops the My Day ticker) before closing the database.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await app.db.close();
      await tmp.delete(recursive: true);
    });
  });
}
