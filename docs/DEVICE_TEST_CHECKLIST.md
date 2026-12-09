# Device test checklist

Record pass/fail and the Android version / phone model.

## Install
- [ ] APK installs; app opens in Arabic, RTL layout, Tajawal font.
- [ ] First-launch dialog offers sample data; choosing "Start empty" shows empty states.
- [ ] Install a newer CI build over the old one: data is preserved.

## My Day (build 9+)
- [ ] Without calendar access: My Day shows the "connect your phone calendar" card; tasks and habits still show.
- [ ] After connecting: today's appointments appear in order; all-day ones at the top.
- [ ] "Now" and "Next" show the right appointment and a countdown that updates.
- [ ] Two overlapping appointments are tagged «متعارض» and counted in the summary.
- [ ] Free time ahead goes down as the day passes; the bar's red line sits at the current time.
- [ ] Tapping a free slot opens quick add with that day and time filled in.
- [ ] Today / Tomorrow / Week switch; tapping a day in Week opens that day.
- [ ] Settings → «ساعات يومك» changes the free-time window.
- [ ] Habit chips on My Day tick today's habit; long-press opens the habit.
- [ ] Middle «إضافة» button: «تكلّم» starts voice input; «اكتب» opens quick add.
- [ ] Tools → Reminders lists repeating, task and habit reminders.

## Phase 2 (build 10+)
- [ ] Quick add «أبي ساعتين فاضية بكرة» lists free times; tapping one opens quick add with that time; title by voice works.
- [ ] «متى فاضي الخميس العصر» only offers times between about 3 and 6 PM.
- [ ] «ذكرني أدفع الإيجار كل شهر 25 ديسمبر» saves a repeating task; ticking it adds next month's; unticking right away removes it again.
- [ ] Task editor → «التكرار» on a dated task; the card shows the repeat badge.
- [ ] Tools → Reminders → «ملخص يومك»: set the morning summary 2 minutes ahead; the notification lists today's appointments, free time and tasks.
- [ ] Evening summary describes tomorrow.
- [ ] Add the «ترتيب · يومي» widget: shows next appointment, free time, tasks; «تكلّم» opens voice quick add; «اكتب» opens quick add; tapping the card opens the app.
- [ ] Widget updates after completing a task in the app and after an appointment ends.

## Phase 3 (build 11+)
- [ ] Quick add «جوازي ينتهي 15 مارس 2027» → «لا يفوتك» card → saved; Tools → «لا يفوتك» shows days left.
- [ ] Set an item to expire in 8 days with "7 days before": reminder arrives tomorrow at 9:00.
- [ ] «جددته» moves the expiry date; «ما يحتاج تذكير بعد» stops reminders.
- [ ] «جهزني للسفر بكرة» → creates «جهّزني: سفر» due tomorrow with all items as subtasks.
- [ ] Edit / add a checklist in Tools → «جهّزني»; say «جهزني لـ<name>».
- [ ] «بانتظار رد أحمد على العرض الأحد» → task waiting on أحمد, follow-up Sunday; shows in «بانتظار» and on My Day that day.
- [ ] «تابعت» moves the follow-up 3 days; «وصل» completes it.
- [ ] Share a WhatsApp message → «أضف لترتيب» opens quick add with the text; select text in any app → «ترتيب» in the menu does the same.

## Tasks, calendar, habits
- [ ] Circle tap completes only; card tap opens details; undo works.
- [ ] Completing a task with open subtasks asks first.
- [ ] Task with due date ≠ follow-up date appears on both calendar days; same day → one card, two labels.
- [ ] Reminder fires at the set time; editing the time reschedules; completing cancels.
- [ ] Reminder still fires after reboot.
- [ ] Habit: cannot complete tomorrow; unscheduled days don't break the streak; changing the
      schedule keeps past history.
- [ ] Habit reminder does not fire after the habit is already done today.

## Settings & backup
- [ ] Export (tasks & habits only) → JSON saved via the system file picker; contains no transactions.
- [ ] Export with finance → asks for a password; file contains only an encrypted blob for finance.
- [ ] Restore → preview counts → confirm → data replaced.
- [ ] Restore with wrong password → error, nothing changed.
- [ ] Restore a random/invalid file → error, nothing changed.
- [ ] Delete financial data → transactions gone, tasks and habits intact.
- [ ] Dark mode, English language, large system font: screens remain usable.

## Quick add («فهمت») and phone calendar (build 5+)
- [ ] Tasks tab → «إضافة سريعة»: type «اجتماع بكرة الساعة 10 صباح لمدة ساعة» → preview shows tomorrow 10:00–11:00.
- [ ] «ذكرني أسدد الفاتورة الخميس» → type switches to مهمة; saving adds the task with Thursday's date.
- [ ] «النادي كل سبت الساعة 6 مساء لمدة ساعتين إلى نهاية 2030» → repeat shows «كل السبت · حتى 31 ديسمبر 2030».
- [ ] «اجتماع الساعة 3» → the «تقصد 3:00 ص؟» chip appears; tapping it switches the time.
- [ ] «النادي كل سبت لا يتكرر في رمضان» → orange «ما فهمت» box; save is blocked until the box is ticked.
- [ ] First appointment save asks for calendar permission, then asks which calendar (only writable ones listed).
- [ ] Saved appointment appears in Google/Samsung Calendar with the right time and repetition.
- [ ] Save the same appointment again → duplicate warning appears before anything is written.
- [ ] Appointment overlapping an existing one → conflict warning; «فاهم» then «احفظ رغم ذلك» saves.
- [ ] Calendar tab shows phone appointments (orange dot); tapping one → «عدّل أو ألغِ في التقويم» opens the calendar app's editor.
- [ ] Edit/delete an event in the calendar app, return to Tarteeb → the change shows (Tarteeb never edits it itself).
- [ ] Deny calendar permission → tasks and habits still work; calendar tab offers the button again.
- [ ] Settings → تقويم الجوال: untick a calendar → its events disappear; change the destination calendar.
- [ ] Airplane mode: quick add and saving to a phone (local or synced) calendar still work.
