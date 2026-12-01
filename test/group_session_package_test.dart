// spec 060 — باقة الحصص: المديونية بتنزل بعدد حصص المجموعة (مش بالتقويم).
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // أيام حصص: [count] يوم بين 14 أغسطس 2026 وبعده (كل 3 أيام).
  List<DateTime> days(int count, {DateTime? from}) {
    final first = from ?? DateTime(2026, 8, 14);
    return [for (var i = 0; i < count; i++) first.add(Duration(days: 3 * i))];
  }

  Group pkg({
    int sessions = 8,
    DateTime? start,
    bool configured = true,
    int? billingDay,
  }) =>
      Group(
        id: 1,
        name: 'باقة',
        pricingType: GroupPricingType.package,
        packageSessions: sessions,
        packageStartDate: configured ? (start ?? DateTime(2026, 8, 14)) : null,
        billingDay: billingDay,
      );

  Student student({
    DateTime? since,
    double price = 100,
    double exempt = 0,
  }) =>
      Student(
        id: 1,
        name: 'ط',
        code: 'c',
        groupId: 1,
        price: price,
        exemptPercent: exempt,
        attendanceStart: since ?? DateTime(2026, 8, 14),
      );

  double debt(Group g, Student s, {double paid = 0, int grace = 0}) =>
      PricingHelper.graceAwareDebt(
        student: s,
        group: g,
        allAttendance: const <Attendance>[],
        payments: paid > 0
            ? [Payment(studentId: 1, date: DateTime(2026, 11, 1), amount: paid)]
            : const [],
        graceDays: grace,
      );

  setUp(() {
    PricingHelper.clock = () => DateTime(2026, 12, 1, 12);
    PricingHelper.billingDay = 1;
    PricingHelper.billingArrears = false;
    PricingHelper.prorateFirstMonth = false;
    PricingHelper.groupSessionDays = {};
  });

  tearDown(() {
    PricingHelper.clock = DateTime.now;
    PricingHelper.groupSessionDays = {};
  });

  group('الباقات المستحقة', () {
    test('أقل من 8 حصص: صفر', () {
      PricingHelper.groupSessionDays = {1: days(7)};
      expect(debt(pkg(), student()), 0);
    });

    test('8 حصص بالظبط: باقة واحدة (100)', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      expect(debt(pkg(), student()), 100);
    });

    test('16 حصة: باقتين (200)', () {
      PricingHelper.groupSessionDays = {1: days(16)};
      expect(debt(pkg(), student()), 200);
    });

    test('مثال المدرس: 26 يوم حصة، مدفوع 200 ⟹ 3 باقات − 200 = 100', () {
      PricingHelper.groupSessionDays = {1: days(26)};
      final g = pkg();
      expect(debt(g, student(), paid: 200), 100);
      final p = PricingHelper.packageProgress(g);
      expect(p.completed, 3);
      expect(p.inCurrent, 2);
      expect(p.size, 8);
    });

    test('مفيش حصص في شهر ⟹ مفيش مديونية جديدة', () {
      PricingHelper.groupSessionDays = {1: days(16)};
      PricingHelper.clock = () => DateTime(2027, 3, 1);
      expect(debt(pkg(), student()), 200); // نفس الـ200، ماتزدش بالتقويم
    });

    test('رصيد مدفوع أكتر: المديونية صفر مش سالبة', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      expect(debt(pkg(), student(), paid: 500), 0);
    });

    test('إعفاء 50%: نص سعر الباقة', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      expect(debt(pkg(), student(exempt: 50)), 50);
    });

    test('عدد حصص مخصص (12)', () {
      PricingHelper.groupSessionDays = {1: days(24)};
      expect(debt(pkg(sessions: 12), student()), 200);
    });
  });

  group('تاريخ البداية', () {
    test('الحصص قبل تاريخ البداية ما بتتعدّش في الباقة', () {
      PricingHelper.groupSessionDays = {1: days(16)};
      // البداية = بعد 8 حصص: يبقى 8 حصص بس بعدها.
      final start = DateTime(2026, 8, 14).add(const Duration(days: 3 * 8));
      final g = pkg(start: start);
      expect(PricingHelper.packageSessionDays(g).length, 8);
    });

    test('مجموعة باقة من غير تاريخ بداية ⟹ بتتحسب شهري', () {
      PricingHelper.groupSessionDays = {1: days(26)};
      // أغسطس..ديسمبر = 5 شهور × 100.
      expect(debt(pkg(configured: false), student()), 500);
    });

    test('بداية 1 ديسمبر: الشهور قبله شهرية (سبتمبر-نوفمبر = 300)', () {
      PricingHelper.groupSessionDays = {1: days(26)};
      final g = pkg(start: DateTime(2026, 12, 1));
      final s = student(since: DateTime(2026, 9, 1));
      // قبل البداية: سبتمبر + أكتوبر + نوفمبر = 300. وبعدها صفر باقات.
      expect(debt(g, s, paid: 200), 100);
    });
  });

  group('طالب انضم في نص الباقة', () {
    test('الباقة اللي دخل فيها بتتحسب بسعرها العادي (التخفيض بيتم من شاشة الدفع)', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      // انضم بعد حصتين.
      final s = student(since: DateTime(2026, 8, 14).add(const Duration(days: 3 * 2)));
      expect(debt(pkg(), s), 100);
    });

    test('انضم بعد 6 حصص: باقتين مكتملتين بعد 16 حصة (200)', () {
      PricingHelper.groupSessionDays = {1: days(16)};
      final s = student(since: DateTime(2026, 8, 14).add(const Duration(days: 3 * 6)));
      expect(debt(pkg(), s), 200);
    });

    test('انضم مع بداية باقة جديدة: من اللي بعدها', () {
      PricingHelper.groupSessionDays = {1: days(16)};
      final s = student(since: DateTime(2026, 8, 14).add(const Duration(days: 3 * 8)));
      expect(debt(pkg(), s), 100);
    });
  });

  group('حالة الدفع (packagePayState)', () {
    PackagePayState? state(Group g, Student s, {double paid = 0}) {
      final d = debt(g, s, paid: paid);
      return PricingHelper.packagePayState(student: s, group: g, debt: d);
    }

    test('ولا باقة اتقفلت: باقة جارية (حتى لو ما دفعش)', () {
      PricingHelper.groupSessionDays = {1: days(5)};
      expect(state(pkg(), student()), PackagePayState.running);
    });

    test('اتقفلت باقة ودفعها: مدفوع بالكامل', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      expect(state(pkg(), student(), paid: 100), PackagePayState.paidUp);
    });

    test('دفع وبدأت باقة جديدة (9 حصص): لسه مدفوع بالكامل', () {
      PricingHelper.groupSessionDays = {1: days(9)};
      expect(state(pkg(), student(), paid: 100), PackagePayState.paidUp);
    });

    test('اتقفلت باقة وما دفعش: عليه مبلغ، مفيش حالة', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      expect(state(pkg(), student()), isNull);
    });

    test('مجموعة مش باقة أو معفى بالكامل: مفيش حالة', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      expect(
          PricingHelper.packagePayState(
              student: student(), group: Group(id: 1, name: 'ش'), debt: 0),
          isNull);
      expect(state(pkg(), student(exempt: 100)), isNull);
    });

    test('عدد الباقات اللي اتقفلت على الطالب', () {
      PricingHelper.groupSessionDays = {1: days(17)};
      expect(PricingHelper.packagesClosedFor(student(), pkg()), 2);
      expect(PricingHelper.packagesClosedFor(student(), Group(id: 1, name: 'ش')), 0);
    });
  });

  group('مدفوعة مقدّمًا (packagePaidAhead) لأي رقم باقة', () {
    bool ahead(Group g, Student s, double paid) => PricingHelper.packagePaidAhead(
          student: s,
          group: g,
          payments: paid > 0
              ? [Payment(studentId: 1, date: DateTime(2026, 11, 1), amount: paid)]
              : const [],
          allAttendance: const <Attendance>[],
        );

    test('الباقة الأولى: دفع 100 قبل ما تتقفل', () {
      PricingHelper.groupSessionDays = {1: days(3)};
      expect(ahead(pkg(), student(), 100), isTrue);
      expect(ahead(pkg(), student(), 0), isFalse);
      expect(ahead(pkg(), student(), 50), isFalse);
    });

    test('بعد اكتمال باقة ودفعها: مش مقدّمًا لحد ما يدفع الباقة الجاية', () {
      PricingHelper.groupSessionDays = {1: days(10)}; // باقة اتقفلت + 2 في الجديدة
      expect(ahead(pkg(), student(), 100), isFalse); // دافع المقفولة بس
      expect(ahead(pkg(), student(), 200), isTrue); // دافع الجاية كمان
    });

    test('مش باقة أو معفى بالكامل: لأ', () {
      PricingHelper.groupSessionDays = {1: days(3)};
      expect(ahead(Group(id: 1, name: 'ش'), student(), 500), isFalse);
      expect(ahead(pkg(), student(exempt: 100), 500), isFalse);
    });
  });

  group('مهلة السماح', () {
    test('بتتحسب من يوم اكتمال الباقة', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      final g = pkg();
      final completed = PricingHelper.packageCompletionDates(g).single;
      PricingHelper.clock = () => completed.add(const Duration(days: 2, hours: 10));
      expect(debt(g, student(), grace: 5), 0); // لسه جوه المهلة
      PricingHelper.clock = () => completed.add(const Duration(days: 5, hours: 10));
      expect(debt(g, student(), grace: 5), 100); // المهلة خلصت
    });
  });

  group('يوم نزول المديونية والمقدّم/المؤخّر ما بيأثروش', () {
    test('يوم خاص أو عام أو مؤخّر: نفس النتيجة', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      final base = debt(pkg(), student());
      PricingHelper.billingDay = 20;
      PricingHelper.billingArrears = true;
      expect(debt(pkg(billingDay: 15), student()), base);
      expect(PricingHelper.billingDayFor(pkg(billingDay: 15)), 1);
    });
  });

  group('الأيام الشهرية', () {
    test('monthlyDue لشهر اكتملت فيه باقة = سعرها، ولشهر بلا اكتمال = صفر', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      final g = pkg();
      final done = PricingHelper.packageCompletionDates(g).single;
      final s = student();
      double due(DateTime m) => PricingHelper.monthlyDue(
          student: s, group: g, month: m, allAttendance: const []);
      expect(due(DateTime(done.year, done.month, 1)), 100);
      expect(due(DateTime(2027, 1, 1)), 0);
    });
  });

  group('طالب اتنقل لمجموعة الباقة (groupSince)', () {
    test('بيتعامل كطالب جديد: الباقات اللي اتقفلت قبل نقله ما بتتحسبش عليه', () {
      // 16 حصة للمجموعة = باقتين مقفولتين. دخلها بعد الحصة الـ16 (حضوره القديم كان في مجموعة تانية).
      PricingHelper.groupSessionDays = {1: days(16)};
      final moved = Student(
        id: 1,
        name: 'ط',
        code: 'c',
        groupId: 1,
        price: 100,
        attendanceStart: DateTime(2026, 8, 14), // بداية حضوره الأصلية
        groupSince: DateTime(2026, 8, 14).add(const Duration(days: 3 * 16)),
      );
      expect(debt(pkg(), moved), 0);
      // من غير groupSince كان هيتحاسب على الباقتين (200).
      expect(debt(pkg(), student()), 200);
    });

    test('انضم في نص باقة: hint النقص محسوب من تاريخ النقل', () {
      PricingHelper.groupSessionDays = {1: days(8)};
      final moved = Student(
        id: 1,
        name: 'ط',
        code: 'c',
        groupId: 1,
        price: 100,
        attendanceStart: DateTime(2026, 8, 14),
        groupSince: DateTime(2026, 8, 14).add(const Duration(days: 3 * 6)),
      );
      final sf = PricingHelper.packageShortfall(
          student: moved, group: pkg(), payments: const [])!;
      expect(sf.missed, 6);
    });
  });
}
