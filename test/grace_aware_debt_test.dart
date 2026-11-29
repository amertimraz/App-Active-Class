// مهلة السماح: المديونية المعروضة (للطالب وولي الأمر) و«متأخر» متفقين،
// والشهر اللي لسه جوه المهلة مبيتحسبش — في المقدّم والمؤخّر (spec 059).
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/student_statement.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Student st() => Student(
        id: 1,
        name: 'ط',
        code: 'c',
        groupId: 1,
        price: 100,
        attendanceStart: DateTime(2026, 9, 1),
      );
  Group grp({int? day}) => Group(id: 1, name: 'ش', billingDay: day);
  // سبتمبر مدفوع (100) — الباقي بيتحدد بالشهر.
  final pays = [Payment(studentId: 1, date: DateTime(2026, 10, 1), amount: 100)];

  void at(int month, int day) =>
      PricingHelper.clock = () => DateTime(2026, month, day, 12);

  double shown(Group g, {int grace = 5}) => PricingHelper.graceAwareDebt(
      student: st(),
      group: g,
      allAttendance: const <Attendance>[],
      payments: pays,
      graceDays: grace);
  double raw(Group g) => PricingHelper.accumulatedDebt(
      student: st(),
      group: g,
      allAttendance: const <Attendance>[],
      payments: pays);
  bool overdue(Group g, {int grace = 5}) => PricingHelper.isOverdue(
      student: st(),
      group: g,
      allAttendance: const <Attendance>[],
      payments: pays,
      graceDays: grace);

  setUp(() {
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
    PricingHelper.prorateFirstMonth = false;
  });
  tearDown(() {
    PricingHelper.clock = DateTime.now;
    PricingHelper.billingArrears = false;
    PricingHelper.billingDay = 1;
  });

  group('مقدّم', () {
    test('جوه المهلة: الشهر الجاري مبيظهرش (أكتوبر + نوفمبر عليهم، نوفمبر في المهلة)',
        () {
      at(11, 3); // مهلة 5 أيام: 1..5
      expect(raw(grp()), 200);
      expect(shown(grp()), 100); // أكتوبر بس
    });
    test('بعد المهلة: الكل', () {
      at(11, 7);
      expect(shown(grp()), 200);
    });
  });

  group('مؤخّر (الباج): المهلة بتغطي الشهر اللي لسه نازل', () {
    test('يوم نزول 5، مهلة 5: يوم 5..9 مفيش مديونية معروضة ولا متأخر', () {
      PricingHelper.billingArrears = true;
      for (final d in [5, 7, 9]) {
        at(11, d);
        expect(raw(grp(day: 5)), 100, reason: 'raw يوم $d'); // أكتوبر نزل
        expect(shown(grp(day: 5)), 0, reason: 'shown يوم $d');
        expect(overdue(grp(day: 5)), false, reason: 'overdue يوم $d');
      }
    });
    test('بعد المهلة (يوم 10) أكتوبر يظهر ويبقى متأخر', () {
      PricingHelper.billingArrears = true;
      at(11, 10);
      expect(shown(grp(day: 5)), 100);
      expect(overdue(grp(day: 5)), true);
    });
    test('قبل يوم النزول: لسه مفيش (مش في المهلة، أكتوبر لسه ما نزلش)', () {
      PricingHelper.billingArrears = true;
      at(11, 3);
      expect(shown(grp(day: 5)), 0);
    });
    test('يوم 1 (الافتراضي) مع مهلة 3: يوم 1..3 جوه المهلة، يوم 4 متأخر', () {
      PricingHelper.billingArrears = true;
      at(11, 2);
      expect(shown(grp(), grace: 3), 0);
      expect(overdue(grp(), grace: 3), false);
      at(11, 4);
      expect(shown(grp(), grace: 3), 100);
      expect(overdue(grp(), grace: 3), true);
    });
  });

  group('مهلة 0 = بدون تغيير', () {
    test('المعروض = المتراكمة في الوضعين وكل الأيام', () {
      for (final arrears in [false, true]) {
        PricingHelper.billingArrears = arrears;
        for (final d in [1, 3, 5, 12, 28]) {
          at(11, d);
          expect(shown(grp(day: 5), grace: 0), raw(grp(day: 5)),
              reason: '$arrears/$d');
        }
      }
    });
  });

  group('تفاصيل المديونية = المعروض', () {
    test('الشهور في التفاصيل مجموعها يساوي المديونية المعروضة بعد المهلة', () {
      for (final arrears in [false, true]) {
        PricingHelper.billingArrears = arrears;
        for (final d in [2, 6, 12]) {
          at(11, d);
          final g = grp(day: arrears ? 5 : null);
          final rows = StudentStatement.build(
            student: st(),
            group: g,
            allAttendance: const <Attendance>[],
            payments: pays,
            now: DateTime(2026, 11, d, 12),
            graceDays: 5,
          ).unpaidMonths;
          expect(rows.fold<double>(0, (a, m) => a + m.remaining), shown(g),
              reason: '$arrears/$d');
        }
      }
    });
  });
}
