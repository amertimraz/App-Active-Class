// معاينة أثر تغيير نظام تسعير المجموعة على مديونية الطلاب.
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/group_pricing_preview.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    PricingHelper.clock = () => DateTime(2026, 12, 1, 12);
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
    PricingHelper.prorateFirstMonth = false;
    PricingHelper.groupSessionDays = {
      1: [for (var i = 0; i < 8; i++) DateTime(2026, 8, 14).add(Duration(days: 3 * i))],
    };
  });
  tearDown(() {
    PricingHelper.clock = DateTime.now;
    PricingHelper.groupSessionDays = {};
  });

  Student st(int id) => Student(
        id: id,
        name: 'ط$id',
        code: 'c$id',
        groupId: 1,
        price: 100,
        attendanceStart: DateTime(2026, 8, 14),
      );

  final monthly = Group(id: 1, name: 'ش');
  final pkg = Group(
    id: 1,
    name: 'ش',
    pricingType: GroupPricingType.package,
    packageSessions: 8,
    packageStartDate: DateTime(2026, 8, 14),
  );

  GroupPricingPreview run(Group a, Group b, List<Student> s,
          [Map<int, List<Payment>> pays = const {}]) =>
      previewGroupPricingChange(
        before: a,
        after: b,
        students: s,
        paymentsByStudent: pays,
        attendance: const <Attendance>[],
      );

  test('نفس الإعدادات: مفيش تغيير', () {
    final p = run(monthly, monthly, [st(1), st(2)]);
    expect(p.total, 2);
    expect(p.changed, 0);
    expect(p.summary((v) => v.toStringAsFixed(0)), contains('مفيش طالب'));
  });

  test('شهري → باقة: المديونية بتقل (5 شهور → باقة واحدة)', () {
    final p = run(monthly, pkg, [st(1), st(2)]);
    expect(p.decrease, 2);
    expect(p.increase, 0);
    expect(p.debtAfter, lessThan(p.debtBefore));
    expect(p.summary((v) => v.toStringAsFixed(0)), contains('هتقل'));
  });

  test('باقة → شهري: المديونية بتزيد', () {
    final p = run(pkg, monthly, [st(1)]);
    expect(p.increase, 1);
    expect(p.summary((v) => v.toStringAsFixed(0)), contains('هتزيد'));
  });

  test('مجموعة فاضية', () {
    expect(run(monthly, pkg, []).summary((v) => '$v'), contains('مفيش طلاب'));
  });
}
