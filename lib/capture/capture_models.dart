import '../core/day.dart';
import 'recurrence.dart';

/// event: phone calendar appointment. task: Tarteeb task.
/// reminder: notification repeating during the day ("كل ساعة").
enum CaptureKind { event, task, reminder }

/// Things the parser assumed or could not decide. Each is shown to the person
/// before saving.
enum CaptureNote {
  /// Time given without صباحاً/مساءً; [CaptureDraft.altStartMin] holds the other reading.
  ampmGuess,

  /// "3/4" could be 3 April or 4 March; [CaptureDraft.altDate] holds the other reading.
  dayMonthGuess,

  /// Time derived from a prayer or a part of the day ("بعد العصر", "الصبح").
  approxTime,

  /// Several weekdays without "كل": assumed to repeat weekly.
  assumedWeekly,

  /// Time had already passed today, so tomorrow was assumed.
  assumedTomorrow,

  /// Event with a time but no length: one hour assumed.
  defaultDuration,

  /// Event with no time: saved as all-day unless a time is added.
  noTimeAllDay,

  /// Monthly on the 29th-31st or yearly on Feb 29: some months/years are skipped.
  skipsSomeDates,

  /// The date is in the past.
  pastDate,

  /// Tasks cannot repeat; switch to an appointment to keep the repetition.
  taskCannotRepeat,

  /// A recurrence end or count was given without a repetition.
  endWithoutRepeat,

  /// Repeating reminder without hours: 8:00 to 22:00 assumed.
  defaultWindow,
}

class CaptureDraft {
  CaptureKind kind;

  /// True when the kind came from words like "ذكرني" / "remind me".
  bool kindFromWords;
  String title;
  Day? date;

  /// Minutes after midnight.
  int? startMin;
  int? altStartMin;
  Day? altDate;
  int? durationMin;
  RecurrenceSpec? recurrence;

  /// Repeating reminder: minutes between notifications, and the last time of
  /// day (the first is [startMin]).
  int? intervalMin;
  int? windowEndMin;
  String location;

  /// Parts of the text that look like instructions but were not applied.
  List<String> unparsed;
  Set<CaptureNote> notes;

  CaptureDraft({
    this.kind = CaptureKind.event,
    this.kindFromWords = false,
    this.title = '',
    this.date,
    this.startMin,
    this.altStartMin,
    this.altDate,
    this.durationMin,
    this.recurrence,
    this.intervalMin,
    this.windowEndMin,
    this.location = '',
    List<String>? unparsed,
    Set<CaptureNote>? notes,
  })  : unparsed = unparsed ?? [],
        notes = notes ?? {};

  bool get hasTime => startMin != null;
  bool get isEmpty => title.isEmpty && date == null && startMin == null && recurrence == null;

  /// End minute for timed events (may exceed 1440 for overnight events).
  int? get endMin => (startMin == null || durationMin == null) ? null : startMin! + durationMin!;

  CaptureDraft copy() => CaptureDraft(
        kind: kind,
        kindFromWords: kindFromWords,
        title: title,
        date: date,
        startMin: startMin,
        altStartMin: altStartMin,
        altDate: altDate,
        durationMin: durationMin,
        recurrence: recurrence,
        intervalMin: intervalMin,
        windowEndMin: windowEndMin,
        location: location,
        unparsed: [...unparsed],
        notes: {...notes},
      );
}
