// Deterministic Arabic/English quick-capture parser ("فهمت…").
//
// Rules:
// * No external model. Everything is pattern based and runs offline.
// * Nothing is dropped silently: text that looks like a scheduling
//   instruction but was not applied is returned in [CaptureDraft.unparsed]
//   and stays in the title, and the screen asks before saving.
// * Guesses (AM/PM, day/month order, approximate prayer times, defaults) are
//   returned as [CaptureNote]s so the screen can show them.
import '../core/day.dart';
import '../core/text_normalizer.dart';
import 'capture_models.dart';
import 'recurrence.dart';

// ---------------------------------------------------------------------------
// Pattern helpers

const String _wc = '\u0621-\u064aa-z0-9';
const String _W = '[$_wc]';

/// Folds Arabic letter variants exactly like [normalizeText] does for matching.
String _fold(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    switch (r) {
      case 0x0623:
      case 0x0625:
      case 0x0622:
      case 0x0671:
        b.writeCharCode(0x0627);
        break;
      case 0x0649:
        b.writeCharCode(0x064A);
        break;
      case 0x0629:
        b.writeCharCode(0x0647);
        break;
      default:
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

RegExp _re(String p) => RegExp(_fold(p));

String _alt(Iterable<String> words) {
  final l = words.map(_fold).toSet().toList()..sort((a, b) => b.length.compareTo(a.length));
  return l.map((w) => RegExp.escape(w).replaceAll(' ', r'\s+')).join('|');
}

// ---------------------------------------------------------------------------
// Vocabulary

const Map<String, int> _numWordsRaw = {
  'واحد': 1, 'واحدة': 1, 'وحدة': 1, 'one': 1,
  'اثنين': 2, 'ثنتين': 2, 'اتنين': 2, 'ثنين': 2, 'two': 2,
  'ثلاث': 3, 'ثلاثة': 3, 'تلات': 3, 'three': 3,
  'أربع': 4, 'أربعة': 4, 'four': 4,
  'خمس': 5, 'خمسة': 5, 'five': 5,
  'ست': 6, 'ستة': 6, 'six': 6,
  'سبع': 7, 'سبعة': 7, 'seven': 7,
  'ثمان': 8, 'ثمانية': 8, 'ثمنية': 8, 'ثماني': 8, 'eight': 8,
  'تسع': 9, 'تسعة': 9, 'nine': 9,
  'عشر': 10, 'عشرة': 10, 'ten': 10,
  'احدعش': 11, 'احدعشر': 11, 'احد عشر': 11, 'إحدى عشر': 11, 'eleven': 11,
  'اثنعش': 12, 'اثنعشر': 12, 'اثنا عشر': 12, 'اثني عشر': 12, 'ثنعش': 12, 'twelve': 12,
};
final Map<String, int> _numWords = {for (final e in _numWordsRaw.entries) _fold(e.key): e.value};
final String _numw = _alt(_numWordsRaw.keys);

int? _numOf(String? s) {
  if (s == null) return null;
  final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (t == 'a' || t == 'an') return 1;
  return int.tryParse(t) ?? _numWords[_fold(t)];
}

const Map<String, int> _arWeekdays = {
  'احد': 0, 'حد': 0,
  'اثنين': 1, 'اتنين': 1, 'ثنين': 1,
  'ثلاثاء': 2, 'ثلاثا': 2, 'ثلوث': 2,
  'اربعاء': 3, 'اربعا': 3, 'ربوع': 3,
  'خميس': 4,
  'جمعة': 5,
  'سبت': 6,
};

final Map<String, int> _arWd = {for (final e in _arWeekdays.entries) _fold(e.key): e.value};

/// Stems that also mean something else ("one", "two", "gathering") and need
/// an article, "يوم" or a "كل" context to count as a weekday.
const Set<String> _needsArticle = {'احد', 'حد', 'اثنين', 'اتنين', 'ثنين', 'جمعه'};

const Map<String, int> _enWeekdays = {
  'sunday': 0, 'sundays': 0,
  'monday': 1, 'mondays': 1, 'mon': 1,
  'tuesday': 2, 'tuesdays': 2, 'tue': 2, 'tues': 2,
  'wednesday': 3, 'wednesdays': 3, 'wed': 3,
  'thursday': 4, 'thursdays': 4, 'thu': 4, 'thur': 4, 'thurs': 4,
  'friday': 5, 'fridays': 5, 'fri': 5,
  'saturday': 6, 'saturdays': 6,
};

const Map<String, int> _monthsRaw = {
  'يناير': 1, 'فبراير': 2, 'مارس': 3, 'أبريل': 4, 'ابريل': 4, 'مايو': 5, 'يونيو': 6, 'يونيه': 6,
  'يوليو': 7, 'يوليه': 7, 'أغسطس': 8, 'سبتمبر': 9, 'أكتوبر': 10, 'نوفمبر': 11, 'ديسمبر': 12,
  'كانون الثاني': 1, 'شباط': 2, 'آذار': 3, 'نيسان': 4, 'أيار': 5, 'حزيران': 6, 'تموز': 7,
  'أيلول': 9, 'تشرين الأول': 10, 'تشرين الثاني': 11, 'كانون الأول': 12,
  'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, 'april': 4, 'apr': 4,
  'may': 5, 'june': 6, 'jun': 6, 'july': 7, 'jul': 7, 'august': 8, 'aug': 8, 'september': 9,
  'sept': 9, 'sep': 9, 'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, 'dec': 12,
};
final Map<String, int> _months = {
  for (final e in _monthsRaw.entries) _fold(e.key).replaceAll(RegExp(r'\s+'), ' '): e.value
};
final String _monthAlt = _alt(_monthsRaw.keys);

int? _monthOf(String s) => _months[_fold(s.trim()).replaceAll(RegExp(r'\s+'), ' ')];

const List<String> _amWords = [
  'صباحا', 'الصباح', 'صباح', 'الصبح', 'صبح', 'الفجر', 'فجرا', 'فجر', 'ص',
  'am', 'a.m.', 'a.m', 'in the morning', 'morning',
];
const List<String> _noonWords = ['الظهر', 'ظهرا', 'ظهر', 'noon'];
const List<String> _nightWords = ['بالليل', 'الليل', 'ليلا', 'بليل', 'at night', 'night'];
const List<String> _pmWords = [
  'مساءا', 'مساء', 'المساء', 'مسا', 'المسا', 'العصر', 'عصرا', 'عصر', 'المغرب', 'مغربا', 'م',
  'pm', 'p.m.', 'p.m', 'in the evening', 'in the afternoon', 'evening', 'afternoon',
];
final String _perAll = _alt([..._amWords, ..._noonWords, ..._nightWords, ..._pmWords]);
final Set<String> _amSet = _amWords.map(_fold).toSet();
final Set<String> _noonSet = _noonWords.map(_fold).toSet();
final Set<String> _nightSet = _nightWords.map(_fold).toSet();

String _periodKind(String per) {
  final p = _fold(per.trim()).replaceAll(RegExp(r'\s+'), ' ');
  if (_amSet.contains(p)) return 'am';
  if (_noonSet.contains(p)) return 'noon';
  if (_nightSet.contains(p)) return 'night';
  return 'pm';
}

int _applyPeriod(int h, String kind) {
  switch (kind) {
    case 'am':
      return h == 12 ? 0 : h;
    case 'noon':
      if (h == 12) return 12;
      return h <= 6 ? h + 12 : h;
    case 'night':
      if (h == 12) return 0;
      if (h <= 4) return h;
      return h < 12 ? h + 12 : h;
    default:
      return h < 12 ? h + 12 : h;
  }
}

/// Approximate minutes for parts of the day used without a clock time.
const Map<String, int> _daypartRaw = {
  'الصبح': 540, 'الصباح': 540, 'الضحى': 600, 'الظهر': 720, 'العصر': 930, 'المغرب': 1080,
  'المسا': 1140, 'المساء': 1140, 'بالليل': 1260, 'الليل': 1260,
  'morning': 540, 'in the morning': 540, 'noon': 720, 'afternoon': 900, 'in the afternoon': 900,
  'evening': 1140, 'in the evening': 1140, 'midnight': 0,
};
final Map<String, int> _daypart = {
  for (final e in _daypartRaw.entries) _fold(e.key).replaceAll(RegExp(r'\s+'), ' '): e.value
};
const Set<String> _exactDayparts = {'noon', 'midnight'};

/// Approximate prayer times (Saudi Arabia, varies through the year).
const Map<String, List<int>> _prayer = {
  // [before, after]
  'الفجر': [270, 315],
  'الظهر': [705, 750],
  'العصر': [900, 945],
  'المغرب': [1035, 1080],
  'العشاء': [1140, 1185],
  'العشا': [1140, 1185],
};

/// Words that, left in the title, suggest an instruction that was not applied.
final Set<String> _signals = {
  'كل', 'حتى', 'لين', 'لحد', 'لغاية', 'ماعدا', 'عدا', 'إلا', 'باستثناء', 'استثناء', 'يتكرر', 'تكرار',
  'يتوقف', 'رمضان', 'قبل', 'بعد', 'عقب', 'الساعة', 'ساعة', 'ساعات', 'ساعتين', 'لمدة', 'مدة', 'دقيقة',
  'دقايق', 'دقائق', 'صباحا', 'صباح', 'الصبح', 'مساء', 'مساءا', 'المسا', 'بالليل', 'ليلا', 'الليل',
  'الظهر', 'العصر', 'المغرب', 'الفجر', 'العشاء', 'أسبوع', 'الأسبوع', 'أسبوعين', 'أسابيع', 'شهر',
  'الشهر', 'شهور', 'أشهر', 'سنة', 'السنة', 'مرات', 'نهاية', 'الجاي', 'القادم', 'الماضي', 'يوميا',
  'أسبوعيا', 'شهريا', 'سنويا', 'بكرة', 'غدا', 'الويكند',
  'every', 'until', 'till', 'except', 'unless', 'skip', 'not', 'before', 'after', 'each', 'daily',
  'weekly', 'monthly', 'yearly', 'next', 'week', 'weeks', 'month', 'months', 'year', 'years', 'times',
  'am', 'pm', 'tomorrow', 'today', 'tonight', 'morning', 'evening', 'night', 'noon', 'hour', 'hours',
  'minutes', 'weekend',
  ..._arWeekdays.keys.map((k) => 'ال$k'),
  ..._enWeekdays.keys,
  ..._monthsRaw.keys.where((k) => !k.contains(' ') && k != 'may' && k != 'mar'),
}.map(_fold).toSet();

const Set<String> _fillers = {
  'في', 'يوم', 'الساعة', 'على', 'من', 'و', 'الى', 'إلى', 'on', 'at', 'the', 'for', 'in', 'from', 'to', 'a',
  'an', 'and', 'ب',
};
final Set<String> _fillersF = _fillers.map(_fold).toSet();

// ---------------------------------------------------------------------------
// Context

class _Ctx {
  final String t;
  final String m;
  final List<bool> used;
  _Ctx(this.t, this.m) : used = List.filled(m.length, false);

  bool free(int s, int e) {
    for (var i = s; i < e; i++) {
      if (used[i]) return false;
    }
    return true;
  }

  void claim(int s, int e) {
    for (var i = s; i < e; i++) {
      used[i] = true;
    }
  }

  void release(int s, int e) {
    for (var i = s; i < e; i++) {
      used[i] = false;
    }
  }
}

class _TimeHit {
  final int s;
  final int e;
  final int min;
  final int? alt;
  final bool hasPeriod;
  _TimeHit(this.s, this.e, this.min, this.alt, this.hasPeriod);
}

class _Span {
  final int s;
  final int e;
  _Span(this.s, this.e);
}

// ---------------------------------------------------------------------------
// Regular expressions

final String _h = '(\\d{1,2}(?!\\d)|(?:$_numw)(?!$_W))';
const String _frac = '(\\s*و\\s*(?:نص|ربع|ثلث)(?!$_W)|\\s*الا\\s*(?:ربع|ثلث)(?!$_W)|\\s+and\\s+a\\s+half)?';

final RegExp _taskCue = _re(
    '^(?:(?:ذكرني|ذكروني|فكرني|نبهني|لا\\s+تنسى|لاتنسى|مهمة|remind\\s+me|todo|to\\s+do|task)(?!$_W)'
    '(?:\\s*(?:ان|اني|انه|عن)(?!$_W)|\\s*ب(?=ال)|\\s+(?:to|that)(?![a-z]))?'
    '|(?:(?:احتاج|أبي|ابي|أبغى|ابغى|ابغي|أريد|اريد|ودي|i\\s+need\\s+a|i\\s+want\\s+a)\\s+)?(?:تذكير|منبه|reminder)(?!$_W)'
    '(?:\\s*ب(?!كرة|كرا|عد)(?=[\u0621-\u064a])|\\s*(?:ان|عن|ل)(?!$_W)|\\s+(?:to|for|that)(?![a-z]))?)'
    '\\s*[:\\-]?\\s*');
final RegExp _everyInterval = _re('(?<!$_W)(?:كل|every)\\s+(?:(\\d+|$_numw)\\s*(ساعات|ساعة|دقيقة|دقايق|دقائق|hours?|minutes?|mins?)'
    '|(ساعتين|ساعة|نص\\s*ساعة|ربع\\s*ساعة|hour|half\\s+an\\s+hour|other\\s+hour))(?!$_W)');

final RegExp _untilPrefix = _re('(?<!$_W)(?:الى|إلى|حتى|لين|لحد|لغاية|until|till|through|ending)\\s+(?:يوم\\s+|تاريخ\\s+)?');
final RegExp _countRe = _re('(?<!$_W)(?:لمدة\\s+|for\\s+)?(\\d+|$_numw)\\s*(?:مرات|times)(?!$_W)');
final RegExp _forPrefix = _re('(?<!$_W)(?:لمدة|مدته|مدة|لفترة|for)\\s+');

final List<MapEntry<RegExp, int>> _durFixed = [
  MapEntry(_re('نص\\s*ساعة(?!$_W)'), 30),
  MapEntry(_re('ربع\\s*ساعة(?!$_W)'), 15),
  MapEntry(_re('ثلث\\s*ساعة(?!$_W)'), 20),
  MapEntry(_re('half\\s+an\\s+hour(?![a-z])'), 30),
  MapEntry(_re('(?:an?|one)\\s+hour\\s+and\\s+a\\s+half(?![a-z])'), 90),
  MapEntry(_re('(?:an?|one)\\s+hour(?![a-z])'), 60),
];
final RegExp _durHours = _re(
    '(?:(\\d+(?:[.,]\\d+)?|$_numw)\\s*(ساعات|ساعة|ساعتين|hours?|hrs?|h)|(ساعتين|ساعتان)|(ساعة))(?!$_W)'
    '(\\s*و\\s*(?:نص|ربع|ثلث)(?!$_W)|\\s+and\\s+a\\s+half)?');
final RegExp _durMinutes = _re('(\\d+|$_numw)\\s*(دقيقة|دقايق|دقائق|minutes?|mins?|min)(?!$_W)|(دقيقتين)(?!$_W)');
final RegExp _spanRe = _re(
    '(?:(\\d+|$_numw)\\s*)?(أيام|يوم|يومين|أسابيع|أسبوع|أسبوعين|شهور|أشهر|شهر|شهرين|سنوات|سنين|سنة|سنتين|days?|weeks?|months?|years?)(?!$_W)');

final RegExp _kulPrefix = _re('(?<!$_W)كل\\s+');
final RegExp _everyPrefix = _re('(?<![a-z])every\\s+');
final RegExp _adverbRe = _re('(?<!$_W)(يوميا|أسبوعيا|شهريا|سنويا|daily|everyday|weekly|monthly|yearly|annually)(?!$_W)');
final List<MapEntry<RegExp, List<int>>> _kulBodies = [
  // [freq index, interval]; interval -1 = read group 1
  MapEntry(_re('يومين(?!$_W)'), [0, 2]),
  MapEntry(_re('(\\d+|$_numw)\\s*(?:أيام|يوم)(?!$_W)'), [0, -1]),
  MapEntry(_re('يوم(?!$_W)(?!\\s*(?:و|ب)?(?:هال|ال|ل)?(?:${_alt(_arWeekdays.keys)})(?!$_W))'), [0, 1]),
  MapEntry(_re('أسبوعين(?!$_W)'), [1, 2]),
  MapEntry(_re('(\\d+|$_numw)\\s*(?:أسابيع|أسبوع)(?!$_W)'), [1, -1]),
  MapEntry(_re('أسبوع(?!$_W)'), [1, 1]),
  MapEntry(_re('شهرين(?!$_W)'), [2, 2]),
  MapEntry(_re('(\\d+|$_numw)\\s*(?:شهور|أشهر|شهر)(?!$_W)'), [2, -1]),
  MapEntry(_re('شهر(?!$_W)'), [2, 1]),
  MapEntry(_re('سنتين(?!$_W)'), [3, 2]),
  MapEntry(_re('(?:سنة|عام)(?!$_W)'), [3, 1]),
];
final List<MapEntry<RegExp, List<int>>> _everyBodies = [
  MapEntry(_re('other\\s+day(?![a-z])'), [0, 2]),
  MapEntry(_re('(\\d+|$_numw)\\s+days(?![a-z])'), [0, -1]),
  MapEntry(_re('day(?![a-z])'), [0, 1]),
  MapEntry(_re('other\\s+week(?![a-z])'), [1, 2]),
  MapEntry(_re('(\\d+|$_numw)\\s+weeks(?![a-z])'), [1, -1]),
  MapEntry(_re('week(?![a-z])'), [1, 1]),
  MapEntry(_re('other\\s+month(?![a-z])'), [2, 2]),
  MapEntry(_re('(\\d+|$_numw)\\s+months(?![a-z])'), [2, -1]),
  MapEntry(_re('month(?![a-z])'), [2, 1]),
  MapEntry(_re('year(?![a-z])'), [3, 1]),
];

final RegExp _arWeekdayRe = _re(
    '(?<!$_W)((?:و|ب)?يوم\\s+)?(و|ب|ل)?(هال|ال|ل)?(${_alt(_arWeekdays.keys)})(?!$_W)');
final RegExp _enWeekdayRe = _re('(?<![a-z])(${_alt(_enWeekdays.keys)})(?![a-z])');
final RegExp _groupGap = _re('^(?:\\s*(?:و|،|,|and|&|-)\\s*|\\s+)\$');

final RegExp _relDayRe = _re('(?<!$_W)(بعد\\s+بكرة|بعد\\s+بكرا|عقب\\s+بكرة|عقب\\s+بكرا|بعد\\s+غد|بعد\\s+الغد|'
    '(?:the\\s+)?day\\s+after\\s+tomorrow|اليوم|الليلة|today|tonight|بكرة|بكرا|باكر|غدا|غدوة|tomorrow)(?!$_W)');
final RegExp _afterNRe = _re('(?<!$_W)(?:بعد|in)\\s+(?:(\\d+|$_numw|a)\\s*(أيام|يوم|أسابيع|أسبوع|days?|weeks?)|(يومين|أسبوعين|أسبوع))(?!$_W)');

final RegExp _dIso = _re('(?<![\\d/.\\-])(\\d{4})[\\-/.](\\d{1,2})[\\-/.](\\d{1,2})(?![\\d/])');
final RegExp _dNum = _re('(?<![\\d/.:\\-])(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?(?![\\d/:])');
final RegExp _dNumDash = _re('(?<![\\d/.:\\-])(\\d{1,2})\\-(\\d{1,2})\\-(\\d{4}|\\d{2})(?![\\d/:])');
final RegExp _dDayMonth = _re('(?<!$_W)(\\d{1,2})\\s*(?:من\\s+)?($_monthAlt)(?!$_W)(?:\\s*[,،]?\\s*(\\d{4})(?!\\d))?');
final RegExp _dMonthDay = _re('(?<!$_W)($_monthAlt)\\s+(\\d{1,2})(?:st|nd|rd|th)?(?!\\d)(?:\\s*,?\\s*(\\d{4})(?!\\d))?');
final RegExp _dShahr = _re('(?<!$_W)(\\d{1,2})\\s*(?:من\\s+)?شهر\\s*(\\d{1,2})(?!\\d)(?:\\s*(\\d{4})(?!\\d))?');
final RegExp _dEndOf = _re('(?<!$_W)(?:نهاية|آخر|end\\s+of)\\s+(?:(السنة|هالسنة|this\\s+year|the\\s+year)|'
    '(الشهر|هالشهر|this\\s+month|the\\s+month)|(\\d{4})(?!\\d)|($_monthAlt)(?!$_W)(?:\\s+(\\d{4})(?!\\d))?)');

final RegExp _tA = _re('(?<![\\d:/])(?:(?:ب?الساعة|at)\\s*)?(\\d{1,2}):(\\d{2})(?!\\d)(?:\\s*(?:في\\s+)?($_perAll)(?!$_W))?');
final RegExp _tB = _re('(?<!$_W)ب?الساعة\\s*$_h$_frac(?:\\s*(?:في\\s+)?($_perAll)(?!$_W))?');
final RegExp _tC = _re('(?<![$_wc:/.])$_h$_frac\\s*(?:في\\s+)?($_perAll)(?!$_W)');
final RegExp _tD = _re('(?<![a-z])at\\s+(\\d{1,2})(?!\\d)(?::(\\d{2}))?(?:\\s*($_perAll)(?![a-z]))?');
final RegExp _tRange = _re('(?<!$_W)(?:من|from|between|بين)\\s*(?:ب?الساعة\\s*)?$_h(?::(\\d{2}))?$_frac(?:\\s*($_perAll)(?!$_W))?'
    '\\s*(?:الى|إلى|لين|لحد|حتى|ل|\\-|–|to|until|till|and|و)\\s*(?:ب?الساعة\\s*)?$_h(?::(\\d{2}))?$_frac(?:\\s*($_perAll)(?!$_W))?');
final RegExp _rangeGap = _re('^\\s*(?:الى|إلى|لين|لحد|حتى|ل|\\-|–|to|until|till)\\s*\$');
final RegExp _rangeFrom = _re('(?:من|from|between|بين)\\s*\$');
final RegExp _prayerRe = _re('(?<!$_W)(بعد|قبل)\\s+(?:صلاة\\s+)?(الفجر|الظهر|العصر|المغرب|العشاء|العشا)(?!$_W)');
final RegExp _daypartRe = _re('(?<!$_W)(?:في\\s+|ب)?(${_alt(_daypartRaw.keys)})(?!$_W)');
final RegExp _locationRe = _re('(?:(?<!$_W)(?:المكان|الموقع|location|place)\\s*[:：]|@|📍)\\s*');

// ---------------------------------------------------------------------------
// Parser

class _DateHit {
  final Day day;
  final Day? alt;
  final bool hadYear;
  _DateHit(this.day, this.alt, this.hadYear);
}

Day? _mk(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (m < 1 || m > 12 || d < 1 || d > Day.daysInMonthOf(y, m)) return null;
  return Day(y, m, d);
}

/// Fills in a missing year: this year, or next year if the date has passed.
Day? _withYear(int m, int d, int? y, Day today) {
  if (y != null) return _mk(y, m, d);
  final thisYear = _mk(today.year, m, d);
  if (thisYear != null && !thisYear.isBefore(today)) return thisYear;
  return _mk(today.year + 1, m, d) ?? thisYear;
}

class CaptureParser {
  final DateTime now;
  CaptureParser(this.now);

  Day get today => Day.fromDateTime(now);
  int get nowMin => now.hour * 60 + now.minute;

  _DateHit? _dateAt(_Ctx c, Match mm, RegExp which) {
    final today = this.today;
    if (identical(which, _dIso)) {
      final d = _mk(int.parse(mm.group(1)!), int.parse(mm.group(2)!), int.parse(mm.group(3)!));
      return d == null ? null : _DateHit(d, null, true);
    }
    if (identical(which, _dNum) || identical(which, _dNumDash)) {
      final a = int.parse(mm.group(1)!);
      final b = int.parse(mm.group(2)!);
      final y = mm.group(3) == null ? null : int.parse(mm.group(3)!);
      if (a > 12 && b <= 12) {
        final d = _withYear(b, a, y, today);
        return d == null ? null : _DateHit(d, null, y != null);
      }
      if (b > 12 && a <= 12) {
        final d = _withYear(a, b, y, today);
        return d == null ? null : _DateHit(d, null, y != null);
      }
      final d = _withYear(b, a, y, today); // day/month (Arabic convention)
      if (d == null) return null;
      final alt = a == b ? null : _withYear(a, b, y, today);
      return _DateHit(d, alt, y != null);
    }
    if (identical(which, _dDayMonth) || identical(which, _dShahr)) {
      final day = int.parse(mm.group(1)!);
      final mon = identical(which, _dShahr) ? int.parse(mm.group(2)!) : _monthOf(mm.group(2)!);
      if (mon == null) return null;
      final y = mm.group(3) == null ? null : int.parse(mm.group(3)!);
      final d = _withYear(mon, day, y, today);
      return d == null ? null : _DateHit(d, null, y != null);
    }
    if (identical(which, _dMonthDay)) {
      final mon = _monthOf(mm.group(1)!);
      if (mon == null) return null;
      final y = mm.group(3) == null ? null : int.parse(mm.group(3)!);
      final d = _withYear(mon, int.parse(mm.group(2)!), y, today);
      return d == null ? null : _DateHit(d, null, y != null);
    }
    if (identical(which, _dEndOf)) {
      if (mm.group(1) != null) return _DateHit(Day(today.year, 12, 31), null, true);
      if (mm.group(2) != null) return _DateHit(Day(today.year, today.month, today.daysInMonth), null, true);
      if (mm.group(3) != null) return _DateHit(Day(int.parse(mm.group(3)!), 12, 31), null, true);
      final mon = _monthOf(mm.group(4)!);
      if (mon == null) return null;
      var y = mm.group(5) == null ? today.year : int.parse(mm.group(5)!);
      if (mm.group(5) == null && Day(y, mon, Day.daysInMonthOf(y, mon)).isBefore(today)) y++;
      return _DateHit(Day(y, mon, Day.daysInMonthOf(y, mon)), null, true);
    }
    return null;
  }

  static final List<RegExp> _dateRes = [_dEndOf, _dIso, _dDayMonth, _dMonthDay, _dShahr, _dNum, _dNumDash];

  CaptureDraft parse(String input) {
    final norm = normalizeText(input);
    final c = _Ctx(norm.text, norm.match);
    final m = c.m;
    final draft = CaptureDraft();
    final today = this.today;

    // 1. Task words at the start.
    final cue = _taskCue.matchAsPrefix(m);
    if (cue != null && cue.end > 0) {
      c.claim(0, cue.end);
      draft.kind = CaptureKind.task;
      draft.kindFromWords = true;
    }

    // 1b. Repeating during the day: "كل ساعة", "كل 30 دقيقة", "every 2 hours".
    for (final mm in _everyInterval.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      int? minutes;
      if (mm.group(3) != null) {
        final w = mm.group(3)!;
        minutes = w.contains('ساعتين') || w.contains('other')
            ? 120
            : w.contains('نص') || w.contains('half')
                ? 30
                : w.contains('ربع')
                    ? 15
                    : 60;
      } else {
        final n = _numOf(mm.group(1));
        final unit = mm.group(2)!;
        if (n != null) minutes = (unit.startsWith('ساع') || unit.startsWith('hour')) ? n * 60 : n;
      }
      if (minutes == null || minutes < 5 || minutes > 720) continue;
      draft.intervalMin = minutes;
      draft.kind = CaptureKind.reminder;
      c.claim(mm.start, mm.end);
      break;
    }

    // 2. Recurrence end: "إلى نهاية 2030", "حتى 31 ديسمبر", "10 مرات".
    Day? until;
    int? count;
    _Span? endSpan;
    for (final p in _untilPrefix.allMatches(m)) {
      if (!c.free(p.start, p.end)) continue;
      for (final re in _dateRes) {
        final mm = re.matchAsPrefix(m, p.end);
        if (mm == null || !c.free(mm.start, mm.end)) continue;
        final hit = _dateAt(c, mm, re);
        if (hit == null) continue;
        until = hit.day;
        c.claim(p.start, mm.end);
        endSpan = _Span(p.start, mm.end);
        break;
      }
      if (until != null) break;
    }
    for (final mm in _countRe.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      final n = _numOf(mm.group(1));
      if (n == null || n < 1) continue;
      count = n;
      c.claim(mm.start, mm.end);
      endSpan ??= _Span(mm.start, mm.end);
      break;
    }

    // 3. Duration ("لمدة ساعتين") or a span ending a repetition ("لمدة 3 شهور").
    _Span? spanEnd;
    int? spanDays;
    int? spanMonths;
    for (final p in _forPrefix.allMatches(m)) {
      if (!c.free(p.start, p.end)) continue;
      var done = false;
      for (final f in _durFixed) {
        final mm = f.key.matchAsPrefix(m, p.end);
        if (mm != null && c.free(mm.start, mm.end)) {
          draft.durationMin = f.value;
          c.claim(p.start, mm.end);
          done = true;
          break;
        }
      }
      if (done) break;
      final h = _durHours.matchAsPrefix(m, p.end);
      if (h != null && c.free(h.start, h.end)) {
        double hours;
        if (h.group(3) != null) {
          hours = 2;
        } else if (h.group(4) != null) {
          hours = 1;
        } else {
          final unit = _fold(h.group(2)!);
          final raw = h.group(1)!.replaceAll(',', '.');
          hours = (double.tryParse(raw) ?? (_numOf(raw) ?? 1).toDouble()) * (unit == 'ساعتين' ? 2 : 1);
        }
        var minutes = (hours * 60).round();
        final fr = h.group(5);
        if (fr != null) {
          final f = _fold(fr);
          if (f.contains('نص') || f.contains('half')) {
            minutes += 30;
          } else if (f.contains('ربع')) {
            minutes += 15;
          } else if (f.contains('ثلث')) {
            minutes += 20;
          }
        }
        if (minutes > 0 && minutes <= 24 * 60) {
          draft.durationMin = minutes;
          c.claim(p.start, h.end);
          break;
        }
      }
      final mi = _durMinutes.matchAsPrefix(m, p.end);
      if (mi != null && c.free(mi.start, mi.end)) {
        final n = mi.group(3) != null ? 2 : _numOf(mi.group(1));
        if (n != null && n > 0 && n <= 24 * 60) {
          draft.durationMin = n;
          c.claim(p.start, mi.end);
          break;
        }
      }
      final sp = _spanRe.matchAsPrefix(m, p.end);
      if (sp != null && c.free(sp.start, sp.end)) {
        final unit = _fold(sp.group(2)!);
        var n = _numOf(sp.group(1)) ?? 1;
        if (unit.endsWith('ين') && sp.group(1) == null) n = 2; // يومين، أسبوعين، شهرين، سنتين
        if (unit.startsWith('يوم') || unit.startsWith('ايام') || unit.startsWith('day')) {
          spanDays = n;
        } else if (unit.startsWith('اسب') || unit.startsWith('week')) {
          spanDays = n * 7;
        } else if (unit.startsWith('شه') || unit.startsWith('اشهر') || unit.startsWith('month')) {
          spanMonths = n;
        } else {
          spanMonths = n * 12;
        }
        c.claim(p.start, sp.end);
        spanEnd = _Span(p.start, sp.end);
        break;
      }
    }

    // 4. Repetition: "كل يوم", "كل أسبوعين", "يومياً", "every week".
    RecurrenceSpec? rec;
    _Span? recSpan;
    const freqs = RecurFreq.values;
    void tryBodies(RegExp prefix, List<MapEntry<RegExp, List<int>>> bodies) {
      if (rec != null) return;
      for (final p in prefix.allMatches(m)) {
        if (!c.free(p.start, p.end)) continue;
        for (final b in bodies) {
          final mm = b.key.matchAsPrefix(m, p.end);
          if (mm == null || !c.free(mm.start, mm.end)) continue;
          final interval = b.value[1] == -1 ? (_numOf(mm.group(1)) ?? 0) : b.value[1];
          if (interval < 1 || interval > 99) continue;
          rec = RecurrenceSpec(freqs[b.value[0]], interval: interval);
          c.claim(p.start, mm.end);
          recSpan = _Span(p.start, mm.end);
          return;
        }
      }
    }

    tryBodies(_kulPrefix, _kulBodies);
    tryBodies(_everyPrefix, _everyBodies);
    if (rec == null) {
      for (final mm in _adverbRe.allMatches(m)) {
        if (!c.free(mm.start, mm.end)) continue;
        final w = mm.group(1)!;
        final f = w.startsWith('يوم') || w.startsWith('daily') || w == 'everyday'
            ? RecurFreq.daily
            : (w.startsWith('اسب') || w == 'weekly')
                ? RecurFreq.weekly
                : (w.startsWith('شهر') || w == 'monthly')
                    ? RecurFreq.monthly
                    : RecurFreq.yearly;
        rec = RecurrenceSpec(f);
        c.claim(mm.start, mm.end);
        recSpan = _Span(mm.start, mm.end);
        break;
      }
    }

    // 5. Weekdays, alone or in groups ("الأحد والثلاثاء والخميس").
    final wd = <({int s, int e, int idx, bool plural})>[];
    for (final mm in _arWeekdayRe.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      final stem = mm.group(4)!;
      final art = mm.group(3);
      final hasArticle = mm.group(1) != null || art == 'ال' || art == 'هال' || (art == 'ل' && mm.group(2) == 'ل');
      final before = m.substring(0, mm.start);
      final kulBefore = RegExp(r'(?:كل|و|،|,)\s*$').hasMatch(before);
      if (_needsArticle.contains(stem) && !hasArticle && !kulBefore) continue;
      wd.add((s: mm.start, e: mm.end, idx: _arWd[stem]!, plural: false));
    }
    for (final mm in _enWeekdayRe.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      final w = mm.group(1)!;
      wd.add((s: mm.start, e: mm.end, idx: _enWeekdays[w]!, plural: w.length > 4 && w.endsWith('s') && w != 'tues' && w != 'thurs'));
    }
    wd.sort((a, b) => a.s.compareTo(b.s));
    final groups = <List<({int s, int e, int idx, bool plural})>>[];
    for (final t in wd) {
      if (groups.isNotEmpty && _groupGap.hasMatch(m.substring(groups.last.last.e, t.s))) {
        groups.last.add(t);
      } else {
        groups.add([t]);
      }
    }
    Day? date;
    Day? altDate;
    var tonightHint = false;
    for (final g in groups) {
      var mask = 0;
      for (final t in g) {
        mask |= 1 << t.idx;
      }
      final gs = g.first.s;
      final ge = g.last.e;
      final before = m.substring(0, gs);
      final kul = RegExp(_fold(r'(?:كل|every)\s+(?:يوم\s+|ليلة\s+|on\s+)?$')).firstMatch(before);
      final onPl = RegExp(r'on\s+$').firstMatch(before);
      if (kul != null && rec == null) {
        rec = RecurrenceSpec(RecurFreq.weekly, weekdayMask: mask);
        c.claim(kul.start, ge);
        recSpan = _Span(kul.start, ge);
        continue;
      }
      if (rec != null && rec!.freq == RecurFreq.weekly && rec!.weekdayMask == 0 && recSpan != null) {
        final gap = m.substring(recSpan!.e, gs);
        if (RegExp(_fold(r'^\s*(?:يوم|في|on|ايام)?\s*$')).hasMatch(gap)) {
          rec = rec!.copyWith(weekdayMask: mask);
          c.claim(recSpan!.e, ge);
          continue;
        }
      }
      if (rec == null && (g.length > 1 || g.any((t) => t.plural))) {
        rec = RecurrenceSpec(RecurFreq.weekly, weekdayMask: mask);
        if (g.length > 1 && !g.any((t) => t.plural)) draft.notes.add(CaptureNote.assumedWeekly);
        final st = onPl != null ? onPl.start : gs;
        c.claim(st, ge);
        recSpan = _Span(st, ge);
        continue;
      }
      if (g.length == 1 && date == null) {
        final t = g.first;
        var s = t.s;
        var e = t.e;
        var next = false;
        var past = false;
        final mod = _re('^\\s*(الجاي|الجاية|القادم|القادمة|اللي\\s+جاي|الماضي|اللي\\s+فات)(?!$_W)').firstMatch(m.substring(e));
        if (mod != null) {
          final w = mod.group(1)!;
          past = w.contains('ماضي') || w.contains('فات');
          next = !past;
          e += mod.end;
        }
        final enMod = RegExp(r'(next|this|last)\s+$').firstMatch(before);
        if (enMod != null) {
          next = enMod.group(1) == 'next';
          past = enMod.group(1) == 'last';
          s = enMod.start;
        }
        var diff = (t.idx - today.weekdayIndex + 7) % 7;
        if (next && diff == 0) diff = 7;
        if (past) diff = diff == 0 ? -7 : diff - 7;
        date = today.addDays(diff);
        c.claim(s, e);
      }
      // Further weekday groups stay in the text and are reported.
    }

    // 6. Relative and explicit dates.
    if (date == null) {
      for (final mm in _relDayRe.allMatches(m)) {
        if (!c.free(mm.start, mm.end)) continue;
        final w = mm.group(1)!;
        if (w.contains('بعد') || w.contains('عقب') || w.contains('after')) {
          date = today.addDays(2);
        } else if (w == 'اليوم' || w == 'today') {
          date = today;
        } else if (w == 'الليله' || w == 'tonight') {
          date = today;
          tonightHint = true;
        } else {
          date = today.addDays(1);
        }
        c.claim(mm.start, mm.end);
        break;
      }
    }
    if (date == null) {
      for (final mm in _afterNRe.allMatches(m)) {
        if (!c.free(mm.start, mm.end)) continue;
        int days;
        if (mm.group(3) != null) {
          final w = mm.group(3)!;
          days = w == 'يومين' ? 2 : (w == 'اسبوعين' ? 14 : 7);
        } else {
          final n = _numOf(mm.group(1)) ?? 1;
          final unit = mm.group(2)!;
          days = (unit.startsWith('اسب') || unit.startsWith('week')) ? n * 7 : n;
        }
        date = today.addDays(days);
        c.claim(mm.start, mm.end);
        break;
      }
    }
    if (date == null) {
      outer:
      for (final re in _dateRes) {
        for (final mm in re.allMatches(m)) {
          if (!c.free(mm.start, mm.end)) continue;
          final hit = _dateAt(c, mm, re);
          if (hit == null) continue;
          date = hit.day;
          altDate = hit.alt;
          c.claim(mm.start, mm.end);
          break outer;
        }
      }
    }

    // 7. Times.
    final hits = <_TimeHit>[];
    _TimeHit? mkTime(int s0, int e0, String? hS, String? mmS, String? frac, String? per) {
      final h0 = _numOf(hS);
      if (h0 == null || h0 > 24) return null;
      final minute = mmS == null ? 0 : int.parse(mmS);
      if (minute > 59) return null;
      var add = minute;
      var subtract = false;
      if (frac != null) {
        final f = _fold(frac);
        final minus = f.contains('الا');
        final v = f.contains('نص') || f.contains('half') ? 30 : (f.contains('ربع') ? 15 : 20);
        if (minus) {
          subtract = true;
          add -= v;
        } else {
          add += v;
        }
      }
      final h = h0 == 24 ? 0 : h0;
      if (per != null) {
        final hh = h <= 12 ? _applyPeriod(h, _periodKind(per)) : h;
        return _TimeHit(s0, e0, ((hh * 60 + add) % 1440 + 1440) % 1440, null, true);
      }
      if (h == 0 || h >= 12) {
        return _TimeHit(s0, e0, ((h * 60 + add) % 1440 + 1440) % 1440, null, false);
      }
      // 1..11 without صباحاً/مساءً: guess, keep the other reading.
      final effHour = subtract ? h - 1 : h;
      final guessPm = effHour >= 1 && effHour <= 6 || effHour == 0;
      final am = ((h * 60 + add) % 1440 + 1440) % 1440;
      final pm = (am + 720) % 1440;
      return _TimeHit(s0, e0, guessPm ? pm : am, guessPm ? am : pm, false);
    }

    void addTime(RegExpMatch mm, String? hS, String? mmS, String? frac, String? per) {
      final t = mkTime(mm.start, mm.end, hS, mmS, frac, per);
      if (t != null) hits.add(t);
    }

    // Start and end of a range; the start takes the end's half of the day
    // when it was written without one ("من 6 إلى 8 مساء").
    (int, int?, int, bool) rangeOf(_TimeHit a, _TimeHit b) {
      var s = a.min;
      int? altS = a.alt;
      var hasP = a.hasPeriod;
      var e = b.min;
      if (!a.hasPeriod && b.hasPeriod) {
        final sameHalf = (e >= 720) ? (a.min % 720) + 720 : a.min % 720;
        s = sameHalf < e ? sameHalf : (sameHalf - 720 >= 0 ? sameHalf - 720 : sameHalf);
        altS = null;
        hasP = true;
      }
      if (!b.hasPeriod) {
        final base = e % 720;
        final cands = [base, base + 720, base + 1440];
        e = cands.firstWhere((x) => x > s, orElse: () => base + 1440);
      } else if (e <= s) {
        e += 1440; // overnight
      }
      return (s, hasP ? null : (altS == null ? null : (s + 720) % 1440), e - s, hasP);
    }

    for (final mm in _tA.allMatches(m)) {
      addTime(mm, mm.group(1), mm.group(2), null, mm.group(3));
    }
    for (final mm in _tB.allMatches(m)) {
      addTime(mm, mm.group(1), null, mm.group(2), mm.group(3));
    }
    for (final mm in _tC.allMatches(m)) {
      addTime(mm, mm.group(1), null, mm.group(2), mm.group(3));
    }
    for (final mm in _tD.allMatches(m)) {
      addTime(mm, mm.group(1), mm.group(2), null, mm.group(3));
    }
    hits.sort((a, b) => a.s != b.s ? a.s.compareTo(b.s) : (b.e - b.s).compareTo(a.e - a.s));
    final picked = <_TimeHit>[];
    for (final h in hits) {
      if (!c.free(h.s, h.e)) continue;
      if (picked.any((p) => h.s < p.e && p.s < h.e)) continue;
      picked.add(h);
    }

    int? start;
    int? alt;
    var startHasPeriod = false;
    var rangeDone = false;
    for (final mm in _tRange.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      final a = mkTime(mm.start, mm.end, mm.group(1), mm.group(2), mm.group(3), mm.group(4));
      final b = mkTime(mm.start, mm.end, mm.group(5), mm.group(6), mm.group(7), mm.group(8));
      if (a == null || b == null) continue;
      final (rs, ra, rd, rp) = rangeOf(a, b);
      if (rd <= 0 || rd > 24 * 60) continue;
      start = rs;
      alt = ra;
      startHasPeriod = rp;
      draft.durationMin = rd;
      c.claim(mm.start, mm.end);
      rangeDone = true;
      break;
    }
    if (!rangeDone && picked.isNotEmpty) {
      final a = picked.first;
      start = a.min;
      alt = a.alt;
      startHasPeriod = a.hasPeriod;
      var claimFrom = a.s;
      var claimTo = a.e;
      if (picked.length > 1) {
        final b = picked[1];
        if (_rangeGap.hasMatch(m.substring(a.e, b.s))) {
          final (rs, ra, rd, rp) = rangeOf(a, b);
          start = rs;
          alt = ra;
          startHasPeriod = rp;
          draft.durationMin = rd;
          final fromM = _rangeFrom.firstMatch(m.substring(0, a.s));
          if (fromM != null) claimFrom = fromM.start;
          claimTo = b.e;
        }
      }
      c.claim(claimFrom, claimTo);
    }

    // Prayer-relative and parts of the day.
    var approx = false;
    for (final mm in _prayerRe.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      if (start == null) {
        final times = _prayer[_fold(mm.group(2)!)]!;
        start = mm.group(1) == 'قبل' ? times[0] : times[1];
        approx = true;
      }
      c.claim(mm.start, mm.end);
      break;
    }
    for (final mm in _daypartRe.allMatches(m)) {
      if (!c.free(mm.start, mm.end)) continue;
      final key = _fold(mm.group(1)!).replaceAll(RegExp(r'\s+'), ' ');
      if (start == null) {
        start = _daypart[key];
        approx = !_exactDayparts.contains(key);
        c.claim(mm.start, mm.end);
      } else if (alt != null) {
        // "بكرة الصبح الساعة 9": the part of the day settles AM/PM.
        final kind = _periodKind(key);
        final h = (start ~/ 60) % 12;
        final mins = start % 60;
        final resolved = _applyPeriod(h == 0 ? 12 : h, kind) * 60 + mins;
        start = resolved % 1440;
        alt = null;
        c.claim(mm.start, mm.end);
      } else {
        c.claim(mm.start, mm.end);
      }
      break;
    }
    if (alt != null && !startHasPeriod) {
      // Context hints: "الليلة", dinner, breakfast.
      final wantPm = tonightHint || RegExp(_fold('عشاء|dinner|العشا|سهرة')).hasMatch(m);
      final wantAm = RegExp(_fold('فطور|breakfast|الدوام')).hasMatch(m);
      final isPm = start! >= 720;
      if ((wantPm && !isPm) || (wantAm && isPm)) {
        final t = start;
        start = alt;
        alt = t;
      }
    }

    // 8. Explicit location ("المكان: …", "@ …").
    for (final p in _locationRe.allMatches(m)) {
      if (!c.free(p.start, p.end)) continue;
      var e = p.end;
      while (e < m.length && !c.used[e] && !'،,\n@'.contains(m[e])) {
        e++;
      }
      final loc = c.t.substring(p.end, e).trim();
      if (loc.isNotEmpty) {
        draft.location = loc;
        c.claim(p.start, e);
      }
      break;
    }

    // 9. Recurrence end and span.
    if (rec != null) {
      if (count != null) {
        rec = rec!.copyWith(count: count);
      } else if (until != null) {
        rec = rec!.copyWith(until: until);
      } else if (spanDays != null || spanMonths != null) {
        final base = date ?? today;
        final end = spanMonths != null ? base.addMonths(spanMonths).addDays(-1) : base.addDays(spanDays! - 1);
        rec = rec!.copyWith(until: end);
      }
    } else {
      // An end without a repetition is not applied: give the text back.
      if (endSpan != null) {
        c.release(endSpan.s, endSpan.e);
        draft.notes.add(CaptureNote.endWithoutRepeat);
      }
      if (spanEnd != null) {
        c.release(spanEnd.s, spanEnd.e);
        draft.notes.add(CaptureNote.endWithoutRepeat);
      }
    }

    // 10. Title and anything left that looks like an instruction.
    _leftover(c, draft);

    // 11. Kind, defaults and notes.
    if (draft.intervalMin != null) {
      // Repeating reminder: the time (or range) is the window of the day.
      draft.kind = CaptureKind.reminder;
      var from = start ?? 8 * 60;
      int to;
      if (start != null && draft.durationMin != null) {
        to = start + draft.durationMin!;
        if (to > 1439) to = 1439;
      } else {
        to = from < 22 * 60 ? 22 * 60 : 1439;
        draft.notes.add(CaptureNote.defaultWindow);
      }
      if (to < from) from = to;
      draft.startMin = from;
      draft.windowEndMin = to;
      draft.durationMin = null;
      draft.altStartMin = null;
      // Weekdays ("كل سبت وأحد كل ساعة") limit the days; anything else is daily.
      draft.recurrence = (rec != null && rec!.freq == RecurFreq.weekly)
          ? RecurrenceSpec(RecurFreq.weekly, weekdayMask: rec!.maskFor(today))
          : null;
      draft.date = null;
      if (approx) draft.notes.add(CaptureNote.approxTime);
      if (endSpan != null || spanEnd != null) {
        // Ends are not supported for these reminders; report them.
        if (endSpan != null) c.release(endSpan.s, endSpan.e);
        if (spanEnd != null) c.release(spanEnd.s, spanEnd.e);
        _leftover(c, draft..unparsed.clear());
        draft.notes.add(CaptureNote.endWithoutRepeat);
      }
      return draft;
    }
    if (!draft.kindFromWords) {
      draft.kind = (start != null || draft.durationMin != null || rec != null) ? CaptureKind.event : CaptureKind.task;
    }
    draft.startMin = start;
    draft.altStartMin = alt;
    if (alt != null) draft.notes.add(CaptureNote.ampmGuess);
    if (approx) draft.notes.add(CaptureNote.approxTime);
    draft.altDate = altDate;
    if (altDate != null) draft.notes.add(CaptureNote.dayMonthGuess);

    if (date == null && start != null && rec == null) {
      if (start > nowMin) {
        date = today;
      } else if (alt != null && alt > nowMin) {
        date = today;
        draft.startMin = alt;
        draft.altStartMin = start;
      } else {
        date = today.addDays(1);
        draft.notes.add(CaptureNote.assumedTomorrow);
      }
    }
    if (rec != null) {
      date = alignStart(rec!, date ?? today);
      if (rec!.freq == RecurFreq.monthly && date.day > 28) draft.notes.add(CaptureNote.skipsSomeDates);
      if (rec!.freq == RecurFreq.yearly && date.month == 2 && date.day == 29) {
        draft.notes.add(CaptureNote.skipsSomeDates);
      }
    }
    draft.date = date;
    draft.recurrence = rec;
    if (draft.kind == CaptureKind.event) {
      draft.date ??= today;
      if (draft.startMin != null && draft.durationMin == null) {
        draft.durationMin = 60;
        draft.notes.add(CaptureNote.defaultDuration);
      }
      if (draft.startMin == null) draft.notes.add(CaptureNote.noTimeAllDay);
    } else if (rec != null) {
      draft.notes.add(CaptureNote.taskCannotRepeat);
    }
    if (draft.date != null && draft.date!.isBefore(today)) draft.notes.add(CaptureNote.pastDate);
    return draft;
  }

  void _leftover(_Ctx c, CaptureDraft draft) {
    final parts = <String>[];
    var i = 0;
    final n = c.m.length;
    while (i < n) {
      if (c.used[i]) {
        i++;
        continue;
      }
      var j = i;
      while (j < n && !c.used[j]) {
        j++;
      }
      final seg = _cleanSegment(c.t.substring(i, j));
      if (seg.isNotEmpty) {
        parts.add(seg);
        if (_looksLikeInstruction(seg)) draft.unparsed.add(seg);
      }
      i = j;
    }
    draft.title = parts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static final RegExp _punct = RegExp(r'^[\s.,،؛;:!?؟\-–|()]+|[\s.,،؛;:!?؟\-–|()]+$');

  String _cleanSegment(String s) {
    var tokens = s.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    bool isFiller(String t) {
      final f = _fold(t.toLowerCase()).replaceAll(_punct, '');
      return f.isEmpty || _fillersF.contains(f);
    }

    while (tokens.isNotEmpty && isFiller(tokens.first)) {
      tokens = tokens.sublist(1);
    }
    while (tokens.isNotEmpty && isFiller(tokens.last)) {
      tokens = tokens.sublist(0, tokens.length - 1);
    }
    return tokens.join(' ').replaceAll(_punct, '').trim();
  }

  bool _looksLikeInstruction(String seg) {
    for (final raw in seg.split(RegExp(r'\s+'))) {
      final t = _fold(raw.toLowerCase()).replaceAll(_punct, '');
      if (t.isEmpty) continue;
      if (RegExp(r'^\d').hasMatch(t)) return true;
      if (_signals.contains(t)) return true;
      if (t.length > 2 && t.startsWith('و') && _signals.contains(t.substring(1))) return true;
      if (_months.containsKey(t) && t != 'may' && t != 'mar') return true;
      if (_enWeekdays.containsKey(t)) return true;
      final stem = t.startsWith('ال') ? t.substring(2) : t;
      if (t.startsWith('ال') && _arWd.containsKey(stem)) return true;
    }
    return false;
  }
}

/// Parses quick-capture text relative to [now].
CaptureDraft parseCapture(String input, {required DateTime now}) => CaptureParser(now).parse(input);
