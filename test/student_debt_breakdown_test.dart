// تفاصيل المديونية في بروفايل الطالب = شهور كشف الحساب اللي لسه عليها متبقي،
// ومجموعها لازم يساوي «المديونية المتراكمة» المعروضة (نفس المصدر).
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/student_statement.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 20, 12);
  final group = Group(id: 1, name: 'ش', price: 90);
  Student st({double price = 90, DateTime? start}) => Student(
        id: 1,
        name: 'ط',
        code: 'c',
        groupId: 1,
        price: price,
        attendanceStart: start ?? DateTime(2026, 8, 8),
      );
  Payment pay(double a, {String? note}) =>
      Payment(studentId: 1, date: DateTime(2026, 9, 1), amount: a, note: note);

  setUp(() {
    PricingHelper.clock = () => now;
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
    PricingHelper.prorateFirstMonth = false;
  });
  tearDown(() => PricingHelper.clock = DateTime.now);

  StudentStatement build(Student s, List<Payment> p) => StudentStatement.build(
        student: s,
        group: group,
        allAttendance: const <Attendance>[],
        payments: p,
        now: now,
      );

  double debt(Student s, List<Payment> p) => PricingHelper.accumulatedDebt(
        student: s,
        group: group,
        allAttendance: const <Attendance>[],
        payments: p,
      );

  test('دفعتين غطّوا أغسطس وسبتمبر: المتبقي أكتوبر ونوفمبر', () {
    final s = st();
    final p = [pay(90), pay(90)];
    final rows = build(s, p).unpaidMonths;
    expect(rows.map((m) => m.month.month).toList(), [10, 11]);
    expect(rows.every((m) => m.remaining == 90), true);
    expect(rows.fold<double>(0, (a, m) => a + m.remaining), debt(s, p));
  });

  test('دفعة جزئية: الشهر الأقدم يتغطى أولًا والباقي يتحسب عليه', () {
    final s = st();
    final p = [pay(130)]; // أغسطس 90 + 40 من سبتمبر
    final rows = build(s, p).unpaidMonths;
    expect(rows.first.month.month, 9);
    expect(rows.first.remaining, 50);
    expect(rows.first.due, 90);
    expect(rows.fold<double>(0, (a, m) => a + m.remaining), debt(s, p));
  });

  test('بلا دفعات: كل الشهور من البداية لحد الجاري', () {
    final s = st();
    final rows = build(s, const []).unpaidMonths;
    expect(rows.map((m) => m.month.month).toList(), [8, 9, 10, 11]);
    expect(rows.fold<double>(0, (a, m) => a + m.remaining), debt(s, const []));
  });

  test('مؤخّر + يوم نزول: شهر نوفمبر مش في التفاصيل ولا المديونية', () {
    PricingHelper.billingArrears = true;
    PricingHelper.billingDay = 10;
    final s = st();
    final rows = build(s, const []).unpaidMonths;
    // يوم 20 ≥ 10: آخر شهر نزل = أكتوبر
    expect(rows.map((m) => m.month.month).toList(), [8, 9, 10]);
    expect(rows.fold<double>(0, (a, m) => a + m.remaining), debt(s, const []));
  });

  test('مسدّد بالكامل: مفيش تفاصيل', () {
    final s = st();
    final p = [pay(360)];
    expect(build(s, p).unpaidMonths, isEmpty);
    expect(debt(s, p), 0);
  });
}
