import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/day.dart';

/// «لا يفوتك»: something that expires or must be renewed (passport, ID,
/// car registration, insurance, subscription...). Reminders fire a number of
/// days before.
class Deadline {
  int? id;
  String title;
  Day expiresOn;

  /// Days before [expiresOn] to remind, e.g. [30, 7, 1].
  List<int> remindDays;
  String notes;
  bool done;
  int createdAt;

  Deadline({
    this.id,
    required this.title,
    required this.expiresOn,
    this.remindDays = const [30, 7, 1],
    this.notes = '',
    this.done = false,
    this.createdAt = 0,
  });

  int daysLeft(Day today) => expiresOn.differenceInDays(today);

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'expires_on': expiresOn.toIso(),
        'remind_days': remindDays.join(','),
        'notes': notes,
        'done': done ? 1 : 0,
        'created_at': createdAt,
      };

  factory Deadline.fromMap(Map<String, Object?> m) => Deadline(
        id: m['id'] as int?,
        title: m['title'] as String,
        expiresOn: Day.parse(m['expires_on'] as String),
        remindDays: parseRemindDays(m['remind_days'] as String?),
        notes: (m['notes'] as String?) ?? '',
        done: ((m['done'] as int?) ?? 0) == 1,
        createdAt: (m['created_at'] as int?) ?? 0,
      );
}

List<int> parseRemindDays(String? s) {
  final out = <int>{};
  for (final p in (s ?? '').split(',')) {
    final v = int.tryParse(p.trim());
    if (v != null && v >= 0 && v <= 365) out.add(v);
  }
  return out.toList()..sort((a, b) => b.compareTo(a));
}

/// «جهّزني»: a reusable checklist (travel, desert trip...). Using it creates
/// a task with these items as subtasks.
class ChecklistTemplate {
  int? id;
  String name;
  String icon;
  List<String> items;
  int sortOrder;

  ChecklistTemplate({this.id, required this.name, this.icon = 'check', required this.items, this.sortOrder = 0});

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'icon': icon,
        'items': jsonEncode(items),
        'sort_order': sortOrder,
      };

  factory ChecklistTemplate.fromMap(Map<String, Object?> m) {
    var items = <String>[];
    try {
      items = (jsonDecode(m['items'] as String) as List).map((e) => e.toString()).toList();
    } catch (_) {}
    return ChecklistTemplate(
      id: m['id'] as int?,
      name: m['name'] as String,
      icon: (m['icon'] as String?) ?? 'check',
      items: items,
      sortOrder: (m['sort_order'] as int?) ?? 0,
    );
  }
}

/// Starter templates (editable and removable).
List<ChecklistTemplate> defaultTemplates(bool arabic) => arabic
    ? [
        ChecklistTemplate(name: 'سفر', icon: 'flight', sortOrder: 0, items: [
          'الجواز والهوية',
          'تذاكر الطيران والحجز',
          'الشاحن والسماعات',
          'الأدوية',
          'ملابس تكفي الأيام',
          'أدوات العناية',
          'فلوس / بطاقة',
          'تأكيد موعد الرحلة',
        ]),
        ChecklistTemplate(name: 'كشتة / رحلة بر', icon: 'tent', sortOrder: 1, items: [
          'خيمة أو مظلة',
          'فرشات وبطانيات',
          'حطب وولاعة',
          'ماء وثلج',
          'أكل وقهوة',
          'كشاف وبطاريات',
          'شنطة إسعافات',
          'تفقد الكفرات والبنزين',
        ]),
        ChecklistTemplate(name: 'موعد مستشفى', icon: 'hospital', sortOrder: 2, items: [
          'الهوية / بطاقة التأمين',
          'التقارير والتحاليل السابقة',
          'قائمة الأدوية الحالية',
          'الأسئلة اللي أبي أسألها',
        ]),
      ]
    : [
        ChecklistTemplate(name: 'Travel', icon: 'flight', sortOrder: 0, items: [
          'Passport and ID',
          'Tickets and booking',
          'Charger and earphones',
          'Medicines',
          'Clothes for the days',
          'Toiletries',
          'Cash / card',
          'Confirm the flight time',
        ]),
        ChecklistTemplate(name: 'Camping trip', icon: 'tent', sortOrder: 1, items: [
          'Tent or shade',
          'Mats and blankets',
          'Firewood and lighter',
          'Water and ice',
          'Food and coffee',
          'Torch and batteries',
          'First-aid kit',
          'Check tyres and fuel',
        ]),
        ChecklistTemplate(name: 'Hospital visit', icon: 'hospital', sortOrder: 2, items: [
          'ID / insurance card',
          'Previous reports and tests',
          'Current medicines list',
          'Questions to ask',
        ]),
      ];

class ExtrasRepo {
  final Database db;
  ExtrasRepo(this.db);

  int _now() => AppClock.now().millisecondsSinceEpoch;

  // ---- deadlines ----
  Future<List<Deadline>> deadlines() async =>
      (await db.query('deadlines', orderBy: 'expires_on, id')).map(Deadline.fromMap).toList();

  Future<Deadline> insertDeadline(Deadline d) async {
    d.createdAt = _now();
    d.id = await db.insert('deadlines', d.toMap()..remove('id'));
    return d;
  }

  Future<void> updateDeadline(Deadline d) async {
    await db.update('deadlines', d.toMap()..remove('id'), where: 'id = ?', whereArgs: [d.id]);
  }

  Future<void> deleteDeadline(int id) async {
    await db.delete('deadlines', where: 'id = ?', whereArgs: [id]);
  }

  // ---- templates ----
  Future<List<ChecklistTemplate>> templates() async =>
      (await db.query('templates', orderBy: 'sort_order, id')).map(ChecklistTemplate.fromMap).toList();

  Future<void> seedTemplatesIfEmpty(bool arabic) async {
    final n = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM templates')) ?? 0;
    if (n > 0) return;
    for (final t in defaultTemplates(arabic)) {
      await db.insert('templates', t.toMap()..remove('id'));
    }
  }

  Future<ChecklistTemplate> insertTemplate(ChecklistTemplate t) async {
    t.sortOrder = (Sqflite.firstIntValue(await db.rawQuery('SELECT COALESCE(MAX(sort_order), -1) FROM templates')) ?? -1) + 1;
    t.id = await db.insert('templates', t.toMap()..remove('id'));
    return t;
  }

  Future<void> updateTemplate(ChecklistTemplate t) async {
    await db.update('templates', t.toMap()..remove('id'), where: 'id = ?', whereArgs: [t.id]);
  }

  Future<void> deleteTemplate(int id) async {
    await db.delete('templates', where: 'id = ?', whereArgs: [id]);
  }
}
