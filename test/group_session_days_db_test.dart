// spec 060 — أيام حصص المجموعة (للباقات) من الحضور الفعلي: حاضر/متأخر لأي طالب في المجموعة،
// من غير اليوم الملغي، ومن غير حضور الضيف، ومن غير الغياب.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:active_class/config/constants.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/session_override_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/session_guest.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DatabaseService db;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ac_pkgdays_');
    await databaseFactory.setDatabasesPath(dir.path);
    db = DatabaseService();
  });

  setUp(() async {
    final raw = await db.database;
    await raw.delete(TABLE_SESSION_OVERRIDES);
    await raw.delete(TABLE_ATTENDANCE);
    await raw.delete(TABLE_STUDENTS);
    await raw.delete(TABLE_GROUPS);
    await raw.delete(TABLE_SYNC_OUTBOX);
    PricingHelper.groupSessionDays = {};
  });

  Future<int> student(int gid, String code) => db.insertStudent(Student(
        name: code,
        code: code,
        groupId: gid,
        price: 100,
        createdAt: DateTime(2026, 8, 1),
        attendanceStart: DateTime(2026, 8, 1),
      ));

  Future<void> att(int sid, DateTime d, String status, {String? notes}) =>
      db.insertAttendance(
          Attendance(studentId: sid, date: d, status: status, notes: notes));

  test('اليوم حصة لو أي طالب حضر أو اتأخر، والغياب لوحده مش حصة', () async {
    final g = await db.insertGroup(Group(
        name: 'P', code: 'P-', price: 100, pricingType: GroupPricingType.package));
    final s1 = await student(g, 'P-1');
    final s2 = await student(g, 'P-2');
    await att(s1, DateTime(2026, 9, 1, 18), ATTENDANCE_PRESENT);
    await att(s2, DateTime(2026, 9, 1, 18), ATTENDANCE_ABSENT); // نفس اليوم: حصة واحدة
    await att(s2, DateTime(2026, 9, 4, 18), ATTENDANCE_LATE); // متأخر = حضر
    await att(s1, DateTime(2026, 9, 8, 18), ATTENDANCE_ABSENT); // غياب لوحده
    await att(s2, DateTime(2026, 9, 8, 18), ATTENDANCE_ABSENT);

    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[g],
        [DateTime(2026, 9, 1), DateTime(2026, 9, 4)]);
  });

  test('اليوم الملغي مش بيتعد', () async {
    final g = await db.insertGroup(Group(name: 'P', code: 'P-', price: 100));
    final s1 = await student(g, 'P-1');
    await att(s1, DateTime(2026, 9, 1, 18), ATTENDANCE_PRESENT);
    await att(s1, DateTime(2026, 9, 4, 18), ATTENDANCE_PRESENT);
    await db.insertSessionOverride(SessionOverride(
        groupId: g,
        date: DateTime(2026, 9, 4),
        type: SessionOverrideType.cancelled));

    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[g], [DateTime(2026, 9, 1)]);
  });

  test('حضور الضيف ما بيتعدش لمجموعته الأصلية', () async {
    final a = await db.insertGroup(Group(name: 'A', code: 'A-', price: 100));
    final b = await db.insertGroup(Group(name: 'B', code: 'B-', price: 100));
    final sb = await student(b, 'B-1');
    await att(sb, DateTime(2026, 9, 1, 18), ATTENDANCE_PRESENT,
        notes: guestNote(a)); // ضيف على A
    await att(sb, DateTime(2026, 9, 3, 18), ATTENDANCE_PRESENT);

    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[b], [DateTime(2026, 9, 3)]);
    expect(PricingHelper.groupSessionDays[a], isNull);
  });

  test('كل مجموعة بأيامها لوحدها', () async {
    final a = await db.insertGroup(Group(name: 'A', code: 'A-', price: 100));
    final b = await db.insertGroup(Group(name: 'B', code: 'B-', price: 100));
    final sa = await student(a, 'A-1');
    final sb = await student(b, 'B-1');
    await att(sa, DateTime(2026, 9, 1, 18), ATTENDANCE_PRESENT);
    await att(sb, DateTime(2026, 9, 2, 18), ATTENDANCE_PRESENT);

    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[a], [DateTime(2026, 9, 1)]);
    expect(PricingHelper.groupSessionDays[b], [DateTime(2026, 9, 2)]);
  });

  test('Group: حفظ وقراءة حقول الباقة من قاعدة البيانات', () async {
    final id = await db.insertGroup(Group(
      name: 'P',
      code: 'P-',
      price: 100,
      pricingType: GroupPricingType.package,
      packageSessions: 8,
      packageStartDate: DateTime(2026, 8, 14),
    ));
    final g = (await db.getAllGroups()).firstWhere((x) => x.id == id);
    expect(g.isPackage, isTrue);
    expect(g.packageSessions, 8);
    expect(g.packageStartDate, DateTime(2026, 8, 14));
  });

  test('طالب اتنقل: حضوره قبل تاريخ النقل ما بيتعدش لمجموعته الجديدة', () async {
    final a = await db.insertGroup(Group(name: 'A', code: 'A-', price: 100));
    final b = await db.insertGroup(Group(name: 'B', code: 'B-', price: 100));
    final moved = await db.insertStudent(Student(
      name: 'M',
      code: 'M-1',
      groupId: b,
      price: 100,
      createdAt: DateTime(2026, 8, 1),
      attendanceStart: DateTime(2026, 8, 1),
      groupSince: DateTime(2026, 10, 1),
    ));
    await att(moved, DateTime(2026, 9, 1, 18), ATTENDANCE_PRESENT); // كان في A
    await att(moved, DateTime(2026, 9, 3, 18), ATTENDANCE_PRESENT); // كان في A
    await att(moved, DateTime(2026, 10, 1, 18), ATTENDANCE_PRESENT); // يوم النقل: بيتعد
    await att(moved, DateTime(2026, 10, 4, 18), ATTENDANCE_PRESENT);

    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[b],
        [DateTime(2026, 10, 1), DateTime(2026, 10, 4)]);
    expect(PricingHelper.groupSessionDays[a], isNull);
  });

  test('Student: حفظ وقراءة groupSince', () async {
    final g = await db.insertGroup(Group(name: 'A', code: 'A-', price: 100));
    final id = await db.insertStudent(Student(
        name: 'S', code: 'S-1', groupId: g, price: 100, groupSince: DateTime(2026, 10, 1)));
    final back = (await db.getAllStudents()).firstWhere((x) => x.id == id);
    expect(back.groupSince, DateTime(2026, 10, 1));
  });

  test('نقل في نفس يوم الحضور: حضور قبل لحظة النقل يفضل للمجموعة القديمة', () async {
    final b = await db.insertGroup(Group(name: 'B', code: 'B-', price: 100));
    final moved = await db.insertStudent(Student(
      name: 'M',
      code: 'M-2',
      groupId: b,
      price: 100,
      createdAt: DateTime(2026, 8, 1),
      groupSince: DateTime(2026, 12, 1, 19, 30), // نُقل 7:30 م
    ));
    await att(moved, DateTime(2026, 12, 1, 18, 5), ATTENDANCE_PRESENT); // قبل النقل (في أ)

    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[b], isNull);

    // لو النقل كان قبل التسجيل (5 م) بيتعد للمجموعة الجديدة.
    final raw = await db.database;
    await raw.update(TABLE_STUDENTS,
        {COL_STUDENT_GROUP_SINCE: DateTime(2026, 12, 1, 17).toIso8601String()},
        where: '$COL_STUDENT_ID = ?', whereArgs: [moved]);
    await db.refreshGroupSessionDays();
    expect(PricingHelper.groupSessionDays[b], [DateTime(2026, 12, 1)]);
  });
}
