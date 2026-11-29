// spec 059 — computeMonthlyBreakdown بيستبعد من «لم يدفعوا» المجموعة اللي
// يوم نزولها لسه ما جاش، ويشمل اللي نزلت، في نفس الحساب.
import 'package:active_class/controllers/dashboard_controller.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final month = DateTime(2026, 10, 1);
  final prev = DateTime(2026, 9, 1);

  Group g(int id, {int? day}) => Group(
      id: id,
      name: 'مجموعة $id',
      pricingType: GroupPricingType.monthly,
      billingDay: day);

  Student st(int id, int groupId) => Student(
        id: id,
        name: 'طالب $id',
        code: 'S$id',
        groupId: groupId,
        price: 100,
        attendanceStart: DateTime(2026, 9, 1),
      );

  setUp(() {
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
    PricingHelper.prorateFirstMonth = false;
  });
  tearDown(() {
    PricingHelper.clock = DateTime.now;
    PricingHelper.billingDay = 1;
  });

  MonthlyPaymentBreakdown run(
      List<Student> students, Map<int?, Group> groups, DateTime now,
      {bool perGroup = true, bool landedFlag = true}) {
    PricingHelper.clock = () => now;
    return computeMonthlyBreakdown(
      students: students,
      paymentsByStudent: const {},
      groupById: groups,
      allAttendance: const [],
      month: month,
      prevMonth: prev,
      monthLanded: landedFlag,
      monthLandedFor:
          perGroup ? PricingHelper.monthLandedPredicate(month) : null,
    );
  }

  final groups = {
    1: g(1, day: 10), // اليوم 12 ⟹ نزلت
    2: g(2, day: 15), // لسه
    3: g(3), // العام = 1 ⟹ نزلت
  };
  final students = [st(1, 1), st(2, 2), st(3, 3)];

  test('يوم 12: «لم يدفعوا» بيشمل المجموعة 1 و3 ويستبعد 2', () {
    final r = run(students, groups, DateTime(2026, 10, 12, 12));
    final ids = r.unpaidEntries.map((e) => e.student.id).toSet();
    expect(ids, {1, 3});
    // المتوقع بيشمل الكل (العرض زي الأول، الاستبعاد من «لم يدفع» بس)
    expect(r.expected, 300);
  });

  test('يوم 15: الكل نزل', () {
    final r = run(students, groups, DateTime(2026, 10, 15, 12));
    expect(r.unpaidEntries.map((e) => e.student.id).toSet(), {1, 2, 3});
  });

  test('يوم 5: ما فيش نزل غير المجموعة 3 (اليوم العام 1)', () {
    final r = run(students, groups, DateTime(2026, 10, 5, 12));
    expect(r.unpaidEntries.map((e) => e.student.id).toSet(), {3});
  });

  test('مؤخّر (spec 059): الشهر السابق بيستنى يوم نزول المجموعة، والباقي زي ما هو',
      () {
    PricingHelper.billingArrears = true;
    // نعرض سبتمبر (الشهر السابق) يوم 12 أكتوبر: مجموعة 15 لسه، مجموعة 10 والعام نزلوا.
    PricingHelper.clock = () => DateTime(2026, 10, 12, 12);
    final p = PricingHelper.monthLandedPredicate(DateTime(2026, 9, 1));
    expect(p(groups[1]), true); // يوم 10
    expect(p(groups[2]), false); // يوم 15
    expect(p(groups[3]), true); // العام 1
    // الجاري في المؤخّر ما بيتغيّرش (قرار spec 036)
    final cur = PricingHelper.monthLandedPredicate(DateTime(2026, 10, 1));
    expect(cur(groups[2]), true);
    PricingHelper.billingArrears = false;
  });

  test('توافق: كل المجموعات على العام = نتيجة monthLanded الواحدة القديمة', () {
    final plain = {1: g(1), 2: g(2), 3: g(3)};
    for (final global in [1, 10, 20]) {
      PricingHelper.billingDay = global;
      for (final d in [3, 12, 22]) {
        final now = DateTime(2026, 10, d, 12);
        final perGroup = run(students, plain, now);
        final oldLanded = d >= global;
        final legacy =
            run(students, plain, now, perGroup: false, landedFlag: oldLanded);
        expect(perGroup.expected, legacy.expected, reason: '$global/$d');
        expect(perGroup.unpaidEntries.length, legacy.unpaidEntries.length,
            reason: '$global/$d');
      }
    }
  });
}
