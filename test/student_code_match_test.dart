// test/student_code_match_test.dart — بحث الماسحات المتسامح عن كود الطالب.
// الحالة الحقيقية: كارت QR مطبوع "G8- m07" وكود الطالب "G8-m07" (فيديو 2026-11-28).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:active_class/config/constants.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/utils/student_code_match.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('studentCodeKey', () {
    test('بيشيل المسافات ويصغّر الحروف', () {
      expect(studentCodeKey('G8- m07'), 'g8-m07');
      expect(studentCodeKey('  G8-M07  '), 'g8-m07');
      expect(studentCodeKey('G 8 - m 0 7'), 'g8-m07');
    });
    test('بيشيل المسافة الصلبة والتابات والأسطر', () {
      expect(studentCodeKey('G8- m07'), 'g8-m07');
      expect(studentCodeKey('G8-\tm07\n'), 'g8-m07');
    });
    test('بيشيل الحروف الخفية (اتجاه النص وعرض صفري وBOM)', () {
      final noisy = String.fromCharCodes([
        0x202B,
        ...'G8-'.runes,
        0x200F,
        0x200B,
        ...'m07'.runes,
        0x202C,
        0xFEFF
      ]);
      expect(studentCodeKey(noisy), 'g8-m07');
    });
    test('كودين مختلفين فعلًا مايتطابقوش', () {
      expect(studentCodeKey('G8-m07'), isNot(studentCodeKey('G8-m08')));
      expect(studentCodeKey(''), '');
    });
  });

  group('DatabaseService.getStudentByCodeLoose', () {
    late DatabaseService db;
    late int gid;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp('ac_code_match_');
      await databaseFactory.setDatabasesPath(dir.path);
      db = DatabaseService();
      gid = await db
          .insertGroup(Group(name: 'ع-سبت وثلاثاء 8:00 اولاد', price: 100));
      Future<void> add(String name, String code) async => db.insertStudent(
          Student(name: name, code: code, groupId: gid, price: 0));
      await add('فارس محمد رمضان', 'G8-m07');
      await add('منه جمال فارس', 'G8-f09');
      await add('طالب أ', 'A-1');
      await add('طالب ب', 'a-1'); // اختلاف حالة الحروف بس (UNIQUE حساس للحالة)
    });

    tearDownAll(() async {
      final raw = await db.database;
      await raw.delete(TABLE_SYNC_OUTBOX);
    });

    test('تطابق تام: بيرجّع الطالب', () async {
      expect(
          (await db.getStudentByCodeLoose('G8-m07'))?.name, 'فارس محمد رمضان');
    });

    test('كارت قديم فيه مسافة "G8- m07" بيلاقي فارس', () async {
      expect(
          (await db.getStudentByCodeLoose('G8- m07'))?.name, 'فارس محمد رمضان');
    });

    test('مسافات على الأطراف واختلاف حالة الحروف', () async {
      expect((await db.getStudentByCodeLoose('  g8-M07 '))?.name,
          'فارس محمد رمضان');
      expect((await db.getStudentByCodeLoose('G8-F09'))?.name, 'منه جمال فارس');
    });

    test('كود مش موجود → null', () async {
      expect(await db.getStudentByCodeLoose('G8- m99'), isNull);
      expect(await db.getStudentByCodeLoose('   '), isNull);
    });

    test('التطابق التام بيكسب على المتسامح (A-1 مش a-1)', () async {
      expect((await db.getStudentByCodeLoose('A-1'))?.name, 'طالب أ');
      expect((await db.getStudentByCodeLoose('a-1'))?.name, 'طالب ب');
    });

    test('لو المتسامح طابق أكتر من طالب → null (مانخمّنش)', () async {
      // "A -1" مش تطابق تام مع أي كود، ومفتاحه a-1 بيطابق طالبين.
      expect(await db.getStudentByCodeLoose('A -1'), isNull);
    });

    test('getStudentByCode الأصلي لسه تطابق تام (فحص تكرار الكود)', () async {
      expect(await db.getStudentByCode('G8- m07'), isNull);
      expect((await db.getStudentByCode('G8-m07'))?.name, 'فارس محمد رمضان');
    });
  });
}
