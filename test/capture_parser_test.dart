// Quick-capture parser: synthetic phrases only.
import 'package:flutter_test/flutter_test.dart';
import 'package:tarteeb/capture/capture_models.dart';
import 'package:tarteeb/capture/capture_parser.dart';
import 'package:tarteeb/capture/recurrence.dart';
import 'package:tarteeb/core/day.dart';

// Tuesday 8 December 2026, 13:00.
final now = DateTime(2026, 12, 8, 13, 0);
const today = Day(2026, 12, 8);

CaptureDraft p(String s) => parseCapture(s, now: now);

void main() {
  group('examples from the brief', () {
    test('النادي كل سبت الساعة 6 مساء لمدة ساعتين إلى نهاية 2030', () {
      final d = p('النادي كل سبت الساعة 6 مساء لمدة ساعتين إلى نهاية 2030');
      expect(d.kind, CaptureKind.event);
      expect(d.title, 'النادي');
      expect(d.startMin, 18 * 60);
      expect(d.durationMin, 120);
      expect(d.recurrence!.freq, RecurFreq.weekly);
      expect(d.recurrence!.weekdayMask, 1 << 6);
      expect(d.recurrence!.until, const Day(2030, 12, 31));
      expect(d.date, const Day(2026, 12, 12));
      expect(d.unparsed, isEmpty);
      expect(d.notes, isNot(contains(CaptureNote.ampmGuess)));
    });

    test('اجتماع بكرة الساعة 10 صباح لمدة ساعة', () {
      final d = p('اجتماع بكرة الساعة 10 صباح لمدة ساعة');
      expect(d.title, 'اجتماع');
      expect(d.date, const Day(2026, 12, 9));
      expect(d.startMin, 600);
      expect(d.durationMin, 60);
      expect(d.unparsed, isEmpty);
    });

    test('ذكرني أسدد فاتورة الكهرباء الخميس', () {
      final d = p('ذكرني أسدد فاتورة الكهرباء الخميس');
      expect(d.kind, CaptureKind.task);
      expect(d.title, 'أسدد فاتورة الكهرباء');
      expect(d.date, const Day(2026, 12, 10));
      expect(d.startMin, isNull);
      expect(d.unparsed, isEmpty);
    });

    test('عشاء الجمعة الساعة 8 مساء', () {
      final d = p('عشاء الجمعة الساعة 8 مساء');
      expect(d.kind, CaptureKind.event);
      expect(d.title, 'عشاء');
      expect(d.date, const Day(2026, 12, 11));
      expect(d.startMin, 20 * 60);
      expect(d.notes, contains(CaptureNote.defaultDuration));
    });

    test('النادي الأحد والثلاثاء والخميس', () {
      final d = p('النادي الأحد والثلاثاء والخميس');
      expect(d.title, 'النادي');
      expect(d.recurrence!.freq, RecurFreq.weekly);
      expect(d.recurrence!.weekdayMask, (1 << 0) | (1 << 2) | (1 << 4));
      expect(d.notes, contains(CaptureNote.assumedWeekly));
      expect(d.notes, contains(CaptureNote.noTimeAllDay));
      expect(d.date, today); // Tuesday is one of the days
    });

    test('Gym every Saturday at 6 pm for two hours.', () {
      final d = p('Gym every Saturday at 6 pm for two hours.');
      expect(d.title, 'Gym');
      expect(d.startMin, 18 * 60);
      expect(d.durationMin, 120);
      expect(d.recurrence!.weekdayMask, 1 << 6);
      expect(d.unparsed, isEmpty);
    });

    test('Meeting tomorrow at 10 am.', () {
      final d = p('Meeting tomorrow at 10 am.');
      expect(d.title, 'Meeting');
      expect(d.date, const Day(2026, 12, 9));
      expect(d.startMin, 600);
    });
  });

  group('dialect and numbers', () {
    test('عقب بكرة العصر is approximate', () {
      final d = p('زيارة الوالدة عقب بكرة العصر');
      expect(d.title, 'زيارة الوالدة');
      expect(d.date, const Day(2026, 12, 10));
      expect(d.startMin, 930);
      expect(d.notes, contains(CaptureNote.approxTime));
    });

    test('الخميس الجاي 7 ونص المسا', () {
      final d = p('عشاء مع الشباب الخميس الجاي 7 ونص المسا');
      expect(d.date, const Day(2026, 12, 10));
      expect(d.startMin, 19 * 60 + 30);
      expect(d.title, 'عشاء مع الشباب');
    });

    test('same weekday with الجاي means next week', () {
      expect(p('اجتماع الثلاثاء الجاي').date, const Day(2026, 12, 15));
      expect(p('اجتماع الثلاثاء').date, today);
    });

    test('8 إلا ربع الصبح', () {
      final d = p('موعد المستشفى بكرة 8 إلا ربع الصبح');
      expect(d.startMin, 7 * 60 + 45);
      expect(d.title, 'موعد المستشفى');
    });

    test('Arabic-Indic digits and number words', () {
      expect(p('اجتماع بكرة الساعة ١٠ صباحاً').startMin, 600);
      expect(p('اجتماع بكرة الساعة عشرة الصبح').startMin, 600);
      expect(p('اجتماع بكرة الساعة سبعة ونص مساء').startMin, 19 * 60 + 30);
    });

    test('12 at noon and midnight', () {
      expect(p('غداء بكرة الساعة 12 الظهر').startMin, 720);
      expect(p('رحلة بكرة الساعة 12 بالليل').startMin, 0);
      expect(p('سهرة بكرة 2 بالليل').startMin, 120);
    });

    test('24-hour clock', () {
      final d = p('مكالمة بكرة 14:30');
      expect(d.startMin, 14 * 60 + 30);
      expect(d.notes, isNot(contains(CaptureNote.ampmGuess)));
    });

    test('بعد يومين / in 3 days', () {
      expect(p('ذكرني أرجع الكتاب بعد يومين').date, const Day(2026, 12, 10));
      expect(p('call the bank in 3 days').date, const Day(2026, 12, 11));
    });
  });

  group('ambiguity is shown, not hidden', () {
    test('hour without AM/PM keeps the other reading', () {
      final d = p('اجتماع بكرة الساعة 3');
      expect(d.startMin, 15 * 60);
      expect(d.altStartMin, 3 * 60);
      expect(d.notes, contains(CaptureNote.ampmGuess));
    });

    test('morning hours guess AM', () {
      final d = p('اجتماع بكرة الساعة 9');
      expect(d.startMin, 9 * 60);
      expect(d.altStartMin, 21 * 60);
    });

    test('time already passed today moves to tomorrow', () {
      final d = p('اتصل على أحمد الساعة 11 صباحا');
      expect(d.date, const Day(2026, 12, 9));
      expect(d.notes, contains(CaptureNote.assumedTomorrow));
    });

    test('ambiguous hour prefers the reading still ahead today', () {
      final d = p('اتصل على أحمد الساعة 9');
      expect(d.date, today);
      expect(d.startMin, 21 * 60);
    });

    test('3/4 could be either order', () {
      final d = p('موعد الأسنان 3/4');
      expect(d.date, const Day(2027, 4, 3));
      expect(d.altDate, const Day(2027, 3, 4));
      expect(d.notes, contains(CaptureNote.dayMonthGuess));
    });

    test('unambiguous numeric dates', () {
      expect(p('موعد 25/12').date, const Day(2026, 12, 25));
      expect(p('موعد 2027-01-15').date, const Day(2027, 1, 15));
      expect(p('موعد 15 يناير').date, const Day(2027, 1, 15));
      expect(p('موعد 20 ديسمبر').date, const Day(2026, 12, 20));
      expect(p('dentist Jan 15 2027').date, const Day(2027, 1, 15));
    });
  });

  group('nothing is dropped silently', () {
    test('Ramadan exclusion is reported', () {
      final d = p('النادي كل سبت الساعة 6 مساء لا يتكرر في رمضان');
      expect(d.recurrence, isNotNull);
      expect(d.unparsed.join(' '), contains('رمضان'));
      expect(d.title, contains('رمضان'));
    });

    test('first Thursday of the month is reported', () {
      final d = p('اجتماع كل أول خميس من الشهر');
      expect(d.unparsed, isNotEmpty);
    });

    test('an end without a repetition is reported', () {
      final d = p('اجتماع بكرة الساعة 10 صباحا حتى 31 ديسمبر 2030');
      expect(d.recurrence, isNull);
      expect(d.notes, contains(CaptureNote.endWithoutRepeat));
      expect(d.unparsed, isNotEmpty);
    });

    test('a second time is reported', () {
      final d = p('اجتماع بكرة الساعة 10 صباحا و 4');
      expect(d.unparsed, isNotEmpty);
    });

    test('ordinary titles raise no alarm', () {
      for (final s in [
        'شراء هدية لأمي',
        'مراجعة تقرير المشروع',
        'Buy milk',
        'call mom',
        'غسيل السيارة',
        'زيارة جدي',
      ]) {
        final d = p(s);
        expect(d.unparsed, isEmpty, reason: s);
        expect(d.title, s, reason: s);
      }
    });

    test('words that need an article are not read as weekdays', () {
      final d = p('اتصل على واحد من الشباب');
      expect(d.date, isNull);
      expect(d.title, 'اتصل على واحد من الشباب');
    });
  });

  group('repetition', () {
    test('every day / every two weeks / monthly / yearly', () {
      expect(p('رياضة كل يوم الساعة 6 صباحا').recurrence!.freq, RecurFreq.daily);
      final b = p('اجتماع الفريق كل أسبوعين يوم الأحد الساعة 9 صباحا');
      expect(b.recurrence!.freq, RecurFreq.weekly);
      expect(b.recurrence!.interval, 2);
      expect(b.recurrence!.weekdayMask, 1);
      expect(b.date, const Day(2026, 12, 13));
      expect(p('دفع الإيجار كل شهر').recurrence!.freq, RecurFreq.monthly);
      expect(p('تجديد التأمين سنويا').recurrence!.freq, RecurFreq.yearly);
      expect(p('read every other day').recurrence!.interval, 2);
    });

    test('count and span', () {
      expect(p('جلسة علاج كل أسبوع 10 مرات').recurrence!.count, 10);
      final s = p('دورة كل أحد لمدة 3 شهور');
      expect(s.recurrence!.until, isNotNull);
    });

    test('tasks can repeat and get a first due date', () {
      final d = p('ذكرني أسقي الزرع كل يوم');
      expect(d.kind, CaptureKind.task);
      expect(d.recurrence!.freq, RecurFreq.daily);
      expect(d.date, isNotNull);
      expect(d.notes, isNot(contains(CaptureNote.taskCannotRepeat)));
      final m = p('ذكرني أدفع الإيجار كل شهر 25 أكتوبر');
      expect(m.kind, CaptureKind.task);
      expect(m.recurrence!.freq, RecurFreq.monthly);
      expect(m.date!.day, 25);
    });

    test('monthly on the 31st warns about skipped months', () {
      final d = p('دفع الفاتورة كل شهر 31 ديسمبر الساعة 9 صباحا');
      expect(d.notes, contains(CaptureNote.skipsSomeDates));
    });
  });

  group('ranges and duration', () {
    test('من 6 إلى 8 مساء', () {
      final d = p('حفلة بكرة من 6 إلى 8 مساء');
      expect(d.startMin, 18 * 60);
      expect(d.durationMin, 120);
      expect(d.title, 'حفلة');
    });

    test('overnight range', () {
      final d = p('مناوبة بكرة من 10 مساء الى 2');
      expect(d.startMin, 22 * 60);
      expect(d.durationMin, 240);
    });

    test('durations', () {
      expect(p('اجتماع بكرة الساعة 10 صباحا لمدة نص ساعة').durationMin, 30);
      expect(p('اجتماع بكرة الساعة 10 صباحا لمدة ساعة ونص').durationMin, 90);
      expect(p('اجتماع بكرة الساعة 10 صباحا لمدة 45 دقيقة').durationMin, 45);
      expect(p('meeting tomorrow at 10 am for 90 minutes').durationMin, 90);
    });
  });

  test('explicit location', () {
    final d = p('عشاء الجمعة الساعة 8 مساء المكان: مطعم الشرفة');
    expect(d.location, 'مطعم الشرفة');
    expect(d.title, 'عشاء');
  });

  group('repeating reminders during the day', () {
    test('احتاج تذكير بشرب الموية كل ساعه', () {
      final d = p('احتاج تذكير بشرب الموية كل ساعه');
      expect(d.kind, CaptureKind.reminder);
      expect(d.title, 'شرب الموية');
      expect(d.intervalMin, 60);
      expect(d.startMin, 8 * 60);
      expect(d.windowEndMin, 22 * 60);
      expect(d.notes, contains(CaptureNote.defaultWindow));
      expect(d.unparsed, isEmpty);
    });

    test('variants', () {
      final a = p('ذكرني أشرب موية كل ساعتين من 9 الصبح إلى 9 بالليل');
      expect(a.kind, CaptureKind.reminder);
      expect(a.title, 'أشرب موية');
      expect(a.intervalMin, 120);
      expect(a.startMin, 9 * 60);
      expect(a.windowEndMin, 21 * 60);
      expect(a.notes, isNot(contains(CaptureNote.defaultWindow)));
      expect(p('تمارين الرقبة كل 30 دقيقة').intervalMin, 30);
      expect(p('stretch every 45 minutes').intervalMin, 45);
      expect(p('drink water every hour').title, 'drink water');
      expect(p('أبي منبه أقوم أتحرك كل نص ساعة').intervalMin, 30);
    });

    test('تذكير بكرة is still a date, not a prefix', () {
      final d = p('تذكير بكرة الساعة 9 الصبح أتصل على البنك');
      expect(d.kind, CaptureKind.task);
      expect(d.date, const Day(2026, 12, 9));
      expect(d.title, 'أتصل على البنك');
    });

    test('weekdays limit the days', () {
      final d = p('موية كل ساعة الأحد والاثنين');
      expect(d.kind, CaptureKind.reminder);
      expect(d.recurrence!.weekdayMask, (1 << 0) | (1 << 1));
    });

    test('"كل يوم" is still a daily appointment', () {
      expect(p('رياضة كل يوم الساعة 6 صباحا').kind, CaptureKind.event);
    });
  });
}
