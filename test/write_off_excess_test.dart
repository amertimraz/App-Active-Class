import 'package:flutter_test/flutter_test.dart';

import 'package:active_class/config/constants.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/write_off_excess.dart';

void main() {
  setUp(() => PricingHelper.clock = () => DateTime(2026, 12, 8));
  tearDown(() => PricingHelper.clock = DateTime.now);

  // من أكتوبر لديسمبر بسعر 450 = 1350.
  final student = Student(
    id: 1,
    name: 'طالب',
    code: 'A-01',
    groupId: 1,
    price: 450,
    attendanceStart: DateTime(2026, 10, 1),
  );

  Payment writeOff(double amount) => Payment(
        studentId: 1,
        date: DateTime(2026, 10, 31),
        amount: amount,
        note: kDebtWriteOffNote,
        storedKind: PaymentKind.writeOff,
      );

  double added(Student after, List<Payment> payments) => addedWriteOffExcess(
        before: student,
        groupBefore: null,
        after: after,
        groupAfter: null,
        allAttendance: const [],
        payments: payments,
      );

  test('تخفيض السعر بعد الإسقاط بيعمل زيادة', () {
    expect(added(student.copyWith(price: 200), [writeOff(1350)]), 750);
  });

  test('تأخير بداية الحضور بيعمل زيادة', () {
    expect(
        added(student.copyWith(attendanceStart: DateTime(2026, 11, 1)),
            [writeOff(1350)]),
        450);
  });

  test('مفيش تنبيه من غير إسقاط', () {
    final collection =
        Payment(studentId: 1, date: DateTime(2026, 10, 1), amount: 1350);
    expect(added(student.copyWith(price: 200), [collection]), 0);
  });

  test('الزيادة مش أكبر من المُسقَط', () {
    expect(added(student.copyWith(price: 0), [writeOff(100)]), 100);
  });

  test('مفيش تنبيه لو لسه عليه أكتر من اللي اتسقط أو السعر زاد', () {
    expect(added(student.copyWith(price: 200), [writeOff(450)]), 0);
    expect(added(student.copyWith(price: 500), [writeOff(1350)]), 0);
    expect(added(student.copyWith(name: 'اسم جديد'), [writeOff(1350)]), 0);
  });
}
