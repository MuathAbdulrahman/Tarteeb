// «أبي ساعتين فاضية بكرة»: questions about free time, answered from the
// phone calendar. Deterministic; no network.
import '../calendar/phone_calendar.dart';
import '../core/day.dart';
import '../core/text_normalizer.dart';
import '../domain/day_plan.dart';
import 'capture_models.dart';
import 'capture_parser.dart';

class FreeQuery {
  final Day from;
  final int days;
  final int minMinutes;

  /// Part of the day asked for (minutes after midnight), if any.
  final int? winStart;
  final int? winEnd;

  /// True when no day was named: today and the following days are searched.
  final bool anyDay;

  const FreeQuery({
    required this.from,
    required this.days,
    required this.minMinutes,
    this.winStart,
    this.winEnd,
    this.anyDay = false,
  });
}

class FreeSlot {
  final Day day;
  final int start;
  final int end;
  const FreeSlot(this.day, this.start, this.end);
  int get length => end - start;

  @override
  bool operator ==(Object o) => o is FreeSlot && o.day == day && o.start == start && o.end == end;
  @override
  int get hashCode => Object.hash(day, start, end);
  @override
  String toString() => 'FreeSlot($day ${start ~/ 60}:${start % 60}-${end ~/ 60}:${end % 60})';
}

final RegExp _cue = RegExp(
    r'(?<![ء-يa-z])(فاضي|فاضيه|فاضيين|فاضيات|فضي|فراغ|متفرغ|افضى|free\s+time|free\s+slots?|am\s+i\s+free|i\s+am\s+free|i.m\s+free|find\s+(?:me\s+)?(?:some\s+)?time)(?![ء-يa-z])');
final RegExp _week = RegExp(r'(?<![ء-يa-z])(الاسبوع|هالاسبوع|ذا\s+الاسبوع|this\s+week|the\s+week|next\s+few\s+days)(?![ء-يa-z])');

const Map<String, int> _numWords = {
  'وحده': 1, 'واحده': 1, 'ثلاث': 3, 'ثلاثه': 3, 'اربع': 4, 'اربعه': 4, 'خمس': 5, 'خمسه': 5, 'ست': 6, 'سته': 6,
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6,
};

/// Requested length in minutes, or null when none is named.
int? _length(String m) {
  final num = r'(\d+(?:[.,]5)?|' + _numWords.keys.join('|') + r')';
  double n(String s) => double.tryParse(s.replaceAll(',', '.')) ?? (_numWords[s] ?? 1).toDouble();
  var r = RegExp('$num\\s*(ساعات|ساعه|hours?|hrs?)').firstMatch(m);
  if (r != null) {
    var h = n(r.group(1)!) * 60;
    if (RegExp(r'^\s*(?:و\s*نص|and\s+a\s+half)').hasMatch(m.substring(r.end))) h += 30;
    return h.round();
  }
  if (RegExp(r'ساعتين\s*و\s*نص').hasMatch(m)) return 150;
  if (RegExp(r'ساعتين|ساعتان|two\s+hours').hasMatch(m)) return 120;
  if (RegExp(r'ساعه\s*و\s*نص|an?\s+hour\s+and\s+a\s+half|hour\s+and\s+a\s+half').hasMatch(m)) return 90;
  if (RegExp(r'نص\s*ساعه|half\s+an\s+hour').hasMatch(m)) return 30;
  if (RegExp(r'ربع\s*ساعه|quarter\s+of\s+an\s+hour').hasMatch(m)) return 15;
  r = RegExp('$num\\s*(دقيقه|دقايق|دقائق|minutes?|mins?)').firstMatch(m);
  if (r != null) return n(r.group(1)!).round();
  if (RegExp(r'(?<![ء-يa-z])(ساعه|an?\s+hour|one\s+hour)(?![ء-يa-z])').hasMatch(m)) return 60;
  return null;
}

/// Window for a part of the day, from the approximate time the parser gives.
(int, int)? _windowFor(int approx) {
  if (approx < 600) return (360, 720); // morning
  if (approx < 690) return (480, 720); // late morning
  if (approx < 900) return (690, 900); // noon
  if (approx < 1035) return (900, 1080); // afternoon (العصر)
  if (approx < 1200) return (1035, 1320); // evening
  return (1200, 1440); // night
}

/// Recognizes a free-time question; null for anything else.
FreeQuery? parseFreeQuery(String input, {required DateTime now}) {
  final m = normalizeText(input).match;
  if (!_cue.hasMatch(m)) return null;
  final today = Day.fromDateTime(now);
  final len = _length(m) ?? 60;
  final draft = parseCapture(input, now: now);
  int? ws;
  int? we;
  if (draft.startMin != null) {
    if (draft.notes.contains(CaptureNote.approxTime)) {
      final w = _windowFor(draft.startMin!);
      ws = w!.$1;
      we = w.$2;
    } else {
      // "بعد الساعة 4" / a clock time: from then on.
      ws = draft.startMin;
    }
  }
  if (_week.hasMatch(m)) {
    return FreeQuery(from: today, days: 7, minMinutes: len, winStart: ws, winEnd: we);
  }
  if (draft.date != null && !draft.notes.contains(CaptureNote.assumedTomorrow)) {
    final d = draft.date!.isBefore(today) ? today : draft.date!;
    return FreeQuery(from: d, days: 1, minMinutes: len, winStart: ws, winEnd: we);
  }
  return FreeQuery(from: today, days: 7, minMinutes: len, winStart: ws, winEnd: we, anyDay: true);
}

/// Free slots that fit [q], earliest first. Today's slots start after now.
List<FreeSlot> findFreeSlots(
  FreeQuery q,
  Iterable<PhoneEvent> events, {
  required DateTime now,
  int availStart = 8 * 60,
  int availEnd = 22 * 60,
  int max = 6,
  List<(int, int)> Function(Day day)? routineFor,
}) {
  final today = Day.fromDateTime(now);
  final nowMin = now.hour * 60 + now.minute;
  final out = <FreeSlot>[];
  for (var i = 0; i < q.days && out.length < max; i++) {
    final day = q.from.addDays(i);
    if (day.isBefore(today)) continue;
    // A named part of the day may reach outside the usual hours.
    var lo = availStart;
    var hi = availEnd;
    if (q.winStart != null) lo = q.winStart!;
    if (q.winEnd != null) hi = q.winEnd!;
    if (q.winStart != null && q.winEnd == null && hi <= lo) hi = 1440;
    final plan = buildDayPlan(day, events, const [], now: now, availStart: lo, availEnd: hi, minGap: 1, routineBusy: routineFor?.call(day) ?? const []);
    for (final (s0, e) in plan.free) {
      var s = s0;
      if (day == today) {
        final soon = ((nowMin + 14) ~/ 15) * 15;
        if (e <= soon) continue;
        if (s < soon) s = soon;
      }
      if (e - s >= q.minMinutes) out.add(FreeSlot(day, s, e));
      if (out.length >= max) break;
    }
  }
  return out;
}
