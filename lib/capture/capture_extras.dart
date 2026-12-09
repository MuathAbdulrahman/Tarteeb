// Extra sentence types for quick add:
//   «جوازي ينتهي 15 مارس 2027»      → «لا يفوتك» (expiry / renewal)
//   «جهزني للسفر بكرة»               → «جهّزني» checklist
//   «بانتظار رد أحمد على العرض»      → task waiting on someone («بانتظار»)
import '../core/day.dart';
import '../core/text_normalizer.dart';
import '../data/extras_repo.dart';
import 'capture_models.dart';
import 'capture_parser.dart';

const String _l = r'ء-يa-z0-9';
RegExp _w(String body) => RegExp('(?<![$_l])(?:$body)(?![$_l])');

// ------------------------------------------------------------ «لا يفوتك»

final RegExp _expiryCue = _w(
    'ينتهي|تنتهي|ينتهى|انتهاء|انتهاءه|انتهاءها|تخلص\\s+صلاحيته|تخلص\\s+صلاحيتها|صلاحيته|صلاحيتها|صلاحيه|تجديد|اجدد|يتجدد|تتجدد|'
    'expires?|expiry|expiring|renew|renewal');

class DeadlineHit {
  final String title;
  final Day date;
  const DeadlineHit(this.title, this.date);
}

/// An expiry/renewal sentence with a date, or null.
DeadlineHit? detectDeadline(String input, {required DateTime now}) {
  final m = normalizeText(input).match;
  if (!_expiryCue.hasMatch(m)) return null;
  final d = parseCapture(input, now: now);
  if (d.date == null ||
      d.startMin != null ||
      d.recurrence != null ||
      d.intervalMin != null ||
      d.notes.contains(CaptureNote.assumedTomorrow)) {
    return null;
  }
  var title = d.title;
  // Drop the cue words and small joiners from the title.
  title = title
      .replaceAll(
          RegExp(
              r'(?<![ء-يA-Za-z])(ينتهي|تنتهي|ينتهى|انتهاء|إنتهاء|انتهاءه|انتهاءها|تخلص|صلاحيته|صلاحيتها|صلاحية|تجديد|أجدد|اجدد|يتجدد|تتجدد|في|يوم|بتاريخ|تاريخ|expires?|expiry|expiring|renew|renewal|on)(?![ء-يA-Za-z])',
              caseSensitive: false),
          ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (title.isEmpty) return null;
  return DeadlineHit(title, d.date!);
}

// ------------------------------------------------------------ «جهّزني»

final RegExp _prepCue = _w('جهزني|جهز\\s*لي|جهزلي|حضرني|حضر\\s*لي|جهز\\s+قائمه|prepare\\s+me|get\\s+me\\s+ready|pack\\s+for|packing\\s+list');

class TemplateHit {
  /// Null when the cue was heard but no template name matched.
  final ChecklistTemplate? template;
  final Day? date;
  const TemplateHit(this.template, this.date);
}

String _key(String s) => foldForMatchText(s).replaceAll(RegExp(r'^(ال|لل|ل)'), '');

/// Folded, lowercased text for loose name matching.
String foldForMatchText(String s) => normalizeText(s).match.trim();

TemplateHit? detectTemplate(String input, List<ChecklistTemplate> templates, {required DateTime now}) {
  final m = normalizeText(input).match;
  if (!_prepCue.hasMatch(m)) return null;
  final d = parseCapture(input, now: now);
  final words = m.split(RegExp(r'[^ء-يa-z0-9]+')).where((w) => w.isNotEmpty).map(_key).toSet();
  ChecklistTemplate? best;
  var bestScore = 0;
  for (final t in templates) {
    // Any word of the template's name ("كشتة / رحلة بر") heard in the sentence.
    final parts = foldForMatchText(t.name).split(RegExp(r'[^ء-يa-z0-9]+')).where((w) => w.length >= 2).map(_key);
    var score = 0;
    for (final p in parts) {
      if (words.contains(p)) score += p.length;
    }
    if (score > bestScore) {
      bestScore = score;
      best = t;
    }
  }
  return TemplateHit(best, d.notes.contains(CaptureNote.assumedTomorrow) ? null : d.date);
}

// ------------------------------------------------------------ «بانتظار»

final RegExp _waitCue = RegExp(
    r'^\s*(?:انا\s+)?(?:بانتظار|بانتظر|انتظر|انتظار|منتظر|استنى|استناء|waiting\s+(?:for|on)|wait\s+for)(?![ء-يa-z])\s*');

class WaitingHit {
  /// Who it depends on ('' when not clear).
  final String person;
  const WaitingHit(this.person);
}

/// "بانتظار رد أحمد على العرض" → person «أحمد».
WaitingHit? detectWaiting(String input) {
  final norm = normalizeText(input);
  final cue = _waitCue.firstMatch(norm.match);
  if (cue == null) return null;
  // Work on the display text (same length as the match text) to keep the
  // person's name as written.
  final rest = norm.text.substring(cue.end).trim();
  final restM = norm.match.substring(cue.end).trim();
  final tokens = rest.split(RegExp(r'\s+'));
  final tokensM = restM.split(RegExp(r'\s+'));
  const nouns = {
    'رد', 'الرد', 'ردود', 'جواب', 'الجواب', 'موافقه', 'الموافقه', 'اعتماد', 'الاعتماد', 'توقيع', 'التوقيع', 'تحويل',
    'التحويل', 'ايميل', 'الايميل', 'رساله', 'الرساله', 'اتصال', 'الاتصال', 'قرار', 'القرار', 'شغل', 'ملف', 'الملف',
    'reply', 'answer', 'approval', 'email', 'call', 'a', 'an', 'the',
  };
  const joiners = {'من', 'from'};
  const stops = {'علي', 'عند', 'عشان', 'لين', 'to', 'on', 'about', 'for'};
  String shown(int i) => i >= tokens.length ? '' : tokens[i].replaceAll(RegExp(r'[،,.:؟?!]+$'), '');
  for (var i = 0; i < tokensM.length && i < 4; i++) {
    final t = tokensM[i];
    if (t.isEmpty || stops.contains(t)) break;
    if (nouns.contains(t) || joiners.contains(t)) continue;
    final prev = i > 0 ? tokensM[i - 1] : '';
    if (i == 0 || nouns.contains(prev) || joiners.contains(prev)) {
      final name = shown(i);
      if (name.isNotEmpty) return WaitingHit(name);
    }
    break;
  }
  return const WaitingHit('');
}
