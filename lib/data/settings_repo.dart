import 'package:sqflite/sqflite.dart';

enum ThemePref { system, light, dark }

/// Typed app settings backed by the `settings` table.
class AppSettings {
  ThemePref theme;
  String language; // 'ar' | 'en'
  int weekStart; // 0 = Sunday ... 6 = Saturday
  bool taskReminders;
  bool habitReminders;
  bool onboardingDone;
  int firstLaunchAt;
  bool demoInserted;

  /// Phone calendars shown in Tarteeb. Null = the ones the phone marks visible.
  Set<int>? shownCalendarIds;

  /// Calendar new appointments go to. 0 = not chosen yet (never assumed).
  int defaultCalendarId;

  /// Hours used for "free time" (minutes after midnight).
  int availStart;
  int availEnd;

  /// Morning summary of today / evening summary of tomorrow.
  bool briefMorning;
  int briefMorningMin;
  bool briefEvening;
  int briefEveningMin;

  /// Starter «جهّزني» templates were added once (never re-added after deletion).
  bool templatesSeeded;

  /// Working hours: weekdays (bit 0 = Sunday) and times in minutes after
  /// midnight. Counted as busy time on those days. Mask 0 = no work hours.
  int workMask;
  int workStart;
  int workEnd;

  /// The built-in personal habits and schedule were offered once (never
  /// re-added after the person deletes or changes them).
  bool personalSeeded;

  /// Phone calendar that tasks and habits sync with both ways (normally a
  /// Google calendar named «ترتيب»). 0 = off.
  int syncCalendarId;

  AppSettings({
    this.theme = ThemePref.system,
    this.language = 'ar',
    this.weekStart = 0,
    this.taskReminders = true,
    this.habitReminders = true,
    this.onboardingDone = false,
    this.firstLaunchAt = 0,
    this.demoInserted = false,
    this.shownCalendarIds,
    this.defaultCalendarId = 0,
    this.availStart = 8 * 60,
    this.availEnd = 22 * 60,
    this.briefMorning = true,
    this.briefMorningMin = 7 * 60 + 30,
    this.briefEvening = true,
    this.briefEveningMin = 21 * 60 + 30,
    this.templatesSeeded = false,
    this.workMask = 0,
    this.workStart = 8 * 60,
    this.workEnd = 14 * 60 + 30,
    this.personalSeeded = false,
    this.syncCalendarId = 0,
  });

  /// Busy stretch for work on [weekdayIndex] (0 = Sunday), if any.
  (int, int)? workOn(int weekdayIndex) =>
      (workMask >> weekdayIndex) & 1 == 1 && workEnd > workStart ? (workStart, workEnd) : null;

  Map<String, String> toKv() => {
        'theme': theme.name,
        'language': language,
        'week_start': '$weekStart',
        'task_reminders': taskReminders ? '1' : '0',
        'habit_reminders': habitReminders ? '1' : '0',
        'onboarding_done': onboardingDone ? '1' : '0',
        'first_launch_at': '$firstLaunchAt',
        'demo_inserted': demoInserted ? '1' : '0',
        'shown_calendars': shownCalendarIds == null ? '' : 'ids:${shownCalendarIds!.join(',')}',
        'default_calendar': '$defaultCalendarId',
        'avail_start': '$availStart',
        'avail_end': '$availEnd',
        'brief_morning': briefMorning ? '1' : '0',
        'brief_morning_min': '$briefMorningMin',
        'brief_evening': briefEvening ? '1' : '0',
        'brief_evening_min': '$briefEveningMin',
        'templates_seeded': templatesSeeded ? '1' : '0',
        'work_mask': '$workMask',
        'work_start': '$workStart',
        'work_end': '$workEnd',
        'personal_seeded': personalSeeded ? '1' : '0',
        'sync_calendar': '$syncCalendarId',
      };

  static AppSettings fromKv(Map<String, String> kv) {
    bool b(String k, bool d) => kv[k] == null ? d : kv[k] == '1';
    return AppSettings(
      theme: ThemePref.values.firstWhere((e) => e.name == kv['theme'], orElse: () => ThemePref.system),
      language: kv['language'] == 'en' ? 'en' : 'ar',
      weekStart: _weekStart(int.tryParse(kv['week_start'] ?? '') ?? 0),
      taskReminders: b('task_reminders', true),
      habitReminders: b('habit_reminders', true),
      onboardingDone: b('onboarding_done', false),
      firstLaunchAt: int.tryParse(kv['first_launch_at'] ?? '') ?? 0,
      demoInserted: b('demo_inserted', false),
      shownCalendarIds: _ids(kv['shown_calendars']),
      defaultCalendarId: int.tryParse(kv['default_calendar'] ?? '') ?? 0,
      availStart: _mins(kv['avail_start'], 8 * 60),
      availEnd: _mins(kv['avail_end'], 22 * 60),
      briefMorning: b('brief_morning', true),
      briefMorningMin: _mins(kv['brief_morning_min'], 7 * 60 + 30) % 1440,
      briefEvening: b('brief_evening', true),
      briefEveningMin: _mins(kv['brief_evening_min'], 21 * 60 + 30) % 1440,
      templatesSeeded: b('templates_seeded', false),
      workMask: (int.tryParse(kv['work_mask'] ?? '') ?? 0) & 0x7F,
      workStart: _mins(kv['work_start'], 8 * 60),
      workEnd: _mins(kv['work_end'], 14 * 60 + 30),
      personalSeeded: b('personal_seeded', false),
      syncCalendarId: int.tryParse(kv['sync_calendar'] ?? '') ?? 0,
    );
  }
}

int _mins(String? s, int d) {
  final v = int.tryParse(s ?? '');
  return (v == null || v < 0 || v > 1440) ? d : v;
}

int _weekStart(int v) => (v < 0 || v > 6) ? 0 : v;

Set<int>? _ids(String? s) {
  if (s == null || !s.startsWith('ids:')) return null;
  return s.substring(4).split(',').map(int.tryParse).whereType<int>().toSet();
}

class SettingsRepo {
  final Database db;
  SettingsRepo(this.db);

  Future<AppSettings> load() async {
    final rows = await db.query('settings');
    final kv = {for (final r in rows) r['key'] as String: (r['value'] as String?) ?? ''};
    return AppSettings.fromKv(kv);
  }

  Future<void> save(AppSettings s) async {
    final b = db.batch();
    for (final e in s.toKv().entries) {
      b.insert('settings', {'key': e.key, 'value': e.value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await b.commit(noResult: true);
  }
}
