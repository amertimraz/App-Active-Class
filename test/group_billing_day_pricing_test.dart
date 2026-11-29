// spec 059 — PricingHelper بيحسب بيوم نزول المجموعة (الخاص أو العام).
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // الشهر الجاري = أكتوبر 2026. الطالب بدأ في سبتمبر (شهرين مستحقين: 100+100).
  DateTime oct(int d) => DateTime(2026, 10, d, 12);

  Group grp({int? billingDay, String type = GroupPricingType.monthly}) =>
      Group(id: 1, name: 'ش', pricingType: type, billingDay: billingDay);

  final student = Student(
    id: 1,
    name: 'ط',
    code: 'c',
    groupId: 1,
    price: 100,
    attendanceStart: DateTime(2026, 9, 1),
  );

  double debt(Group g, DateTime now) {
    PricingHelper.clock = () => now;
    return PricingHelper.accumulatedDebt(
      student: student,
      group: g,
      allAttendance: const <Attendance>[],
      payments: const [],
    );
  }

  bool overdue(Group g, DateTime now, {int grace = 0}) {
    PricingHelper.clock = () => now;
    return PricingHelper.isOverdue(
      student: student,
      group: g,
      allAttendance: const <Attendance>[],
      payments: const [],
      graceDays: grace,
    );
  }

  setUp(() {
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
    PricingHelper.prorateFirstMonth = false;
  });

  tearDown(() {
    PricingHelper.clock = DateTime.now;
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
  });

  group('يوم خاص للمجموعة', () {
    test('قبل اليوم: الشهر الجاري ما نزلش (100 بس)', () {
      expect(debt(grp(billingDay: 15), oct(10)), 100);
    });
    test('من اليوم: الشهر الجاري نزل (200)', () {
      expect(debt(grp(billingDay: 15), oct(15)), 200);
      expect(debt(grp(billingDay: 15), oct(20)), 200);
    });
    test('الخاص بيتقدّم على العام', () {
      PricingHelper.billingDay = 1;
      expect(debt(grp(billingDay: 15), oct(10)), 100);
      PricingHelper.billingDay = 20;
      expect(debt(grp(billingDay: 5), oct(10)), 200);
    });
  });

  group('بلا يوم خاص → العام (توافق 045)', () {
    test('العام = 10', () {
      PricingHelper.billingDay = 10;
      expect(debt(grp(), oct(5)), 100);
      expect(debt(grp(), oct(10)), 200);
    });
    test('العام = 1 والمجموعة بلا يوم: نفس القديم في أي يوم', () {
      for (final d in [1, 9, 15, 28]) {
        expect(debt(grp(), oct(d)), 200, reason: 'يوم $d');
      }
    });
    test('إرجاع الخاص لـ null بيتبع العام', () {
      PricingHelper.billingDay = 20;
      final g = grp(billingDay: 5);
      expect(debt(g, oct(10)), 200);
      expect(debt(g.copyWith(clearBillingDay: true), oct(10)), 100);
    });
  });

  group('المتأخر ومهلة السماح بيوم المجموعة', () {
    test('قبل يوم المجموعة: الجاري مش متأخر، الشهر السابق متأخر', () {
      // الشهر السابق (سبتمبر) لسه مدفوع 0 → متأخر في الحالتين
      expect(overdue(grp(billingDay: 15), oct(10)), true);
    });
    test('المهلة بتبدأ من يوم المجموعة', () {
      // يوم 15 + مهلة 5: يوم 17 جوه المهلة (آخر شهر محسوب = سبتمبر = 100 مستحق)
      // لسه متأخر لأن سبتمبر مش مدفوع. نختبر بدفع سبتمبر:
      PricingHelper.clock = () => oct(17);
      final paid = PricingHelper.isOverdue(
        student: student,
        group: grp(billingDay: 15),
        allAttendance: const <Attendance>[],
        payments: [
          // دفعة تغطي سبتمبر
          Payment(studentId: 1, date: DateTime(2026, 10, 1), amount: 100),
        ],
        graceDays: 5,
      );
      expect(paid, false); // داخل المهلة: الجاري مستبعد وسبتمبر مدفوع
      PricingHelper.clock = () => oct(21);
      final after = PricingHelper.isOverdue(
        student: student,
        group: grp(billingDay: 15),
        allAttendance: const <Attendance>[],
        payments: [Payment(studentId: 1, date: DateTime(2026, 10, 1), amount: 100)],
        graceDays: 5,
      );
      expect(after, true); // بعد المهلة: الجاري نزل ومش مدفوع
    });
  });

  group('مستثنيات', () {
    test('بالحصة: اليوم متجاهل', () {
      final g = grp(billingDay: 20, type: GroupPricingType.perSession);
      // بالحصة بلا حضور = صفر دايمًا، واليوم ما بيأثرش
      expect(debt(g, oct(5)), 0);
      expect(debt(g, oct(25)), 0);
    });
    test('مؤخّر + يوم المجموعة (spec 059): الشهر السابق ينزل من يوم المجموعة', () {
      PricingHelper.billingArrears = true;
      // الطالب بدأ سبتمبر: سبتمبر بينزل يوم N من أكتوبر.
      expect(debt(grp(billingDay: 15), oct(10)), 0); // لسه
      expect(debt(grp(billingDay: 15), oct(15)), 100); // نزل
      expect(debt(grp(billingDay: 15), oct(28)), 100); // الجاري مستبعد دايمًا
    });
    test('مؤخّر عند اليوم 1 = القديم تمامًا', () {
      PricingHelper.billingArrears = true;
      for (final d in [1, 10, 28]) {
        expect(debt(grp(), oct(d)), 100, reason: 'يوم $d');
      }
    });
    test('مؤخّر: يوم المجموعة بيتقدم على العام', () {
      PricingHelper.billingArrears = true;
      PricingHelper.billingDay = 20;
      expect(debt(grp(billingDay: 5), oct(10)), 100);
      expect(debt(grp(), oct(10)), 0);
    });
    test('مؤخّر + بالحصة: اليوم متجاهل', () {
      PricingHelper.billingArrears = true;
      final g = grp(billingDay: 20, type: GroupPricingType.perSession);
      expect(debt(g, oct(5)), 0);
    });
  });
}
