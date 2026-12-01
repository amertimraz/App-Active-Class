// spec 060 — طالب دخل في نص باقة حصص: الباقة بتتحسب بسعرها العادي، والهنت في شاشات الدفع
// بيقترح سعر بنسبة اللي هيحضره؛ «اعتمد» بيسقط الفرق، ومن غيره بيتحاسب عادي.
import 'package:active_class/config/constants.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/widgets/package_shortfall_hint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  DateTime day(int i) => DateTime(2026, 8, 14).add(Duration(days: 3 * i));
  List<DateTime> days(int count) => [for (var i = 0; i < count; i++) day(i)];

  final pkgGroup = Group(
    id: 1,
    name: 'باقة',
    pricingType: GroupPricingType.package,
    packageSessions: 8,
    packageStartDate: DateTime(2026, 8, 14),
  );

  // طالب انضم بعد [missed] حصص من أول الباقة.
  Student joinedAfter(int missed, {double price = 100, double exempt = 0}) =>
      Student(
        id: 1,
        name: 'ط',
        code: 'c',
        groupId: 1,
        price: price,
        exemptPercent: exempt,
        attendanceStart: day(missed),
      );

  PackageShortfall? shortfall(Student s,
          {List<Payment> payments = const []}) =>
      PricingHelper.packageShortfall(
          student: s, group: pkgGroup, payments: payments);

  double debt(Student s, List<Payment> payments) =>
      PricingHelper.graceAwareDebt(
        student: s,
        group: pkgGroup,
        allAttendance: const <Attendance>[],
        payments: payments,
        graceDays: 0,
      );

  setUp(() {
    PricingHelper.clock = () => DateTime(2026, 12, 1, 12);
    PricingHelper.groupSessionDays = {1: days(8)};
  });

  tearDown(() {
    PricingHelper.clock = DateTime.now;
    PricingHelper.groupSessionDays = {};
  });

  group('الباقة بتتحسب بسعرها العادي حتى لو دخل في نصها', () {
    test('انضم بعد حصتين أو 6 حصص: الباقة الأولى كاملة 100', () {
      expect(debt(joinedAfter(2), const []), 100);
      expect(debt(joinedAfter(6), const []), 100);
    });

    test('انضم مع بداية باقة جديدة: بيدفع من اللي بعدها بس', () {
      PricingHelper.groupSessionDays = {1: days(16)};
      expect(debt(joinedAfter(8), const []), 100); // التانية بس
      expect(debt(joinedAfter(0), const []), 200);
    });
  });

  group('الهنت (packageShortfall)', () {
    test('بحصتين: 6 من 8 والسعر المقترح 75 والفرق 25', () {
      final s = shortfall(joinedAfter(2))!;
      expect(s.missed, 2);
      expect(s.size, 8);
      expect(s.attends, 6);
      expect(s.fullPrice, 100);
      expect(s.suggested, 75);
      expect(s.discount, 25);
      expect(s.missedLabel, 'بحصتين');
    });

    test('تقريب لأقرب 5 (120 × 5/8 = 75)', () {
      final s = shortfall(joinedAfter(3, price: 120))!;
      expect(s.suggested, 75);
    });

    test('تسمية العدد', () {
      PackageShortfall of(int m) => PackageShortfall(
          missed: m, size: 12, fullPrice: 100, suggested: 50);
      expect(of(1).missedLabel, 'بحصة');
      expect(of(3).missedLabel, 'بـ3 حصص');
      expect(of(11).missedLabel, 'بـ11 حصة');
    });

    test('مفيش هنت لو الطالب من بداية الباقة أو مع باقة جديدة', () {
      expect(shortfall(joinedAfter(0)), isNull);
      PricingHelper.groupSessionDays = {1: days(16)};
      expect(shortfall(joinedAfter(8)), isNull);
    });

    test('مفيش هنت لو اتخفّضت قبل كده أو دفع باقته أو معفى', () {
      final adjusted = [
        Payment(
            studentId: 1,
            date: DateTime(2026, 11, 1),
            amount: 25,
            note: kPackageProrateNote,
            storedKind: PaymentKind.writeOff),
      ];
      expect(shortfall(joinedAfter(2), payments: adjusted), isNull);
      expect(
          shortfall(joinedAfter(2), payments: [
            Payment(studentId: 1, date: DateTime(2026, 11, 1), amount: 100)
          ]),
          isNull);
      expect(shortfall(joinedAfter(2, exempt: 100)), isNull);
    });

    test('مجموعة مش باقة: مفيش هنت', () {
      final monthly = Group(id: 1, name: 'ش');
      expect(
          PricingHelper.packageShortfall(
              student: joinedAfter(2), group: monthly, payments: const []),
          isNull);
    });
  });

  group('اعتماد السعر المقترح', () {
    test('دفع 75 + إسقاط 25 ⟹ المديونية صفر', () {
      final s = joinedAfter(2);
      final hint = shortfall(s)!;
      final payments = [
        Payment(
            studentId: 1, date: DateTime(2026, 12, 1), amount: hint.suggested),
        Payment(
            studentId: 1,
            date: DateTime(2026, 12, 1),
            amount: hint.discount,
            note: kPackageProrateNote,
            storedKind: PaymentKind.writeOff),
      ];
      expect(debt(s, payments), 0);
      expect(shortfall(s, payments: payments), isNull);
    });

    test('من غير اعتماد: بيتحاسب بالسعر العادي (دفع 75 ⟹ باقي 25)', () {
      final s = joinedAfter(2);
      expect(
          debt(s, [
            Payment(studentId: 1, date: DateTime(2026, 12, 1), amount: 75)
          ]),
          25);
    });
  });

  group('الويدجت', () {
    Future<void> pump(WidgetTester t, PackageShortfall s,
        {bool applied = false,
        VoidCallback? onApply,
        VoidCallback? onUndo}) async {
      await t.pumpWidget(GetMaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        home: Scaffold(
          body: PackageShortfallHint(
            shortfall: s,
            applied: applied,
            onApply: onApply ?? () {},
            onUndo: onUndo ?? () {},
          ),
        ),
      ));
    }

    const s = PackageShortfall(
        missed: 2, size: 8, fullPrice: 100, suggested: 75);

    testWidgets('بيعرض التوضيح وزر الاعتماد، والضغط بينفّذ', (t) async {
      var applied = 0;
      await pump(t, s, onApply: () => applied++);
      expect(find.textContaining('أقل من الباقة بحصتين'), findsOneWidget);
      expect(find.textContaining('6 من 8 حصص'), findsOneWidget);
      expect(find.textContaining('لو ما اعتمدتوش بيتحاسب بالسعر العادي'),
          findsOneWidget);
      await t.tap(find.byIcon(Icons.check_rounded));
      expect(applied, 1);
    });

    testWidgets('بعد الاعتماد بيظهر زر التراجع', (t) async {
      var undone = 0;
      await pump(t, s, applied: true, onUndo: () => undone++);
      expect(find.textContaining('اتطبّق السعر المقترح'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      await t.tap(find.text('تراجع'));
      expect(undone, 1);
    });
  });
}
