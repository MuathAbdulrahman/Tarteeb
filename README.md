# Tarteeb — ترتيب

Offline Android day planner: **My Day** (phone calendar + tasks + free time), quick add by
typing or voice («فهمت»), **tasks**, **habits** and **reminders**.
Arabic (RTL) by default, English available. No account, backend, ads, analytics or cloud AI.

| | |
|---|---|
| Framework | Flutter (Dart) + native Kotlin for calendar, voice, reminders and files |
| Storage | SQLite (`tarteeb.db`); appointments stay in the phone's own calendar |
| Package id | `com.tarteeb.tarteeb` |

## Get the APK

### Option A — GitHub Actions (no tools needed)
1. Push this folder to a GitHub repository (private recommended).
2. The workflow `.github/workflows/build-apk.yml` runs on every push to `main`/`master`
   (or manually from the **Actions** tab → *Build APK* → *Run workflow*).
3. When it finishes, open the repo's **Releases** page on your phone, download
   `tarteeb-<n>.apk` (or `tarteeb-<n>-old-phones.apk` on older 32-bit phones), and allow
   installing from that source.

The workflow regenerates the standard Gradle scaffolding with `flutter create`, runs
`flutter analyze` and `flutter test`, then builds a release APK. Every build is signed
with the same key (`android/ci/debug.keystore`) so updates install over the previous
version without losing data. That key is for **personal sideloading only** — never use it
for a store release.

### Option B — build on your computer
Requirements: Flutter (stable), Android SDK, JDK 17.

```bash
cd tarteeb
flutter create --platforms=android --org com.tarteeb --project-name tarteeb .   # adds Gradle files, keeps existing ones
flutter pub get
flutter test
flutter build apk --release --split-per-abi
# APK: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```
To keep the same signature as CI builds: `cp android/ci/debug.keystore ~/.android/debug.keystore` before building.

Install on a connected phone: `flutter install` or `adb install -r build/app/outputs/flutter-apk/app-release.apk`.

## Project layout

```
lib/
  core/        Day (date-only type), strings (ar/en), formatting, text normalization
  capture/     «فهمت» parser: Arabic/English text → appointment, task or reminder
  calendar/    Phone calendar model, conflict checks, safe create-only writes
  domain/      Pure logic: day plan (busy/free/conflicts), tasks, habit streaks
  data/        SQLite schema, repositories, backups, demo data
  notifications/ Reminder planning (what should be scheduled)
  platform/    MethodChannel bridge to Kotlin
  state/       AppState controller
  ui/          My Day, Tools (tasks, month calendar, habits, reminders, settings), quick add
android/app/src/main/kotlin/com/tarteeb/tarteeb/
  MainActivity.kt      channel handlers: permissions, voice input, files
  CalendarBridge.kt    Calendar Provider: list, read instances, insert only
  Reminders.kt         AlarmManager reminders + boot/time-change receivers
  Notifications.kt     channels and notifications
test/          parser fixtures, day plan, domain rules, SQLite integration, full-app smoke test
docs/          plan, device test checklist
```

Tarteeb never edits or deletes existing calendar appointments; changes open the calendar
app's own editor.

### Sync with Google Calendar (optional)
Create a calendar named «ترتيب» in Google Calendar, then in Tarteeb: Settings → «مزامنة المهام والعادات»
→ choose it. Tasks and habits then sync both ways with that one calendar (through the phone's own
Google Calendar sync, no sign-in in Tarteeb):

- **Task** = a one-time event on its due date (all-day, or timed). `✓ ` before the title = done.
  Description = notes, alarm = reminder.
- **Habit** = an event repeating daily (`FREQ=DAILY`) or weekly on some days (`FREQ=WEEKLY;BYDAY=SU,TU,WE`).
  Start time = habit time, alarm = reminder.
- Other repeating rules are ignored. If both sides changed, the app's version wins.

Only events in the chosen calendar are ever changed or deleted (`CalendarSync.kt` checks each one);
every other calendar keeps the insert-only rule above.

More: [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) ·
[docs/DEVICE_TEST_CHECKLIST.md](docs/DEVICE_TEST_CHECKLIST.md)

## Fonts and assets
Tajawal (SIL Open Font License, `assets/fonts/OFL.txt`) is bundled. The app icon is original.
