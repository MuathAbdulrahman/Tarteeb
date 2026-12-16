import '../core/day.dart';
import '../domain/habit_models.dart';
import 'habit_repo.dart';
import 'settings_repo.dart';

/// A built-in habit: name in both languages, icon, weekdays (bit 0 = Sunday),
/// the time it happens and when to remind (minutes after midnight).
class StarterHabit {
  final String ar;
  final String en;
  final String icon;
  final int color;
  final int weekdayMask;
  final int atMinutes;
  final int reminderMinutes;

  const StarterHabit({
    required this.ar,
    required this.en,
    required this.icon,
    required this.color,
    required this.weekdayMask,
    required this.atMinutes,
    required this.reminderMinutes,
  });
}

const int kSunTueWed = (1 << 0) | (1 << 2) | (1 << 3);
const int kSunToThu = 0x1F;

/// The person's own routine, added on first run of this version.
const List<StarterHabit> kStarterHabits = [
  StarterHabit(
    ar: 'المشي 30 دقيقة (4:00 م)',
    en: 'Walk 30 minutes (4:00 PM)',
    icon: 'walk',
    color: 0xFF2E9E8F,
    weekdayMask: kAllWeekdaysMask,
    atMinutes: 16 * 60,
    reminderMinutes: 16 * 60 - 10,
  ),
  StarterHabit(
    ar: 'تمرين منزلي 20 دقيقة (5:30 م)',
    en: 'Home workout 20 minutes (5:30 PM)',
    icon: 'fitness',
    color: 0xFFC77D2E,
    weekdayMask: kSunTueWed,
    atMinutes: 17 * 60 + 30,
    reminderMinutes: 17 * 60 + 30 - 10,
  ),
  StarterHabit(
    ar: 'إبعاد الجوال والتجهز للنوم (10:30 م) والنوم 11:00 م',
    en: 'Phone away, get ready for bed (10:30 PM), sleep by 11 PM',
    icon: 'phone_off',
    color: 0xFF7E57C2,
    weekdayMask: kAllWeekdaysMask,
    atMinutes: 22 * 60 + 30,
    reminderMinutes: 22 * 60 + 30,
  ),
];

/// Wake-up and bedtime: the day hours used for free time.
const int kWakeMinutes = 7 * 60;
const int kSleepMinutes = 23 * 60;

/// Work: Sunday to Thursday, 8:00 AM to 2:30 PM.
const int kWorkMask = kSunToThu;
const int kWorkStart = 8 * 60;
const int kWorkEnd = 14 * 60 + 30;

String _norm(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Adds the built-in habits and schedule without touching anything the person
/// entered: a habit is skipped when one with the same name exists, and each
/// setting is only filled in while it still has the app's default value.
/// Returns true when anything changed.
class PersonalData {
  static Future<bool> apply({
    required HabitRepo habits,
    required AppSettings settings,
    required Day today,
    required bool arabic,
  }) async {
    var changed = false;
    final existing = {for (final h in await habits.all()) _norm(h.habit.name)};
    final now = AppClock.now().millisecondsSinceEpoch;
    for (final s in kStarterHabits) {
      if (existing.contains(_norm(s.ar)) || existing.contains(_norm(s.en))) continue;
      await habits.insert(
        Habit(
          name: arabic ? s.ar : s.en,
          icon: s.icon,
          color: s.color,
          startDate: today,
          reminderMinutes: s.reminderMinutes,
          timeMinutes: s.atMinutes,
          createdAt: now,
        ),
        s.weekdayMask,
      );
      changed = true;
    }

    final defaults = AppSettings();
    if (settings.workMask == 0) {
      settings
        ..workMask = kWorkMask
        ..workStart = kWorkStart
        ..workEnd = kWorkEnd;
      changed = true;
    }
    if (settings.availStart == defaults.availStart && settings.availEnd == defaults.availEnd) {
      settings
        ..availStart = kWakeMinutes
        ..availEnd = kSleepMinutes;
      changed = true;
    }
    // Morning summary when waking up.
    if (settings.briefMorningMin == defaults.briefMorningMin) {
      settings.briefMorningMin = kWakeMinutes;
      changed = true;
    }
    return changed;
  }
}
