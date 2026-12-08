import 'package:flutter/material.dart';

import '../../capture/recurrence.dart';
import '../../core/day.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../app_scope.dart';
import '../common.dart';

/// Result of the sheet: [spec] is null for "does not repeat".
class RecChoice {
  final RecurrenceSpec? spec;
  const RecChoice(this.spec);
}

enum _Kind { none, daily, weekly, biweekly, monthly, yearly }

enum _End { never, until, count }

/// Repetition picker limited to what the Android calendar handles natively.
Future<RecChoice?> showRecurrenceSheet(BuildContext context, RecurrenceSpec? current, Day start) {
  var kind = _Kind.none;
  var mask = 1 << start.weekdayIndex;
  var end = _End.never;
  Day? until;
  var count = 10;
  if (current != null) {
    switch (current.freq) {
      case RecurFreq.daily:
        kind = _Kind.daily;
        break;
      case RecurFreq.weekly:
        kind = current.interval == 2 ? _Kind.biweekly : _Kind.weekly;
        mask = current.maskFor(start);
        break;
      case RecurFreq.monthly:
        kind = _Kind.monthly;
        break;
      case RecurFreq.yearly:
        kind = _Kind.yearly;
        break;
    }
    if (current.count != null) {
      end = _End.count;
      count = current.count!;
    } else if (current.until != null) {
      end = _End.until;
      until = current.until;
    }
  }
  final weekStart = AppScope.read(context).settings.weekStart;

  return showModalBottomSheet<RecChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) {
        RecurrenceSpec? build() {
          RecurrenceSpec r;
          switch (kind) {
            case _Kind.none:
              return null;
            case _Kind.daily:
              r = const RecurrenceSpec(RecurFreq.daily);
              break;
            case _Kind.weekly:
              r = RecurrenceSpec(RecurFreq.weekly, weekdayMask: mask);
              break;
            case _Kind.biweekly:
              r = RecurrenceSpec(RecurFreq.weekly, interval: 2, weekdayMask: mask);
              break;
            case _Kind.monthly:
              r = const RecurrenceSpec(RecurFreq.monthly);
              break;
            case _Kind.yearly:
              r = const RecurrenceSpec(RecurFreq.yearly);
              break;
          }
          if (end == _End.until && until != null) r = r.copyWith(until: until);
          if (end == _End.count) r = r.copyWith(count: count);
          return r;
        }

        final labels = {
          _Kind.none: tr.noRepeat,
          _Kind.daily: tr.repeatDaily,
          _Kind.weekly: tr.repeatWeekly,
          _Kind.biweekly: tr.repeatBiweekly,
          _Kind.monthly: tr.repeatMonthly,
          _Kind.yearly: tr.repeatYearly,
        };
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr.repeat, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final k in _Kind.values)
                    ChoiceChip(label: Text(labels[k]!), selected: kind == k, onSelected: (_) => setSt(() => kind = k)),
                ]),
                if (kind == _Kind.weekly || kind == _Kind.biweekly) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (var i = 0; i < 7; i++)
                      Builder(builder: (_) {
                        final wd = (weekStart + i) % 7;
                        final on = (mask >> wd) & 1 == 1;
                        return FilterChip(
                          label: Text(weekdayName(wd, short: true)),
                          selected: on,
                          onSelected: (v) => setSt(() {
                            final next = v ? (mask | (1 << wd)) : (mask & ~(1 << wd));
                            if (next != 0) mask = next;
                          }),
                        );
                      }),
                  ]),
                ],
                if (kind != _Kind.none) ...[
                  const SizedBox(height: 16),
                  Text(tr.repeatEnds, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    ChoiceChip(label: Text(tr.endNever), selected: end == _End.never, onSelected: (_) => setSt(() => end = _End.never)),
                    ChoiceChip(
                      label: Text(end == _End.until && until != null ? tr.untilDate(formatDayShort(until!)) : tr.endOnDate),
                      selected: end == _End.until,
                      onSelected: (_) async {
                        final d = await pickDay(ctx, initial: until ?? start.addMonths(3), first: start);
                        if (d != null) {
                          setSt(() {
                            end = _End.until;
                            until = d;
                          });
                        }
                      },
                    ),
                    ChoiceChip(
                      label: Text(end == _End.count ? tr.timesN(count) : tr.endAfterCount),
                      selected: end == _End.count,
                      onSelected: (_) => setSt(() => end = _End.count),
                    ),
                  ]),
                  if (end == _End.count)
                    Row(children: [
                      IconButton(
                        onPressed: count > 1 ? () => setSt(() => count--) : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text('$count', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      IconButton(
                        onPressed: count < 365 ? () => setSt(() => count++) : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ]),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, RecChoice(build())),
                    child: Text(tr.done),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
