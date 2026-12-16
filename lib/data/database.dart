import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// `tarteeb.db`: tasks, habits, reminders, settings and the calendar write
/// journal. (An old `finance.db` from earlier versions is left untouched and
/// no longer opened.)
class AppDatabase {
  final Database main;

  AppDatabase._(this.main);

  static const mainFile = 'tarteeb.db';

  static Future<AppDatabase> open({DatabaseFactory? factory, String? directory, bool inMemory = false}) async {
    final f = factory ?? databaseFactory;
    final dir = directory ?? await f.getDatabasesPath();
    final mainPath = inMemory ? inMemoryDatabasePath : p.join(dir, mainFile);
    final main = await f.openDatabase(
      mainPath,
      options: OpenDatabaseOptions(
        version: 6,
        singleInstance: !inMemory,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, v) async {
          await _createMain(db);
          await _createJournal(db);
          await _createIntervalReminders(db);
          await _addTaskRepeat(db);
          await _createExtras(db);
          await _addCalendarSync(db);
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) await _createJournal(db);
          if (from < 3) await _createIntervalReminders(db);
          if (from < 4) await _addTaskRepeat(db);
          if (from < 5) await _createExtras(db);
          if (from < 6) await _addCalendarSync(db);
        },
      ),
    );
    return AppDatabase._(main);
  }

  Future<void> close() async {
    await main.close();
  }

  static Future<void> _createMain(Database db) async {
    final b = db.batch();
    b.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)');
    b.execute('''
      CREATE TABLE task_categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name_key TEXT,
        name TEXT,
        color INTEGER NOT NULL,
        sort_order INTEGER NOT NULL
      )''');
    b.execute('''
      CREATE TABLE tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        category_id INTEGER REFERENCES task_categories(id) ON DELETE SET NULL,
        notes TEXT NOT NULL DEFAULT '',
        priority TEXT NOT NULL,
        status TEXT NOT NULL,
        status_before_complete TEXT,
        due_date TEXT,
        due_minutes INTEGER,
        reminder_at INTEGER,
        follow_up_date TEXT,
        waiting_on TEXT NOT NULL DEFAULT '',
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        completed_at INTEGER,
        is_demo INTEGER NOT NULL DEFAULT 0,
        deleted_at INTEGER
      )''');
    b.execute('''
      CREATE TABLE subtasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0
      )''');
    b.execute('''
      CREATE TABLE task_updates (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        body TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )''');
    b.execute('''
      CREATE TABLE task_activity (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        kind TEXT NOT NULL,
        detail TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL
      )''');
    b.execute('''
      CREATE TABLE habits (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        color INTEGER NOT NULL,
        start_date TEXT NOT NULL,
        reminder_minutes INTEGER,
        sort_order INTEGER NOT NULL DEFAULT 0,
        archived INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        is_demo INTEGER NOT NULL DEFAULT 0
      )''');
    b.execute('''
      CREATE TABLE habit_schedules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        habit_id INTEGER NOT NULL REFERENCES habits(id) ON DELETE CASCADE,
        effective_from TEXT NOT NULL,
        weekday_mask INTEGER NOT NULL,
        UNIQUE(habit_id, effective_from)
      )''');
    b.execute('''
      CREATE TABLE habit_completions (
        habit_id INTEGER NOT NULL REFERENCES habits(id) ON DELETE CASCADE,
        day TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (habit_id, day)
      )''');
    b.execute('CREATE INDEX idx_subtasks_task ON subtasks(task_id)');
    b.execute('CREATE INDEX idx_updates_task ON task_updates(task_id)');
    b.execute('CREATE INDEX idx_activity_task ON task_activity(task_id)');
    await b.commit(noResult: true);
  }

  /// v2: journal of calendar writes, so an interrupted write is resolved by
  /// reading the calendar instead of being sent again.
  static Future<void> _createJournal(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS op_journal (
        op_id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        state TEXT NOT NULL,
        calendar_id INTEGER,
        title TEXT NOT NULL DEFAULT '',
        start_at INTEGER,
        event_id INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )''');
  }

  /// v3: reminders that repeat during the day ("ذكرني أشرب موية كل ساعة").
  /// v5: «لا يفوتك» deadlines and «جهّزني» checklist templates.
  static Future<void> _createExtras(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS deadlines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        expires_on TEXT NOT NULL,
        remind_days TEXT NOT NULL DEFAULT '30,7,1',
        notes TEXT NOT NULL DEFAULT '',
        done INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS templates (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        icon TEXT NOT NULL DEFAULT 'check',
        items TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0
      )''');
  }

  /// v6: habit time of day, and links between tasks/habits and the events of
  /// the calendar they sync with.
  static Future<void> _addCalendarSync(Database db) async {
    final cols = (await db.rawQuery('PRAGMA table_info(habits)')).map((r) => r['name']).toSet();
    if (!cols.contains('time_minutes')) await db.execute('ALTER TABLE habits ADD COLUMN time_minutes INTEGER');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cal_links (
        kind TEXT NOT NULL,
        local_id INTEGER NOT NULL,
        cal_id INTEGER NOT NULL,
        event_id INTEGER NOT NULL,
        synced TEXT NOT NULL DEFAULT '',
        PRIMARY KEY (kind, local_id)
      )''');
  }

  /// v4: repeating tasks.
  static Future<void> _addTaskRepeat(Database db) async {
    final cols = (await db.rawQuery('PRAGMA table_info(tasks)')).map((r) => r['name']).toSet();
    if (!cols.contains('repeat')) await db.execute('ALTER TABLE tasks ADD COLUMN repeat TEXT');
    if (!cols.contains('series_id')) await db.execute('ALTER TABLE tasks ADD COLUMN series_id INTEGER');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_tasks_series ON tasks(series_id, due_date)');
  }

  static Future<void> _createIntervalReminders(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS interval_reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        interval_min INTEGER NOT NULL,
        start_min INTEGER NOT NULL,
        end_min INTEGER NOT NULL,
        weekday_mask INTEGER NOT NULL DEFAULT 127,
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL
      )''');
  }
}
