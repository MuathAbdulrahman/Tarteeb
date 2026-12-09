import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/capture/capture_extras.dart';
import 'package:tarteeb/core/day.dart';
import 'package:tarteeb/data/extras_repo.dart';
import 'package:tarteeb/notifications/reminder_planner.dart';

// Monday 14 Oct 2024, 9:20.
final now = DateTime(2024, 10, 14, 9, 20);
const today = Day(2024, 10, 14);

void main() {
  group('«لا يفوتك» sentences', () {
    test('expiry with a date', () {
      final a = detectDeadline('جوازي ينتهي 15 مارس 2027', now: now)!;
      expect(a.title, 'جوازي');
      expect(a.date, const Day(2027, 3, 15));
      final b = detectDeadline('تجديد استمارة السيارة 3 يناير', now: now)!;
      expect(b.title, 'استمارة السيارة');
      expect(b.date, const Day(2025, 1, 3));
      final c = detectDeadline('my passport expires 15 March 2027', now: now)!;
      expect(c.date, const Day(2027, 3, 15));
    });

    test('not an expiry: no date, a clock time, or plain sentences', () {
      expect(detectDeadline('جوازي ينتهي قريب', now: now), isNull);
      expect(detectDeadline('اجتماع تجديد العقد بكرة الساعة 10', now: now), isNull);
      expect(detectDeadline('اجتماع بكرة', now: now), isNull);
    });
  });

  group('«جهّزني» sentences', () {
    final templates = defaultTemplates(true);
    test('picks the right checklist and day', () {
      final a = detectTemplate('جهزني للسفر بكرة', templates, now: now)!;
      expect(a.template!.name, 'سفر');
      expect(a.date, today.addDays(1));
      final b = detectTemplate('جهزني لرحلة البر', templates, now: now)!;
      expect(b.template!.name, 'كشتة / رحلة بر');
      final c = detectTemplate('جهز لي موعد المستشفى الخميس', templates, now: now)!;
      expect(c.template!.name, 'موعد مستشفى');
      expect(c.date!.weekday, DateTime.thursday);
    });

    test('cue without a known name asks which one; no cue is ignored', () {
      expect(detectTemplate('جهزني للعرس', templates, now: now)!.template, isNull);
      expect(detectTemplate('سفر الرياض بكرة', templates, now: now), isNull);
    });
  });

  group('«بانتظار» sentences', () {
    test('finds who it depends on', () {
      expect(detectWaiting('بانتظار رد أحمد على العرض')!.person, 'أحمد');
      expect(detectWaiting('أنتظر من سعد الملف')!.person, 'سعد');
      expect(detectWaiting('بانتظار المدير يوقع الطلب')!.person, 'المدير');
      expect(detectWaiting('waiting for John to reply')!.person, 'John');
      expect(detectWaiting('بانتظار الموافقة على الإجازة')!.person, '');
      expect(detectWaiting('اجتماع مع أحمد'), isNull);
    });
  });

  test('«لا يفوتك» reminders: each chosen day before, at 9:00, only in the future', () {
    final d = Deadline(id: 3, title: 'الجواز', expiresOn: today.addDays(10), remindDays: [30, 7, 1, 0]);
    final done = Deadline(id: 4, title: 'x', expiresOn: today.addDays(10), done: true);
    final specs = planReminders(
      tasks: const [],
      habits: const [],
      taskReminders: true,
      habitReminders: true,
      now: now,
      taskBody: (_) => '',
      habitBody: (_) => '',
      deadlines: [d, done],
      deadlineBody: (x, n) => '$n',
    );
    // 30 days before is already past.
    expect(specs.map((s) => s.body), ['7', '1', '0']);
    expect(specs.first.at, DateTime(2024, 10, 17, 9).millisecondsSinceEpoch);
    expect(specs.map((s) => s.id).toSet().length, 3);
    expect(specs.every((s) => s.id > 1000000000), isTrue);
  });

  test('remind days are cleaned and sorted', () {
    expect(parseRemindDays('7, 30,x,1,1,999'), [30, 7, 1]);
    expect(parseRemindDays(null), isEmpty);
  });
}
