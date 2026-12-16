import '../capture/capture_models.dart';
import '../capture/recurrence.dart';
import 'format.dart';
import '../domain/habit_logic.dart';
import '../domain/task_logic.dart';
import '../domain/task_models.dart';

/// Current UI strings.
S get tr => S.current;

/// All user-facing strings, Arabic (default) and English.
class S {
  final bool isArabic;
  const S._(this.isArabic);

  static S current = const S._(true);
  static void setLanguage(String code) => current = S._(code != 'en');

  String _t(String ar, String en) => isArabic ? ar : en;

  // ---- general ----
  String get add => _t('إضافة', 'Add');
  String get all => _t('الكل', 'All');
  String get allow => _t('سماح', 'Allow');
  String get cancel => _t('إلغاء', 'Cancel');
  String get clear => _t('مسح', 'Clear');
  String get close => _t('إغلاق', 'Close');
  String get collapse => _t('طي', 'Collapse');
  String get expand => _t('توسيع', 'Expand');
  String get color => _t('اللون', 'Color');
  String get confirm => _t('تأكيد', 'Confirm');
  String get continueLabel => _t('متابعة', 'Continue');
  String get delete => _t('حذف', 'Delete');
  String get done => _t('تم', 'Done');
  String get edit => _t('تعديل', 'Edit');
  String get enable => _t('تفعيل', 'Enable');
  String get ignore => _t('تجاهل', 'Ignore');
  String get name => _t('الاسم', 'Name');
  String get none => _t('لا يوجد', 'None');
  String get notSet => _t('غير محدد', 'Not set');
  String get remove => _t('إزالة', 'Remove');
  String get restore => _t('استعادة', 'Restore');
  String get save => _t('حفظ', 'Save');
  String get search => _t('بحث', 'Search');
  String get showAll => _t('عرض الكل', 'Show all');
  String get undo => _t('تراجع', 'Undo');
  String get viewAll => _t('عرض الكل', 'View all');
  String get yes => _t('نعم', 'Yes');
  String get today => _t('اليوم', 'Today');
  String get date => _t('التاريخ', 'Date');
  String get time => _t('الوقت', 'Time');
  String get openAppSettings => _t('إعدادات التطبيق', 'App settings');
  String get permissionDenied => _t('لم يتم منح الإذن', 'Permission not granted');
  String get eventsLoadFailed => _t('تعذّر قراءة التقويم الآن؛ اسحب للأسفل للتحديث.', 'Could not read the calendar right now; pull down to refresh.');
  String get tomorrow => _t('غداً', 'Tomorrow');
  String get yesterday => _t('أمس', 'Yesterday');
  String get listSeparator => _t('، ', ', ');
  String get icon => _t('الأيقونة', 'Icon');

  // ---- tabs ----
  String get tabTasks => _t('المهام', 'Tasks');
  String get tabCalendar => _t('التقويم', 'Calendar');
  String get tabHabits => _t('العادات', 'Habits');
  String get tabSettings => _t('الإعدادات', 'Settings');
  String get tabMyDay => _t('يومي', 'My day');
  String get tabTools => _t('أدواتي', 'Tools');

  // ---- my day ----
  String get thisWeek => _t('الأسبوع', 'Week');
  String get nowLabel => _t('الحين', 'Now');
  String get nextLabel => _t('التالي', 'Next');
  String startsIn(int minutes) => _t('يبدأ بعد ${durationText(minutes)}', 'Starts in ${durationText(minutes)}');
  String endsIn(int minutes) => _t('ينتهي بعد ${durationText(minutes)}', 'Ends in ${durationText(minutes)}');
  String durationText(int m) {
    final h = m ~/ 60;
    final r = m % 60;
    if (isArabic) {
      String hours(int n) => n == 1 ? 'ساعة' : n == 2 ? 'ساعتين' : '$n ساعات';
      String mins(int n) => n == 1 ? 'دقيقة' : n == 2 ? 'دقيقتين' : (n <= 10 ? '$n دقائق' : '$n دقيقة');
      if (h == 0) return mins(r);
      if (r == 0) return hours(h);
      if (r == 30) return '${hours(h)} ونص';
      return '${hours(h)} و${mins(r)}';
    }
    if (h == 0) return '$r min';
    if (r == 0) return '$h h';
    return '$h h $r min';
  }

  String get freeTime => _t('وقت فاضي', 'Free time');
  String get busyTime => _t('مشغول', 'Busy');
  String freeAhead(int m) => _t('باقي لك ${durationText(m)} فاضية', '${durationText(m)} free ahead');
  String freeOfTotal(int m) => _t('من أصل ${durationText(m)}', 'of ${durationText(m)} today');
  String conflictsCount(int n) =>
      _t(n == 1 ? 'تعارض واحد بين المواعيد' : '$n تعارضات بين المواعيد', n == 1 ? '1 overlap' : '$n overlaps');
  String get conflictTag => _t('متعارض', 'Overlaps');
  String get agenda => _t('الجدول', 'Agenda');
  String get freeSlots => _t('أوقات فاضية', 'Free slots');
  String get tapSlotToAdd => _t('اضغط على وقت لإضافة موعد فيه', 'Tap a slot to add something there');
  String get dayEmptyTitle => _t('يومك فاضي', 'Nothing planned');
  String get dayEmptyBody => _t('ما فيه مواعيد ولا مهام لهذا اليوم.', 'No appointments or tasks for this day.');
  String get overdueTasks => _t('مهام متأخرة', 'Overdue');
  String get dueTasks => _t('مهام اليوم', 'Tasks for the day');
  String tasksProgress(int done, int total) => _t('أنجزت $done من $total', '$done of $total done');
  String get habitsToday => _t('عادات اليوم', 'Habits today');
  String get calendarCardTitle => _t('اربط تقويم جوالك', 'Connect your phone calendar');
  String get calendarCardBody => _t(
      'عشان يطلع لك يومك كامل: مواعيدك، تعارضاتها، ووقتك الفاضي. ترتيب يقرأ التقويم ولا يعدّل مواعيدك أبداً.',
      'To see your whole day: appointments, overlaps and free time. Tarteeb reads your calendar and never changes your appointments.');
  String get connect => _t('ربط', 'Connect');
  String get allDayLabel => _t('طوال اليوم', 'All day');
  String get weekTitle => _t('أسبوعك', 'Your week');
  String weekDaySummary(int events, int tasks) => _t(
      [if (events > 0) '$events موعد', if (tasks > 0) '$tasks مهمة'].join(' · '),
      [if (events > 0) '$events appt', if (tasks > 0) '$tasks tasks'].join(' · '));
  String get speak => _t('تكلّم', 'Speak');
  String get write => _t('اكتب', 'Type');
  String get newHabitShort => _t('عادة جديدة', 'New habit');
  String get newTaskFull => _t('مهمة بالتفاصيل', 'Detailed task');

  // ---- tools ----
  String get allTasks => _t('كل المهام', 'All tasks');
  String get allTasksHint => _t('القائمة الكاملة والتصنيفات', 'Full list and categories');
  String get monthCalendar => _t('التقويم الشهري', 'Month calendar');
  String get monthCalendarHint => _t('الشهر كامل مع مواعيدك ومهامك', 'The whole month with appointments and tasks');
  String get habitsHint => _t('عاداتك اليومية والأسبوعية', 'Daily and weekly habits');
  String get remindersTitle => _t('التذكيرات', 'Reminders');
  String get remindersHint => _t('كل التذكيرات في مكان واحد', 'Every reminder in one place');
  String get settingsHint => _t('التقاويم والنسخ الاحتياطي والمظهر', 'Calendars, backup and appearance');
  String get availabilityHours => _t('ساعات يومك', 'Your day hours');
  String get availabilityHint =>
      _t('يُحسب الوقت الفاضي داخل هذه الساعات', 'Free time is counted within these hours');
  String availabilityRange(String a, String b) => _t('من $a إلى $b', '$a – $b');
  String get fromLabel => _t('من', 'From');
  String get toLabel => _t('إلى', 'To');
  String get calSync => _t('مزامنة المهام والعادات', 'Sync tasks and habits');
  String get calSyncOff => _t('متوقفة', 'Off');
  String calSyncWith(String name) => _t('مع تقويم «$name»', 'With the «$name» calendar');
  String calSyncLast(String time) => _t('آخر مزامنة $time', 'Last synced $time');
  String get calSyncFailed => _t('تعذرت المزامنة الأخيرة، بنحاول مرة ثانية', 'The last sync failed; it will try again');
  String get calSyncHint => _t(
      'أنشئ في Google Calendar تقويماً باسم «ترتيب» ثم اختره هنا. المهام والعادات تنتقل بين التطبيق وهذا التقويم في الاتجاهين، وأي تقويم آخر يبقى للقراءة فقط.',
      'Create a calendar named «Tarteeb» in Google Calendar, then choose it here. Tasks and habits go both ways between the app and that calendar; every other calendar stays read only.');
  String get calSyncRules => _t(
      'مهمة = موعد مرة واحدة (علامة ✓ قبل العنوان = منجزة). عادة = موعد متكرر يومياً أو أسبوعياً.',
      'Task = a one-time event ("✓ " before the title = done). Habit = an event repeating daily or weekly.');
  String get calSyncStop => _t('إيقاف المزامنة', 'Stop syncing');
  String get calSyncNow => _t('زامن الآن', 'Sync now');
  String get calSyncNeedsWrite =>
      _t('المزامنة تحتاج إذن قراءة وكتابة التقويم.', 'Syncing needs permission to read and write the calendar.');
  String get calSyncNoCalendars => _t('ما فيه تقاويم قابلة للكتابة في الجوال.', 'No writable calendars on this phone.');
  String get workHours => _t('ساعات الدوام', 'Work hours');
  String get workHoursHint => _t('تُحسب وقت مشغول في أيام الدوام', 'Counted as busy time on work days');
  String get workHoursOff => _t('بدون دوام', 'No work hours');
  String get workDays => _t('أيام الدوام', 'Work days');
  String get clearWork => _t('إلغاء الدوام', 'Remove work hours');
  String get endBeforeStart => _t('وقت النهاية لازم يكون بعد البداية', 'The end must be after the start');

  // ---- reminders screen ----
  String get taskReminders => _t('تذكيرات المهام', 'Task reminders');
  String get habitReminders => _t('تذكيرات العادات', 'Habit reminders');
  String get noRemindersTitle => _t('ما عندك تذكيرات', 'No reminders');
  String get noRemindersBody => _t(
      'اكتب أو قل مثلاً: «ذكرني أشرب موية كل ساعة» أو «ذكرني أتصل على أبوي بكرة 5 العصر».',
      'Type or say e.g. "remind me to drink water every hour" or "remind me to call dad tomorrow at 5pm".');
  String get addReminder => _t('إضافة تذكير', 'Add reminder');
  // ---- free time finder ----
  String freeQueryTitle(int minutes) =>
      _t('أوقات فاضية تكفي ${durationText(minutes)}', 'Free times of at least ${durationText(minutes)}');
  String get freeQueryHint => _t('اختر وقت، وبعدها اكتب أو قل وش بتسوي فيه.', 'Pick a time, then type or say what it is for.');
  String get noFreeSlots => _t('ما لقيت وقت فاضي يكفي في هالفترة.', 'No free time that long in that period.');
  String get freeQueryNeedsCalendar =>
      _t('عشان ألقى لك وقت فاضي لازم تربط تقويم جوالك.', 'Connect your phone calendar so I can find free time.');
  String slotPrefill(String when) => _t('الموعد: $when — اكتب أو قل عنوانه', 'Appointment: $when — type or say what it is');
  String get daySummaries => _t('ملخص يومك', 'Day summaries');
  String get morningSummary => _t('ملخص الصبح', 'Morning summary');
  String get eveningSummary => _t('ملخص المسا', 'Evening summary');
  String get morningSummaryHint => _t('مواعيد اليوم ووقتك الفاضي ومهامك', "Today's appointments, free time and tasks");
  String get eveningSummaryHint => _t('وش عندك بكرة', 'What is on tomorrow');
  // ---- «لا يفوتك» ----
  String get dontMissTitle => _t('لا يفوتك', "Don't miss");
  String get dontMissShort => _t('تواريخ الانتهاء والتجديد', 'Expiry and renewal dates');
  String get dontMissHint => _t(
      'الجواز، الهوية، الاستمارة، التأمين، الاشتراكات… أذكرك قبل ما ينتهي أي شي.',
      'Passport, ID, car registration, insurance, subscriptions… reminded before anything expires.');
  String get noDeadlinesTitle => _t('ما أضفت شي للحين', 'Nothing added yet');
  String get noDeadlinesBody => _t('قل مثلاً: «جوازي ينتهي 15 مارس 2027» أو «تجديد الاستمارة 3 يناير».',
      'Say e.g. "My passport expires 15 March 2027" or "Renew car registration 3 January".');
  String get renewedOrDone => _t('مخلّصة', 'Done');
  String get daysShort => _t('يوم', 'days');
  String get newDeadline => _t('شي ما يفوتك', 'New item');
  String get editDeadline => _t('تعديل', 'Edit');
  String get deadlineWhat => _t('وش هو؟', 'What is it?');
  String get deadlineWhatHint => _t('جواز السفر، الاستمارة، التأمين…', 'Passport, car registration, insurance…');
  String get expiryDate => _t('تاريخ الانتهاء', 'Expiry date');
  String get remindMeBefore => _t('ذكرني قبل', 'Remind me before');
  String beforeDays(int n) => n == 0
      ? _t('في نفس اليوم', 'On the day')
      : _t(n == 1 ? 'بيوم' : (n == 2 ? 'بيومين' : (n <= 10 ? 'بـ $n أيام' : 'بـ $n يوم')), n == 1 ? '1 day' : '$n days');
  String remindBefore(List<int> days) => days.isEmpty
      ? _t('بذكرك في نفس اليوم.', 'I will remind you on the day.')
      : _t('بذكرك قبل: ${days.map(beforeDays).join('، ')}.', 'Reminders: ${days.map(beforeDays).join(', ')} before.');
  String get deleteDeadlineQ => _t('حذفه؟', 'Delete it?');
  String get renewed => _t('جددته', 'Renewed');
  String renewedTo(String d) => _t('تمام، الانتهاء الجديد $d', 'OK, new expiry $d');
  String get deadlineNeedsTitleDate => _t('اكتب وش هو واختر تاريخ الانتهاء', 'Enter what it is and pick the expiry date');
  String get deadlineFinished => _t('ما يحتاج تذكير بعد', 'No more reminders');
  String get deadlineFinishedHint => _t('مثلاً لغيته أو ما عاد يلزم', 'e.g. cancelled or no longer needed');
  String expiresOn(String d) => _t('ينتهي $d', 'Expires $d');
  String daysLeftText(int n) {
    if (n < 0) return _t('انتهى من ${-n} يوم', 'Expired ${-n} days ago');
    if (n == 0) return _t('ينتهي اليوم', 'Expires today');
    if (n == 1) return _t('باقي يوم', '1 day left');
    if (n == 2) return _t('باقي يومين', '2 days left');
    return _t(n <= 10 ? 'باقي $n أيام' : 'باقي $n يوم', '$n days left');
  }

  String deadlineReminderBody(int n, String d) => n == 0
      ? _t('ينتهي اليوم ($d)', 'Expires today ($d)')
      : _t('ينتهي بعد ${daysLeftText(n).replaceFirst('باقي ', '')} ($d)', 'Expires in $n days ($d)');
  String get saveToDontMiss => _t('احفظه في «لا يفوتك»', "Save to Don't miss");
  String get deadlineSaved => _t('انحفظ، وبذكرك قبل ما ينتهي', "Saved — you'll be reminded before it expires");
  String get nextReminder => _t('التذكير الجاي', 'Next reminder');

  // ---- «جهّزني» ----
  String get prepareMe => _t('جهّزني', 'Prepare me');
  String get prepareMeShort => _t('قوائم جاهزة للسفر والرحلات', 'Ready checklists for trips and more');
  String get prepareMeHint => _t(
      'قوائم تجهيز تعيد استخدامها. اضغط على وحدة أو قل «جهزني للسفر بكرة» وتنضاف مهمة فيها كل الأشياء.',
      'Reusable checklists. Tap one or say "prepare me for travel tomorrow" to get a task with all the items.');
  String prepareTaskTitle(String name) => _t('جهّزني: $name', 'Prepare: $name');
  String get newChecklist => _t('قائمة جديدة', 'New checklist');
  String get editChecklist => _t('تعديل القائمة', 'Edit checklist');
  String get deleteChecklistQ => _t('حذف القائمة؟', 'Delete checklist?');
  String get checklistName => _t('اسم القائمة', 'Name');
  String get checklistNameHint => _t('سفر، كشتة، أول يوم دوام…', 'Travel, camping, first day at work…');
  String get checklistItems => _t('الأشياء (كل سطر شي)', 'Items (one per line)');
  String get checklistItemsHint => _t('الجواز\nالشاحن\nالأدوية', 'Passport\nCharger\nMedicines');
  String get checklistVoiceTip =>
      _t('بعدين تقدر تقول: «جهزني لـ…» باسم القائمة.', 'Later you can say "prepare me for…" with its name.');
  String get checklistNeedsNameItems => _t('اكتب اسم وشي واحد على الأقل', 'Enter a name and at least one item');
  String itemsCount(int n) => _t(n == 1 ? 'شي واحد' : (n == 2 ? 'شيئين' : '$n أشياء'), n == 1 ? '1 item' : '$n items');
  String get forWhen => _t('لأي يوم؟ (اختياري)', 'For which day? (optional)');
  String get createChecklist => _t('سوّ القائمة', 'Create checklist');
  String checklistCreated(String n) => _t('انضافت مهمة «جهّزني: $n»', 'Added "Prepare: $n"');
  String get pickChecklist => _t('أي قائمة؟', 'Which checklist?');
  String get noTemplates => _t('ما فيه قوائم. سوّ وحدة من «أدواتي» ← «جهّزني».', 'No checklists yet. Add one in Tools → Prepare me.');

  // ---- «بانتظار» ----
  String get waitingTitle => _t('بانتظار', 'Waiting for');
  String get waitingShort => _t('أشياء تنتظرها من غيرك', 'Things others owe you');
  String get waitingHint => _t(
      'كل شي تنتظره من أحد: رد، موافقة، ملف. قل «بانتظار رد أحمد على العرض الأحد» وأذكرك تتابعه.',
      'Anything you are waiting on from someone. Say "waiting for Ahmed to reply on Sunday" and I will remind you to follow up.');
  String get noWaitingTitle => _t('ما تنتظر شي', 'Not waiting on anything');
  String get noWaitingBody => _t('مثال: «بانتظار رد أحمد على العرض الأحد».', 'Example: "waiting for Ahmed\'s reply Sunday".');
  String get followUpToday => _t('تابعها اليوم', 'Follow up today');
  String get laterLabel => _t('بعدين', 'Later');
  String sinceText(String d) => _t('من $d', 'since $d');
  String get followedUp => _t('تابعت', 'Followed up');
  String get followedUpSnack => _t('تمام، بذكرك تتابع بعد 3 أيام', 'OK, I will remind you again in 3 days');
  String get followedUpNote => _t('تابعت الموضوع', 'Followed up');
  String get arrived => _t('وصل', 'Received');
  String get savedToWaiting => _t('بتنحفظ في «بانتظار»', 'Goes to "Waiting for"');

  String get remindersOff => _t('موقفة من الإعدادات', 'Off in settings');
  String get pastReminder => _t('فات وقته', 'Past');
  String get moreOptions => _t('خيارات أكثر', 'More options');
  String get fewerOptions => _t('خيارات أقل', 'Fewer options');

  // ---- onboarding ----
  String get welcomeTitle => _t('أهلاً بك في ترتيب', 'Welcome to Tarteeb');
  String get welcomeBody => _t(
      'نظّم مواعيدك ومهامك وعاداتك في مكان واحد. كل بياناتك تبقى على جهازك.\n\nهل تريد البدء ببيانات تجريبية يمكنك حذفها لاحقاً؟',
      'Organize your appointments, tasks and habits in one place. All your data stays on your device.\n\nStart with sample data you can remove later?');
  String get startEmpty => _t('البدء فارغاً', 'Start empty');
  String get startWithSamples => _t('إضافة بيانات تجريبية', 'Add sample data');

  // ---- tasks ----
  String get addTask => _t('إضافة مهمة', 'Add task');
  String get newTask => _t('مهمة جديدة', 'New task');
  String get editTask => _t('تعديل المهمة', 'Edit task');
  String get taskTitle => _t('عنوان المهمة', 'Task title');
  String get taskDetails => _t('تفاصيل المهمة', 'Task details');
  String get taskNotFound => _t('لم يتم العثور على المهمة', 'Task not found');
  String get titleRequired => _t('اكتب عنوان المهمة', 'Enter a task title');
  String get category => _t('الفئة', 'Category');
  String get noCategory => _t('بدون فئة', 'No category');
  String get allCategories => _t('الكل', 'All');
  String get manageCategories => _t('إدارة الفئات', 'Manage categories');
  String get priority => _t('الأولوية', 'Priority');
  String get status => _t('الحالة', 'Status');
  String get dueDate => _t('تاريخ الاستحقاق', 'Due date');
  String get dueTime => _t('وقت الاستحقاق', 'Due time');
  String get noDueDate => _t('بدون تاريخ', 'No due date');
  String get reminder => _t('التذكير', 'Reminder');
  String get reminderInPast => _t('وقت التذكير في الماضي', 'Reminder time is in the past');
  String get followUpDate => _t('تاريخ المتابعة', 'Follow-up date');
  String get waitingOn => _t('بانتظار رد من', 'Waiting on');
  String get waitingOnHint => _t('شخص أو جهة (اختياري)', 'Person or organization (optional)');
  String get notes => _t('ملاحظات', 'Notes');
  String get subtasks => _t('المهام الفرعية', 'Subtasks');
  String get addSubtask => _t('إضافة مهمة فرعية', 'Add a subtask');
  String get searchTasks => _t('ابحث في المهام…', 'Search tasks…');
  String get filterAndSort => _t('التصفية والترتيب', 'Filter & sort');
  String get sortBy => _t('الترتيب حسب', 'Sort by');
  String get clearFilters => _t('مسح التصفية', 'Clear filters');
  String get sectionOverdue => _t('متأخرة', 'Overdue');
  String get sectionToday => _t('اليوم', 'Today');
  String get sectionUpcoming => _t('القادمة', 'Upcoming');
  String get sectionNoDate => _t('بدون تاريخ', 'No date');
  String get sectionCompleted => _t('المكتملة', 'Completed');
  String get noTasksTitle => _t('لا توجد مهام بعد', 'No tasks yet');
  String get noTasksBody => _t('اضغط + لإضافة أول مهمة.', 'Tap + to add your first task.');
  String get noMatchingTasks => _t('لا توجد مهام مطابقة', 'No matching tasks');
  String get taskCompleted => _t('تم إكمال المهمة', 'Task completed');
  String get taskDeleted => _t('تم حذف المهمة', 'Task deleted');
  String get deleteTaskQ => _t('حذف المهمة؟', 'Delete task?');
  String get markDone => _t('تحديد كمكتملة', 'Mark as done');
  String get markNotDone => _t('إلغاء الإكمال', 'Mark as not done');
  String get expandSubtasks => _t('عرض المهام الفرعية', 'Show subtasks');
  String get collapseSubtasks => _t('إخفاء المهام الفرعية', 'Hide subtasks');
  String get unfinishedSubtasksTitle => _t('مهام فرعية غير مكتملة', 'Unfinished subtasks');
  String unfinishedSubtasksBody(int n) => _t('يوجد $n من المهام الفرعية غير مكتملة. كيف تريد المتابعة؟',
      '$n subtask(s) are not done yet. How do you want to continue?');
  String get completeTaskOnly => _t('إكمال المهمة فقط', 'Complete task only');
  String get completeAll => _t('إكمال الكل', 'Complete all');
  String get followUpUpdates => _t('تحديثات المتابعة', 'Follow-up updates');
  String get writeUpdate => _t('اكتب تحديثاً جديداً…', 'Write a new update…');
  String get addUpdate => _t('إضافة تحديث', 'Add update');
  String get noUpdates => _t('لا توجد تحديثات بعد', 'No updates yet');
  String get activityHistory => _t('سجل النشاط', 'Activity history');
  String get reminderTaskBody => _t('تذكير بمهمة', 'Task reminder');
  String dueOn(String d) => _t('مستحقة $d', 'Due $d');
  String followUpOn(String d) => _t('متابعة $d', 'Follow up $d');
  String waitingOnName(String n) => _t('بانتظار: $n', 'Waiting: $n');
  String subtasksProgress(int done, int total) =>
      _t('المهام الفرعية (\u2066$done/$total\u2069)', 'Subtasks ($done/$total)');

  String priorityLabel(TaskPriority p) => switch (p) {
        TaskPriority.normal => _t('عادية', 'Normal'),
        TaskPriority.medium => _t('متوسطة', 'Medium'),
        TaskPriority.high => _t('عالية', 'High'),
      };

  String statusLabel(TaskStatus s) => switch (s) {
        TaskStatus.notStarted => _t('لم تبدأ', 'Not started'),
        TaskStatus.inProgress => _t('قيد التنفيذ', 'In progress'),
        TaskStatus.waiting => _t('بانتظار رد', 'Waiting for response'),
        TaskStatus.completed => _t('مكتملة', 'Completed'),
      };

  String sortLabel(TaskSort s) => switch (s) {
        TaskSort.manual => _t('الافتراضي', 'Default'),
        TaskSort.dueDate => _t('تاريخ الاستحقاق', 'Due date'),
        TaskSort.priority => _t('الأولوية', 'Priority'),
        TaskSort.created => _t('الأحدث', 'Newest'),
      };

  String categoryName(TaskCategory c) {
    if (c.name != null && c.name!.isNotEmpty) return c.name!;
    return switch (c.nameKey) {
      'work' => _t('العمل', 'Work'),
      'personal' => _t('شخصي', 'Personal'),
      'wishlist' => _t('الأمنيات', 'Wishlist'),
      _ => _t('فئة', 'Category'),
    };
  }

  // activity
  String get actCreated => _t('تم إنشاء المهمة', 'Task created');
  String get actEdited => _t('تم تعديل التفاصيل', 'Details edited');
  String actStatus(String a, String b) => _t('تغيّرت الحالة من "$a" إلى "$b"', 'Status changed from "$a" to "$b"');
  String get actCompleted => _t('تم إكمال المهمة', 'Task completed');
  String get actReopened => _t('أُعيد فتح المهمة', 'Task reopened');
  String actDue(String a, String b) => _t('تغيّر الاستحقاق: $a ← $b', 'Due date: $a → $b');
  String actFollowUp(String a, String b) => _t('تغيّرت المتابعة: $a ← $b', 'Follow-up: $a → $b');
  String actSubAdded(String t) => _t('أُضيفت مهمة فرعية: $t', 'Subtask added: $t');
  String actSubDone(String t) => _t('اكتملت مهمة فرعية: $t', 'Subtask done: $t');
  String actSubUndone(String t) => _t('أُعيد فتح مهمة فرعية: $t', 'Subtask reopened: $t');
  String get actUpdate => _t('أُضيف تحديث متابعة', 'Follow-up update added');

  // ---- calendar ----
  String get addTaskOnDay => _t('إضافة مهمة لهذا اليوم', 'Add task for this day');
  String get previousMonth => _t('الشهر السابق', 'Previous month');
  String get nextMonth => _t('الشهر التالي', 'Next month');
  String get labelDue => _t('استحقاق', 'Due');
  String get labelFollowUp => _t('متابعة', 'Follow-up');
  String get labelHabit => _t('عادة', 'Habit');
  String get labelHabitDone => _t('عادة مكتملة', 'Habit done');
  String get nothingScheduled => _t('لا شيء مجدول في هذا اليوم', 'Nothing scheduled for this day');
  String get habitsForDay => _t('العادات', 'Habits');

  // ---- habits ----
  String get addHabit => _t('إضافة عادة', 'Add habit');
  String get newHabit => _t('عادة جديدة', 'New habit');
  String get editHabit => _t('تعديل العادة', 'Edit habit');
  String get habitName => _t('اسم العادة', 'Habit name');
  String get habitNotFound => _t('لم يتم العثور على العادة', 'Habit not found');
  String get nameRequired => _t('اكتب الاسم', 'Enter a name');
  String get noHabitsTitle => _t('لا توجد عادات بعد', 'No habits yet');
  String get noHabitsBody => _t('اضغط + لإضافة عادة تريد الالتزام بها.', 'Tap + to add a habit you want to keep.');
  String get schedule => _t('الجدول', 'Schedule');
  String get daily => _t('يومياً', 'Daily');
  String get specificDays => _t('أيام محددة', 'Specific days');
  String get pickAtLeastOneDay => _t('اختر يوماً واحداً على الأقل', 'Pick at least one day');
  String get scheduleChangeNote =>
      _t('تغيير الجدول يسري من اليوم فصاعداً ولا يغيّر الأيام السابقة.', 'Schedule changes apply from today onward; past days keep their schedule.');
  String get startDate => _t('تاريخ البدء', 'Start date');
  String get startAfterCompletions => _t('لا يمكن أن يكون تاريخ البدء بعد أيام مكتملة مسجلة',
      'Start date cannot be after recorded completions');
  String get notScheduledToday => _t('ليست اليوم', 'Not today');
  String get noStreakYet => _t('لا توجد سلسلة بعد', 'No streak yet');
  String streakDays(int n) => _t('سلسلة: $n ${n == 1 ? 'يوم' : (n == 2 ? 'يومان' : (n <= 10 ? 'أيام' : 'يوماً'))}', 'Streak: $n day${n == 1 ? '' : 's'}');
  String habitsTodayProgress(int done, int total) =>
      _t('أنجزت \u2066$done\u2069 من \u2066$total\u2069 عادات اليوم', '$done of $total habits done today');
  String archivedCount(int n) => _t('المؤرشفة ($n)', 'Archived ($n)');
  String get archive => _t('أرشفة', 'Archive');
  String get unarchive => _t('إلغاء الأرشفة', 'Unarchive');
  String get deleteHabitQ => _t('حذف العادة؟', 'Delete habit?');
  String get deleteHabitBody =>
      _t('سيتم حذف العادة وكل سجلات الإنجاز الخاصة بها.', 'The habit and all its completion records will be deleted.');
  String get totalCompleted => _t('أيام مكتملة', 'Days completed');
  String get currentStreak => _t('السلسلة الحالية', 'Current streak');
  String get longestStreak => _t('أطول سلسلة', 'Longest streak');
  String startedOn(String d) => _t('بدأت في $d', 'Started $d');
  String reminderAt(String t) => _t('تذكير الساعة $t', 'Reminder at $t');
  String monthCompletion(int done, int scheduled) =>
      _t('هذا الشهر: \u2066$done\u2069 من \u2066$scheduled\u2069 يوم مجدول حتى الآن', 'This month: $done of $scheduled scheduled days so far');
  String get habitRulesNote => _t(
      'الأيام غير المجدولة لا تقطع السلسلة، ويوم اليوم لا يقطعها قبل انتهائه. لا يمكن تسجيل أيام مستقبلية.',
      'Unscheduled days never break a streak, and today does not break it until it is over. Future days cannot be completed.');
  String get habitReminderBody => _t('حان وقت عادتك اليوم', "Time for today's habit");
  String get habitCompletions => _t('سجلات إنجاز العادات', 'Habit completions');

  String completionError(CompletionError e) => switch (e) {
        CompletionError.future => _t('لا يمكن إكمال يوم في المستقبل', 'You cannot complete a future day'),
        CompletionError.beforeStart => _t('هذا اليوم قبل تاريخ بدء العادة', 'This day is before the habit started'),
        CompletionError.notScheduled => _t('العادة غير مجدولة في هذا اليوم', 'The habit is not scheduled on this day'),
        CompletionError.duplicate => _t('هذا اليوم مسجل مسبقاً', 'Already recorded for this day'),
      };

  // ---- quick capture ----
  String get quickAdd => _t('إضافة سريعة', 'Quick add');
  String get quickAddHint => _t('اكتب مثل ما تتكلم… «اجتماع بكرة الساعة 10 الصبح لمدة ساعة»',
      'Type it like you say it… "Meeting tomorrow at 10 am for an hour"');
  String get detailedForm => _t('نموذج مفصّل', 'Detailed form');
  String get examples => _t('أمثلة', 'Examples');
  List<String> get captureExamples => isArabic
      ? const [
          'اجتماع بكرة الساعة 10 صباح لمدة ساعة',
          'النادي كل سبت الساعة 6 مساء لمدة ساعتين',
          'ذكرني أسدد فاتورة الكهرباء الخميس',
          'عشاء الجمعة الساعة 8 مساء',
          'أبي ساعتين فاضية بكرة',
        ]
      : const [
          'Meeting tomorrow at 10 am',
          'Gym every Saturday at 6 pm for two hours',
          'Remind me to pay the electricity bill Thursday',
          'Dinner Friday at 8 pm',
          'Find 2 hours free tomorrow',
        ];
  String get understood => _t('فهمت:', 'I understood:');
  String get talk => _t('تكلّم', 'Speak');
  String get speakAgain => _t('تكلّم من جديد', 'Speak again');
  String get speakNow => _t('قل موعدك أو مهمتك…', 'Say your appointment or task…');
  String get voiceUnavailable => _t('ما لقيت خدمة التعرف على الصوت في الجوال. فعّل «الكتابة بالصوت» من Google أو اكتب الجملة.',
      'No speech recognition service found. Enable Google voice typing, or type it.');
  String get voiceNote => _t(
      'الصوت يتحول لنص عن طريق خدمة الجوال نفسه (غالباً Google)، وقد تحتاج إنترنت إلا إذا نزّلت اللغة العربية للاستخدام بدون اتصال. ترتيب ما يسجّل صوتك ولا يحفظه، والكتابة تشتغل دائماً بدون إنترنت.',
      "Speech is turned into text by the phone's own service (usually Google) and may need internet unless the offline language pack is installed. Tarteeb does not record or keep your voice; typing always works offline.");
  String get kindAppointment => _t('موعد', 'Appointment');
  String get kindTask => _t('مهمة', 'Task');
  String get kindReminder => _t('تذكير', 'Reminder');
  String get saveReminder => _t('احفظ التذكير', 'Save reminder');
  String get remindEvery => _t('ذكّرني', 'Remind me');
  String everyInterval(int m) {
    if (m % 60 == 0) {
      final h = m ~/ 60;
      return isArabic ? (h == 1 ? 'كل ساعة' : (h == 2 ? 'كل ساعتين' : 'كل $h ساعات')) : (h == 1 ? 'Every hour' : 'Every $h hours');
    }
    if (m == 30) return _t('كل نص ساعة', 'Every 30 min');
    if (m == 15) return _t('كل ربع ساعة', 'Every 15 min');
    return _t('كل $m دقيقة', 'Every $m min');
  }
  String get fromTime => _t('من الساعة', 'From');
  String get toTime => _t('إلى الساعة', 'Until');
  String get everyDay => _t('كل يوم', 'Every day');
  String timesPerDay(int n) => _t('$n مرات في اليوم', '$n times a day');
  String get windowEndBeforeStart => _t('وقت النهاية قبل البداية', 'The end time is before the start');
  String intervalSaved(String every, String from, String to) =>
      _t('انضاف التذكير: $every من $from إلى $to', 'Reminder added: ${every.toLowerCase()}, $from–$to');
  String get intervalSavedNoNotifications => _t('انضاف التذكير، بس الإشعارات مقفلة. فعّلها من الإعدادات ← التنبيهات عشان يوصلك.',
      'Reminder added, but notifications are off. Turn them on in Settings → Notifications.');
  String get repeatingReminders => _t('تذكيرات متكررة', 'Repeating reminders');
  String get deleteReminderQ => _t('حذف التذكير؟', 'Delete reminder?');
  String intervalReminderBody(int m) => _t('تذكيرك ${everyInterval(m)}', 'Your reminder (${everyInterval(m).toLowerCase()})');
  String get allDay => _t('طوال اليوم', 'All day');
  String get noTime => _t('بدون وقت', 'No time');
  String get duration => _t('المدة', 'Duration');
  String hoursN(int h) => isArabic ? (h == 1 ? 'ساعة' : (h == 2 ? 'ساعتين' : '$h ساعات')) : (h == 1 ? '1 hour' : '$h hours');
  String minutesN(int m) => _t('$m دقيقة', '$m min');
  String hoursMinutes(int h, int m) => isArabic ? '${hoursN(h)} و$m دقيقة' : '${h}h ${m}m';
  String didYouMean(String v) => _t('تقصد $v؟', 'Did you mean $v?');
  String get repeat => _t('التكرار', 'Repeat');
  String get noRepeat => _t('لا يتكرر', 'Does not repeat');
  String get repeatDaily => _t('يومياً', 'Daily');
  String get repeatWeekly => _t('أسبوعياً', 'Weekly');
  String get repeatBiweekly => _t('كل أسبوعين', 'Every 2 weeks');
  String get repeatMonthly => _t('شهرياً', 'Monthly');
  String get repeatYearly => _t('سنوياً', 'Yearly');
  String get repeatEnds => _t('ينتهي', 'Ends');
  String get endNever => _t('بدون نهاية', 'Never');
  String get endOnDate => _t('في تاريخ', 'On a date');
  String get endAfterCount => _t('بعد عدد مرات', 'After a number of times');
  String untilDate(String d) => _t('حتى $d', 'Until $d');
  String timesN(int n) => _t('$n مرات', '$n times');
  String get repeats => _t('متكرر', 'Repeats');
  String get repeatLabel => _t('التكرار', 'Repeat');
  String get repeatTaskNote =>
      _t('إذا خلّصتها تنضاف الجاية تلقائياً بموعدها.', 'When you finish it, the next one is added automatically.');

  String recurrenceText(RecurrenceSpec r) {
    String base;
    switch (r.freq) {
      case RecurFreq.daily:
        base = r.interval == 1 ? _t('كل يوم', 'Every day') : _t('كل ${r.interval} أيام', 'Every ${r.interval} days');
        break;
      case RecurFreq.weekly:
        final days = <String>[];
        for (var i = 0; i < 7; i++) {
          if ((r.weekdayMask >> i) & 1 == 1) days.add(weekdayName(i));
        }
        final every = r.interval == 1
            ? _t('كل أسبوع', 'Every week')
            : (r.interval == 2 ? _t('كل أسبوعين', 'Every 2 weeks') : _t('كل ${r.interval} أسابيع', 'Every ${r.interval} weeks'));
        if (days.isEmpty) {
          base = every;
        } else if (r.interval == 1) {
          base = _t('كل ${days.join(listSeparator)}', 'Every ${days.join(listSeparator)}');
        } else {
          base = '$every: ${days.join(listSeparator)}';
        }
        break;
      case RecurFreq.monthly:
        base = r.interval == 1 ? _t('كل شهر', 'Every month') : _t('كل ${r.interval} شهور', 'Every ${r.interval} months');
        break;
      case RecurFreq.yearly:
        base = _t('كل سنة', 'Every year');
        break;
    }
    if (r.count != null) return '$base · ${timesN(r.count!)}';
    if (r.until != null) return '$base · ${untilDate(formatDayShort(r.until!))}';
    return base;
  }

  String captureNote(CaptureNote n) => switch (n) {
        CaptureNote.ampmGuess => _t('ما حددت صباحاً أو مساءً.', 'AM or PM was not given.'),
        CaptureNote.dayMonthGuess => _t('التاريخ يحتمل قراءتين.', 'The date can be read two ways.'),
        CaptureNote.approxTime =>
          _t('الوقت تقريبي (مرتبط بالصلاة أو جزء من اليوم) — عدّله إذا تبي وقت محدد.', 'The time is approximate — adjust it if needed.'),
        CaptureNote.assumedWeekly =>
          _t('ذكرت أكثر من يوم، فاعتبرته يتكرر كل أسبوع.', 'Several days were given, so it repeats weekly.'),
        CaptureNote.assumedTomorrow =>
          _t('الوقت فات اليوم، فحطيته بكرة.', 'That time has passed today, so it is set for tomorrow.'),
        CaptureNote.defaultDuration => _t('ما ذكرت المدة، فحطيتها ساعة.', 'No length given: one hour.'),
        CaptureNote.noTimeAllDay => _t('بدون وقت: بيتسجل طوال اليوم إلا إذا أضفت وقت.', 'No time: it will be all-day unless you add one.'),
        CaptureNote.skipsSomeDates => _t('بعض الشهور أو السنوات ما فيها هذا اليوم، والتقويم بيتخطاها.',
            'Some months or years do not have this day; the calendar skips them.'),
        CaptureNote.pastDate => _t('التاريخ في الماضي.', 'The date is in the past.'),
        CaptureNote.taskCannotRepeat =>
          _t('المهام ما تتكرر حالياً — حوّلها لموعد إذا تبي التكرار.', 'Tasks cannot repeat yet — switch to an appointment to keep it.'),
        CaptureNote.defaultWindow =>
          _t('ما حددت الساعات، فحطيته من 8 الصبح إلى 10 بالليل.', 'No hours given: 8:00 AM to 10:00 PM.'),
        CaptureNote.endWithoutRepeat =>
          _t('فيه تاريخ نهاية بدون تكرار، فما طبّقته.', 'An end date was given without a repetition, so it was not applied.'),
      };

  String get notUnderstood => _t('ما فهمت هذا الجزء:', 'I did not understand this part:');
  String get notUnderstoodHelp => _t('ما راح يُطبَّق، وبيبقى في العنوان. عدّل الجملة أو الحقول فوق، أو أكّد إنك تبي تحفظ بدونه.',
      'It will not be applied and stays in the title. Rephrase, edit the fields above, or confirm saving without it.');
  String get saveWithoutIt => _t('فاهم، احفظ بدون تطبيقه', 'Understood, save without applying it');
  String get confirmUnparsedFirst => _t('أكّد الجزء اللي ما فهمته أول', 'Confirm the part I did not understand first');
  String get taskCannotRepeatSave =>
      _t('المهام ما تتكرر: احذف التكرار أو حوّلها لموعد', 'Tasks cannot repeat: remove the repetition or make it an appointment');
  String get locationOptional => _t('المكان (اختياري)', 'Location (optional)');
  String get locationLabel => _t('المكان', 'Location');
  String get saveInCalendar => _t('يتحفظ في تقويم', 'Saved in calendar');
  String get chooseCalendar => _t('اختر التقويم', 'Choose calendar');
  String get chooseCalendarForNew => _t('وين أحفظ المواعيد الجديدة؟', 'Where should new appointments go?');
  String get saveAppointment => _t('احفظ الموعد', 'Save appointment');
  String get saveTask => _t('احفظ المهمة', 'Save task');
  String get saveAnyway => _t('احفظ رغم ذلك', 'Save anyway');
  String get openInCalendarApp => _t('افتح في تطبيق التقويم', 'Open in the calendar app');
  String get looksDuplicate => _t('يبدو إن الموعد موجود مسبقاً:', 'This looks like an existing appointment:');
  String conflictsWith(int n) => _t('يتعارض مع $n موعد:', 'Conflicts with $n appointment(s):');
  String get conflictHelp => _t('غيّر الوقت فوق، أو اضغط «فاهم» ثم احفظ.', 'Change the time above, or tap "I understand" and save.');
  String get iUnderstand => _t('فاهم', 'I understand');
  String get conflictCheckFailed => _t('ما قدرت أشيّك على التعارضات الحين.', 'I could not check for conflicts right now.');
  String get continueWithoutCheck => _t('كمّل بدون فحص', 'Continue without checking');
  String eventSavedIn(String cal) => _t('انحفظ الموعد في $cal', 'Saved in $cal');
  String get eventSavedUnverified => _t('انحفظ الموعد، بس ما قدرت أتأكد من كل تفاصيله — شيّك عليه في التقويم.',
      'Saved, but I could not confirm every detail — please check it in your calendar.');
  String get eventNotSaved => _t('ما انحفظ الموعد: التقويم رفض الحفظ.', 'Not saved: the calendar refused it.');
  String get eventOutcomeUnknown => _t('ما أعرف إذا انحفظ الموعد. شيّك التقويم قبل ما تحفظ مرة ثانية؛ لو ضغطت حفظ بنفس التفاصيل بشيّك أول وما راح أكرره.',
      'I could not tell whether it was saved. Check your calendar first; saving again with the same details checks before writing and will not duplicate it.');
  String get taskSaved => _t('انحفظت المهمة', 'Task saved');
  String get taskNotSaved => _t('ما انحفظت المهمة', 'The task was not saved');
  String get untitled => _t('بدون عنوان', 'Untitled');

  // ---- phone calendar ----
  String get phoneCalendars => _t('تقويم الجوال', 'Phone calendar');
  String get phoneCalendarsIntro => _t(
      'ترتيب يعرض مواعيدك من تقويم جوالك ويضيف المواعيد الجديدة فيه. بياناتك تبقى في تقويمك وحسابك، وترتيب ما يرسلها لأي مكان.',
      'Tarteeb shows appointments from your phone calendar and adds new ones there. Your data stays in your own calendar and account.');
  String get calendarAccessExplain => _t('اسمح لترتيب بقراءة تقويم الجوال وإضافة مواعيد جديدة له.',
      'Allow Tarteeb to read your phone calendar and add new appointments.');
  String get calendarPermissionTitle => _t('إذن التقويم', 'Calendar permission');
  String get calendarDeniedBody => _t('إذن التقويم مرفوض. فعّله من إعدادات التطبيق ← الأذونات ← التقويم. المهام والعادات تشتغل بدونه.',
      'Calendar access is denied. Turn it on in App settings → Permissions → Calendar. Tasks and habits work without it.');
  String get calendarDeniedShort => _t('ما تم منح إذن التقويم', 'Calendar access was not granted');
  String get calendarNeeded => _t('حفظ المواعيد يحتاج إذن التقويم. تقدر تحفظها كمهمة بدلاً منه.',
      'Saving appointments needs calendar access. You can save it as a task instead.');
  String get allowCalendar => _t('اسمح بالوصول للتقويم', 'Allow calendar access');
  String get showPhoneCalendar => _t('اعرض مواعيد تقويم الجوال', 'Show phone calendar appointments');
  String get noCalendarsFound => _t('ما لقيت تقاويم في الجوال', 'No calendars found');
  String get noCalendarsFoundBody => _t('أضف حساب (مثل Google) في إعدادات الجوال، أو فعّل تقويم الجهاز في تطبيق التقويم.',
      'Add an account (such as Google) in phone settings, or enable a device calendar in your calendar app.');
  String get showTheseCalendars => _t('التقاويم المعروضة', 'Calendars shown');
  String get newAppointmentsGoTo => _t('المواعيد الجديدة تنحفظ في', 'New appointments are saved to');
  String get chooseDefaultHint => _t('اختر تقويم عشان أقدر أحفظ المواعيد الجديدة. ما راح أختار عنك.',
      'Choose a calendar so new appointments can be saved. I will not choose for you.');
  String get noWritableCalendar => _t('ما فيه تقويم يقبل الإضافة. تقدر تفتح تطبيق التقويم وتضيف الموعد منه.',
      'No calendar accepts new events. You can open the calendar app and add it there.');
  String get readOnly => _t('للقراءة فقط', 'Read only');
  String get calendarSafetyNote => _t('ترتيب ما يعدّل ولا يحذف أي موعد موجود بنفسه. التعديل والإلغاء يتم في تطبيق التقويم.',
      'Tarteeb never changes or deletes an existing appointment itself. Editing and cancelling happen in your calendar app.');
  String calendarsShownCount(int n) => _t('$n تقويم معروض', '$n shown');
  String newGoesTo(String name) => _t('الجديد في $name', 'new → $name');
  String get notConnected => _t('غير مربوط', 'Not connected');
  String get labelPhoneEvent => _t('موعد', 'Appointment');
  String get repeatingEventNote => _t('موعد متكرر', 'Repeating appointment');
  String get editInCalendarNote => _t('للتعديل أو النقل أو الإلغاء، أفتح لك محرّر التقويم وتسويها أنت هناك.',
      'To edit, move or cancel, the calendar editor opens and you make the change there.');
  String get editOrCancelInCalendar => _t('عدّل أو ألغِ في التقويم', 'Edit or cancel in calendar');
  String get noCalendarApp => _t('ما لقيت تطبيق تقويم يفتح هذا', 'No calendar app could open this');

  // ---- settings ----
  String get appearance => _t('المظهر', 'Appearance');
  String get theme => _t('السمة', 'Theme');
  String get themeSystem => _t('النظام', 'System');
  String get themeLight => _t('فاتح', 'Light');
  String get themeDark => _t('داكن', 'Dark');
  String get language => _t('اللغة', 'Language');
  String get weekStartsOn => _t('بداية الأسبوع', 'Week starts on');
  String weekdayFull(int i) => isArabic
      ? const ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'][i]
      : const ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'][i];
  String get categoriesSection => _t('الفئات', 'Categories');
  String get taskCategories => _t('فئات المهام', 'Task categories');
  String get newCategory => _t('فئة جديدة', 'New category');
  String get editCategory => _t('تعديل الفئة', 'Edit category');
  String get categoriesHint => _t('اضغط للتعديل، واسحب المقبض لإعادة الترتيب.', 'Tap to edit; drag the handle to reorder.');
  String deleteCategoryQ(String n) => _t('حذف "$n"؟', 'Delete "$n"?');
  String get deleteTaskCategoryBody => _t('ستبقى المهام لكن بدون فئة.', 'Tasks are kept without a category.');
  String get notifications => _t('التنبيهات', 'Notifications');
  String get notificationPermission => _t('إذن الإشعارات', 'Notification permission');
  String get exactReminders => _t('تذكيرات في الوقت المحدد', 'On-time reminders');
  String get exactOn => _t('مفعّلة', 'Enabled');
  String get exactOff => _t('غير مفعّلة؛ قد تتأخر التذكيرات بضع دقائق', 'Off; reminders may arrive a few minutes late');
  String get taskRemindersSetting => _t('تذكيرات المهام', 'Task reminders');
  String get habitRemindersSetting => _t('تذكيرات العادات', 'Habit reminders');
  String get permGranted => _t('ممنوح', 'Granted');
  String get permNotGranted => _t('غير ممنوح', 'Not granted');
  String get permBlocked => _t('مرفوض – يمكن تغييره من إعدادات التطبيق', 'Denied – change it in App settings');
  String get permUnavailable => _t('غير متاح', 'Unavailable');
  String get dataSection => _t('البيانات والنسخ الاحتياطي', 'Data & backup');
  String get exportBackup => _t('تصدير نسخة احتياطية', 'Export backup');
  String get exportBackupHint => _t('ملف واحد فيه كل بياناتك', 'One file with all your data');
  String get exportContentsBody => _t(
      'تتضمن النسخة المهام والعادات والتذكيرات المتكررة والإعدادات. مواعيد تقويم الجوال تبقى في التقويم نفسه.',
      'The backup contains tasks, habits, repeating reminders and settings. Phone calendar appointments stay in the calendar itself.');
  String get backupSaved => _t('تم حفظ النسخة الاحتياطية', 'Backup saved');
  String get backupNotSaved => _t('لم يتم حفظ الملف', 'File was not saved');
  String get backupFailed => _t('تعذر إنشاء النسخة', 'Could not create the backup');
  String get restoreBackup => _t('استعادة نسخة احتياطية', 'Restore backup');
  String get restoreBackupHint => _t('سيتم التحقق من الملف قبل أي تغيير', 'The file is validated before anything changes');
  String backupInvalid(String code) => _t('ملف غير صالح ولم يتغير شيء ($code)', 'Invalid file; nothing was changed ($code)');
  String previewLine(String label, int n) => '$label: $n';
  String get restoreConfirmTitle => _t('استبدال البيانات الحالية؟', 'Replace current data?');
  String get restoreReplacesTasksHabits =>
      _t('سيتم استبدال كل المهام والعادات والتذكيرات الحالية. مواعيد التقويم لن تتغير.',
          'All current tasks, habits and reminders will be replaced. Calendar appointments are not changed.');
  String get restoreDone => _t('تمت الاستعادة', 'Restore complete');
  String get restoreFailedUnchanged => _t('فشلت الاستعادة ولم تتغير بياناتك', 'Restore failed; your data was not changed');
  String get addSampleData => _t('إضافة بيانات تجريبية', 'Add sample data');
  String get addSampleDataHint => _t('مهام وعادات بأسماء عامة يمكن حذفها', 'Generic tasks and habits you can remove');
  String get removeSampleData => _t('حذف البيانات التجريبية', 'Remove sample data');
  String get removeSampleDataBody =>
      _t('ستُحذف المهام والعادات التجريبية فقط.', 'Only the sample tasks and habits will be removed.');
  String get privacy => _t('الخصوصية', 'Privacy');
  String get privacyText => _t(
      'ترتيب يعمل بدون إنترنت وبدون حساب. لا توجد إعلانات أو تحليلات أو خدمات ذكاء اصطناعي سحابية. فهم الكلام والنصوص يتم على جهازك. ترتيب يضيف مواعيد جديدة لتقويمك فقط ولا يعدّل أو يحذف مواعيدك الموجودة أبداً.',
      'Tarteeb works offline with no account. No ads, analytics or cloud AI. Text understanding happens on your device. Tarteeb only adds new appointments to your calendar and never changes or deletes existing ones.');
}
