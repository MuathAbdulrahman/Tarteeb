import 'package:flutter/material.dart';

import '../../core/strings.dart';
import '../../platform/native_bridge.dart';
import '../app_scope.dart';
import '../common.dart';
import '../theme.dart';

/// Phone calendars: permission, which calendars are shown, and where new
/// appointments are saved.
class PhoneCalendarsScreen extends StatelessWidget {
  const PhoneCalendarsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = Palette.of(context);
    final shownIds = app.shownCalendars.map((c) => c.id).toSet();
    final granted = app.calRead == PermState.granted;
    final blocked = app.calRead == PermState.permanentlyDenied;

    return Scaffold(
      appBar: AppBar(title: Text(tr.phoneCalendars)),
      body: RefreshIndicator(
        onRefresh: () async {
          await app.refreshCalendars();
          await app.reloadEvents();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: Text(tr.phoneCalendarsIntro, style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.5)),
            ),
            if (!granted)
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(blocked ? tr.calendarDeniedBody : tr.calendarAccessExplain,
                      style: TextStyle(color: p.text, height: 1.45)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      if (blocked) {
                        await app.native.openAppSettings();
                      } else {
                        final ok = await app.requestCalendarAccess();
                        if (!ok && context.mounted) showInfoSnack(context, tr.permissionDenied);
                      }
                    },
                    icon: Icon(blocked ? Icons.settings_outlined : Icons.calendar_month),
                    label: Text(blocked ? tr.openAppSettings : tr.allowCalendar),
                  ),
                ]),
              ),
            if (granted && app.calendars.isEmpty)
              EmptyState(icon: Icons.event_busy, title: tr.noCalendarsFound, body: tr.noCalendarsFoundBody),
            if (granted && app.calendars.isNotEmpty) ...[
              SectionLabel(tr.showTheseCalendars),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final c in app.calendars)
                    CheckboxListTile(
                      value: shownIds.contains(c.id),
                      onChanged: (v) {
                        final next = {...shownIds};
                        v == true ? next.add(c.id) : next.remove(c.id);
                        app.setShownCalendars(next);
                      },
                      secondary: CircleAvatar(radius: 8, backgroundColor: Color((c.color & 0xFFFFFFFF) | 0xFF000000)),
                      title: Text(c.name),
                      subtitle: Text(
                        '${c.account}${c.writable ? '' : ' · ${tr.readOnly}'}',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ),
                ]),
              ),
              SectionLabel(tr.newAppointmentsGoTo),
              AppCard(
                padding: EdgeInsets.zero,
                child: app.writableCalendars.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(tr.noWritableCalendar, style: TextStyle(color: p.text)),
                      )
                    : RadioGroup<int>(
                        groupValue: app.defaultCalendar?.id,
                        onChanged: (v) {
                          if (v != null) app.setDefaultCalendar(v);
                        },
                        child: Column(children: [
                          for (final c in app.writableCalendars)
                            RadioListTile<int>(
                              value: c.id,
                              title: Text(c.name),
                              subtitle: Text(c.account, style: TextStyle(fontSize: 12, color: p.textMuted)),
                            ),
                        ]),
                      ),
              ),
              if (app.defaultCalendar == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(tr.chooseDefaultHint, style: TextStyle(fontSize: 12, color: p.warning)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Text(tr.calendarSafetyNote, style: TextStyle(fontSize: 12, color: p.textMuted, height: 1.5)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
