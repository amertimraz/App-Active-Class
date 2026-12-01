// spec 060 — اقتراح تاريخ نقل للطلاب اللي اتنقلوا قبل ما التطبيق يسجّله.
import 'package:active_class/config/constants.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/transfer_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

Student st(int id, {int group = 1, DateTime? since}) => Student(
      id: id,
      name: 's$id',
      code: 'c$id',
      groupId: group,
      price: 100,
      createdAt: DateTime(2026, 8, 1),
      attendanceStart: DateTime(2026, 8, 1),
      groupSince: since,
    );

Attendance att(int sid, DateTime d) => Attendance(
    studentId: sid, date: d.add(const Duration(hours: 18)), status: ATTENDANCE_PRESENT);

void main() {
  final d = (int day) => DateTime(2026, 10, day);

  test('طالب كان وحده في أيام ثم بقى مع زمايله: يقترح أول يوم مشترك', () {
    // مجموعة فيها 1..4. الطالب 4 اتنقل: أيام 14 و18 وحده (من مجموعته القديمة)، وبعد كده مع الباقي.
    final students = [st(1), st(2), st(3), st(4)];
    final recs = [
      for (final day in [13, 17, 20, 24]) ...[att(1, d(day)), att(2, d(day)), att(3, d(day))],
      att(4, d(14)), att(4, d(18)), // أيام مجموعته القديمة
      att(4, d(20)), att(4, d(24)), // أيام المجموعة الحالية
    ];
    final s = suggestTransfers(students: students, attendance: recs);
    expect(s.length, 1);
    expect(s.single.student.id, 4);
    expect(s.single.isolatedDays, 2);
    expect(s.single.suggestedSince, d(20));
  });

  test('مفيش أيام منفردة: مفيش اقتراح', () {
    final students = [st(1), st(2), st(3)];
    final recs = [
      for (final day in [13, 17]) ...[att(1, d(day)), att(2, d(day)), att(3, d(day))],
    ];
    expect(suggestTransfers(students: students, attendance: recs), isEmpty);
  });

  test('اللي عنده groupSince بالفعل بيتخطّى', () {
    final students = [st(1), st(2), st(3), st(4, since: DateTime(2026, 10, 20))];
    final recs = [
      att(1, d(13)), att(2, d(13)), att(3, d(13)),
      att(4, d(14)),
    ];
    expect(suggestTransfers(students: students, attendance: recs), isEmpty);
  });

  test('مجموعة صغيرة (أقل من 3): بدون اقتراحات', () {
    final students = [st(1), st(2)];
    final recs = [att(1, d(13)), att(2, d(14))];
    expect(suggestTransfers(students: students, attendance: recs), isEmpty);
  });

  test('بداية المجموعة: طالب وحيد قبل ما زمايله ينضموا مش دليل', () {
    final late = DateTime(2026, 10, 10);
    final students = [
      st(1),
      Student(id: 2, name: 'b', code: 'b', groupId: 1, price: 1, attendanceStart: late, createdAt: late),
      Student(id: 3, name: 'c', code: 'c', groupId: 1, price: 1, attendanceStart: late, createdAt: late),
    ];
    final recs = [att(1, d(2)), att(1, d(5)), att(1, d(12)), att(2, d(12)), att(3, d(12))];
    expect(suggestTransfers(students: students, attendance: recs), isEmpty);
  });
}
