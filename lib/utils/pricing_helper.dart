// lib/utils/pricing_helper.dart
import 'package:active_class/config/constants.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/archive_periods.dart';
import 'package:active_class/utils/billing_day.dart';

/// حساب المستحق الشهري على طالب، مراعيًا نوع تسعير مجموعته:
/// - شهري: سعر ثابت (زي ما كان دايمًا).
/// - بالحصة: سعر الحصة الواحدة × عدد الحصص اللي حضرها الطالب فعليًا
///   في الشهر المطلوب (من سجل الحضور)، ثم تُطبَّق نسبة الإعفاء لو موجودة.
class PricingHelper {
  // ── نظام تحصيل الاشتراك الشهري (spec 012) ─────────────────────────
  // بيتظبطوا من SettingsController عند تحميل الإعدادات وعند أي تغيير —
  // نفس نمط DatabaseService.teamModeEnabled. الافتراضي = السلوك القديم
  // بالظبط (مقدّم، بدون حساب نسبي).
  static bool billingArrears = false;
  static bool prorateFirstMonth = false;
  // spec 045/059 — يوم نزول المديونية (1..28)؛ 1 = السلوك القديم. في المؤخّر
  // معناه يوم نزول الشهر السابق. راجع lib/utils/billing_day.dart.
  static int billingDay = 1;

  /// الساعة اللي الحسابات بتعتمد عليها — قابلة للتبديل في الاختبارات بس.
  static DateTime Function() clock = DateTime.now;

  /// spec 059 — اليوم الفعلي لنزول مديونية [group]: يوم المجموعة الخاص لو
  /// موجود وإلا العام. بالحصة = 1 (بيتجاهل اليوم). في المؤخّر اليوم معناه يوم
  /// نزول الشهر السابق (راجع lib/utils/billing_day.dart).
  static int billingDayFor(Group? group) => effectiveBillingDayFor(
        groupBillingDay: group?.billingDay,
        // spec 060 — باقة الحصص زي بالحصة: النزول بعدد الحصص مش بتاريخ.
        isPerSession:
            (group?.isPerSession ?? false) || (group?.isPackage ?? false),
        globalBillingDay: billingDay,
      );

  /// spec 059 — دالة «هل شهر [month] نزل لمجموعة؟» للشاشات المجمّعة
  /// (computeMonthlyBreakdown). في المقدّم كل مجموعة بيومها الفعلي. في المؤخّر
  /// الكارت ما بيتغيّرش (قرار spec 036) إلا إن الشهر السابق ما ينزلش قبل
  /// يوم نزول المجموعة (عند اليوم 1 ما بيتغيّرش أي حاجة).
  static bool Function(Group?) monthLandedPredicate(DateTime month) =>
      (Group? g) {
        final day = billingDayFor(g);
        final now = clock();
        if (billingArrears) {
          final m = DateTime(month.year, month.month, 1);
          final prev = DateTime(now.year, now.month - 1, 1);
          return !(m == prev && now.day < day);
        }
        return monthHasLanded(
          month: month,
          now: now,
          arrears: false,
          billingDay: day,
        );
      };

  // ── باقة الحصص (spec 060) ───────────────────────────────────────────
  // groupId → أيام حصص المجموعة (تاريخ بلا وقت، مرتبة تصاعديًا): كل يوم فيه حضور
  // (حاضر/متأخر) لأي طالب في المجموعة، من غير اليوم الملغي. بتتحدّث من
  // DatabaseService.refreshGroupSessionDays (نفس نمط archivePeriods) — محتاجين
  // كل طلاب المجموعة، ومش كل المستدعين بيبعتوا حضور المجموعة كله.
  static Map<int, List<DateTime>> groupSessionDays = {};

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// أيام حصص مجموعة الباقة من تاريخ البداية (مرتبة). فاضية لو مفيش تاريخ بداية.
  static List<DateTime> packageSessionDays(Group group) {
    final start = group.packageStartDate;
    final id = group.id;
    if (start == null || id == null) return const [];
    final from = _day(start);
    return (groupSessionDays[id] ?? const <DateTime>[])
        .where((d) => !d.isBefore(from))
        .toList();
  }

  /// تواريخ اكتمال باقات المجموعة (الحصة N، 2N، ...).
  static List<DateTime> packageCompletionDates(Group group) {
    final days = packageSessionDays(group);
    final n = group.effectivePackageSessions;
    return [for (var i = n; i <= days.length; i += n) days[i - 1]];
  }

  /// تقدّم الباقة الجارية لمجموعة: [inCurrent] حصص من [size]، و[completed] باقات اتقفلت.
  static ({int completed, int inCurrent, int size}) packageProgress(
      Group group) {
    final n = group.effectivePackageSessions;
    final k = packageSessionDays(group).length;
    return (completed: k ~/ n, inCurrent: k % n, size: n);
  }

  /// تاريخ انضمام الطالب لمجموعة الباقة الحالية: الأحدث بين بداية حضوره وتاريخ نقله لها
  /// (spec 060). طالب اتنقل بيتعامل كطالب جديد في المجموعة الجديدة.
  static DateTime? _packageJoin(Student student) {
    final a = student.attendanceStart ?? student.createdAt;
    final g = student.groupSince;
    if (a == null) return g;
    if (g == null) return a;
    return g.isAfter(a) ? g : a;
  }

  /// الباقة الأولى (من 0) اللي بتتحسب على [student]: الباقة اللي فيها أول حصة ليه (من
  /// تاريخ انضمامه). بتتحسب بسعرها العادي؛ لو دخل متأخر في نصها المدرّس بيقرر
  /// يخفّضها وقت الدفع (راجع [packageShortfall]). من قبل تاريخ البداية = من الأولى.
  static int _firstChargeablePackage(
      Student student, Group group, List<DateTime> days) {
    final since = _packageJoin(student);
    if (since == null) return 0;
    final joined = _day(since);
    final before = days.where((d) => d.isBefore(joined)).length;
    return before ~/ group.effectivePackageSessions;
  }

  /// حالة طالب مجموعة باقة حصص مالوش مديونية (بعد مراجعة الدفع):
  /// [PackagePayState.running] = ولا باقة اتقفلت عليه لسه (مفيش مستحق من الأساس)،
  /// [PackagePayState.paidUp] = اتقفلت عليه باقة أو أكتر وكلها اتدفعت.
  /// null لو مش مجموعة باقة، أو معفى بالكامل، أو عليه مبلغ ([debt] > 0).
  static PackagePayState? packagePayState({
    required Student student,
    required Group? group,
    required double debt,
  }) {
    if (!_packageActive(group) || student.isFullyExempt || debt > 0.01) {
      return null;
    }
    return chargeablePackageDates(student, group!).isNotEmpty
        ? PackagePayState.paidUp
        : PackagePayState.running;
  }

  /// الباقة الجارية مدفوعة مقدّمًا؟ = رصيد الطالب الزايد عن المستحق (المدفوع − إجمالي
  /// المستحق لحد دلوقتي) بيغطي سعر باقة. بيشتغل لأي رقم باقة، مش الأولى بس.
  static bool packagePaidAhead({
    required Student student,
    required Group? group,
    required List<Payment> payments,
    required List<Attendance> allAttendance,
    List<Student>? siblingGroupMembers,
  }) {
    if (!_packageActive(group) || student.isFullyExempt) return false;
    final price = packagePrice(student, siblingGroupMembers);
    if (price <= 0) return false;
    final due = totalDueThrough(
      student: student,
      group: group,
      allAttendance: allAttendance,
      month: clock(),
      siblingGroupMembers: siblingGroupMembers,
    );
    final paid = payments.fold<double>(0, (s, p) => s + p.amount);
    return paid - due >= price - 0.5;
  }

  /// عدد الباقات اللي اتقفلت وبتتحسب على [student] (0 لو مش مجموعة باقة).
  static int packagesClosedFor(Student student, Group? group) =>
      _packageActive(group) ? chargeablePackageDates(student, group!).length : 0;

  /// سعر باقة الحصص على [student] (بعد الإعفاء، وبسعر الإخوة لو ينطبق).
  static double packagePrice(Student student, List<Student>? siblingGroupMembers) =>
      student.isFullyExempt
          ? 0
          : _flatBase(student, clock(), siblingGroupMembers) *
              (1 - student.exemptPercent / 100);

  /// spec 060 — طالب دخل في نص باقة: كام حصة من أول باقة ليه فاتته قبل انضمامه، وسعر مقترح
  /// بنسبة الحصص اللي هيحضرها (مقرّب لأقرب 5). بيرجّع null لو مفيش نقص، أو اتخفّض قبل كده
  /// ([kPackageProrateNote])، أو الطالب دفع أول باقته بالفعل.
  static PackageShortfall? packageShortfall({
    required Student student,
    required Group? group,
    required List<Payment> payments,
    List<Student>? siblingGroupMembers,
  }) {
    if (!_packageActive(group) || student.isFullyExempt) return null;
    final g = group!;
    if (payments.any((p) => p.isWriteOff && p.note == kPackageProrateNote)) {
      return null;
    }
    final days = packageSessionDays(g);
    final since = _packageJoin(student);
    if (since == null) return null;
    final joined = _day(since);
    final n = g.effectivePackageSessions;
    final missed = days.where((d) => d.isBefore(joined)).length % n;
    if (missed <= 0) return null;
    final full = _flatBase(student, clock(), siblingGroupMembers) *
        (1 - student.exemptPercent / 100);
    if (full <= 0) return null;
    final paid = payments.fold<double>(0, (s, p) => s + p.amount);
    if (paid >= full - 0.5) return null;
    final suggested = _roundTo5(full * (n - missed) / n).clamp(0.0, full);
    if (suggested >= full) return null;
    return PackageShortfall(
        missed: missed, size: n, fullPrice: full, suggested: suggested);
  }

  /// تواريخ اكتمال الباقات اللي بتتحسب على [student] (من أول باقة تخصه).
  static List<DateTime> chargeablePackageDates(Student student, Group group) {
    final days = packageSessionDays(group);
    final first = _firstChargeablePackage(student, group, days);
    final all = packageCompletionDates(group);
    return first >= all.length ? const [] : all.sublist(first);
  }

  /// الباقات اللي اتقفلت جوه شهر [month] وبتتحسب على الطالب.
  static int packagesChargedInMonth({
    required Student student,
    required Group group,
    required DateTime month,
  }) =>
      chargeablePackageDates(student, group)
          .where((c) => c.year == month.year && c.month == month.month)
          .length;

  /// مجموعة باقة جاهزة للحساب (فيها تاريخ بداية)؟ غير كده بتتحسب شهري.
  static bool _packageActive(Group? g) =>
      g != null && g.isPackage && g.packageStartDate != null;

  /// الشهر ده بعد/على شهر تاريخ بداية الباقة؟ (قبله بتتحسب بالنظام الشهري القديم).
  static bool _inPackageEra(Group g, DateTime month) {
    final s = g.packageStartDate!;
    return !DateTime(month.year, month.month, 1)
        .isBefore(DateTime(s.year, s.month, 1));
  }

  /// آخر شهر يتحسب بالنظام الشهري القديم لمجموعة باقة (الشهر قبل شهر البداية).
  static DateTime _lastOldEraMonth(Group g) {
    final s = g.packageStartDate!;
    return DateTime(s.year, s.month - 1, 1);
  }

  /// مجموع الباقات اللي اتقفلت لحد [asOf] (شاملًا) × سعر الباقة (مع الإعفاء).
  static double _packageDueAsOf({
    required Student student,
    required Group group,
    required DateTime asOf,
    List<Student>? siblingGroupMembers,
  }) {
    final cutoff = _day(asOf);
    var total = 0.0;
    for (final c in chargeablePackageDates(student, group)) {
      if (c.isAfter(cutoff)) continue;
      total += _flatBase(student, c, siblingGroupMembers) *
          (1 - student.exemptPercent / 100);
    }
    return total;
  }

  // فترات أرشفة الطلاب (studentId → فترات) من سجل أحداث الأرشفة. بتتحدّث
  // من DatabaseService (عند قراءة الطلاب وعند الأرشفة/الاستعادة).
  static Map<int, List<ArchivePeriod>> archivePeriods = {};

  /// الشهر [monthStart] (أول الشهر) كان الطالب مؤرشف فيه بالكامل؟ أرشفة في
  /// نص الشهر بتحسب الشهر ده كامل؛ الشهور بعده (لحد الاستعادة) لأ.
  static bool isPausedMonth(Student student, DateTime monthStart) {
    final periods = <ArchivePeriod>[
      ...?archivePeriods[student.id],
    ];
    // بيانات قديمة: مؤرشف من غير أحداث → نعتمد على تاريخ الأرشفة.
    if (student.isArchived &&
        student.archivedAt != null &&
        !periods.any((p) => p.isOpen)) {
      periods.add(ArchivePeriod(student.archivedAt!, null));
    }
    for (final p in periods) {
      // الفترة المفتوحة بتسري بس لو الطالب فعلًا مؤرشف دلوقتي.
      if (p.isOpen && !student.isArchived) continue;
      if (p.coversMonth(monthStart)) return true;
    }
    return false;
  }

  static double _roundTo5(double x) => (x / 5).round() * 5.0;

  /// آخر شهر مستحق فعليًا لطلب "لحد شهر [requested]". في وضع "مؤخّر"
  /// بيتقيّد بآخر شهر **مكتمل** (الشهر الحالي − 1) — فطالب مديونيته كلها
  /// من الشهر الجاري يظهر بصفر لحد ما الشهر يخلص. idempotent.
  static DateTime _effectiveLastMonth(DateTime requested, Group? group) =>
      effectiveLastMonthFor(
        requested: requested,
        now: clock(),
        arrears: billingArrears,
        billingDay: billingDayFor(group),
      );

  static int sessionsAttended({
    required Student student,
    required DateTime month,
    required List<Attendance> allAttendance,
  }) {
    return allAttendance
        .where((a) =>
            a.studentId == student.id &&
            // "متأخر" حصة محضورة كاملة زي "حاضر" (spec 011)
            attendanceCountsAsPresent(a.status) &&
            a.date.year == month.year &&
            a.date.month == month.month)
        .length;
  }

  /// عدد أعضاء مجموعة إخوة طالب معيّن (بحد أقصى 3) — لو الطالب مش
  /// مربوط أصلاً بيرجع 1. راجع specs/007-three-sibling-support.
  static int siblingGroupSize(Student student, List<Student> allStudents) {
    if (student.siblingGroupId == null) return 1;
    final count = allStudents
        .where((s) => s.siblingGroupId == student.siblingGroupId)
        .length;
    return count >= 1 ? count : 1;
  }

  /// spec 035 — العدد اللي المبلغ المشترك (siblingsTotal) اتحسب عليه
  /// آخر مرة المدرّس اتخذ قرار واعي (ربط أولي، أو تأكيد/تعديل بعد خروج
  /// عضو). ده القاسم الفعلي في [monthlyDue] — مش العدد الحي — عشان
  /// خروج عضو ميقفزش بمديونية الباقيين قبل قرار واعي (FR-004). لو
  /// null (بيانات قديمة قبل الميزة دي، أو طالب مش في مجموعة إخوة أصلاً)
  /// بنرجع للعدد الحي كسلوك افتراضي متوافق مع القديم.
  static int _committedOrLiveCount(
      Student student, List<Student>? siblingGroupMembers) {
    final committed = student.siblingGroupCommittedCount;
    if (committed != null && committed >= 1) return committed;
    return siblingGroupMembers != null
        ? siblingGroupSize(student, siblingGroupMembers)
        : 2;
  }

  /// تنبيه "قرار معلّق" — طالب في مجموعة إخوة، وعدد الأعضاء النشطين
  /// الحالي (siblingGroupSize) أقل من العدد المتفق عليه آخر مرة
  /// (siblingGroupCommittedCount) — يعني عضو خرج (اتحذف/اتأرشف) ولسه
  /// محدش أكّد أو عدّل المبلغ المشترك. بيرجع null لو مفيش قرار معلّق
  /// (بما في ذلك حالة "نزلت لعضو واحد" — دي بتتحل تلقائيًا بفك الربط
  /// الكامل في DatabaseService._unlinkOrphanedSiblingSurvivor، خارج
  /// نطاق التنبيه ده — راجع FR-009).
  static ({int oldCount, int newCount})? siblingGroupDepartureAlert(
      Student student, List<Student> allStudents) {
    if (student.siblingGroupId == null) return null;
    final committed = student.siblingGroupCommittedCount;
    if (committed == null || committed < 2) return null;
    final liveCount = siblingGroupSize(student, allStudents);
    if (liveCount >= committed || liveCount < 2) return null;
    return (oldCount: committed, newCount: liveCount);
  }

  /// سعر الإخوة بيسري من شهر [Student.siblingsFrom]؛ الشهور قبله بالسعر الفردي.
  /// null = على كل الشهور (سلوك قديم لمجموعات اتربطت قبل الميزة دي).
  static bool _siblingPriceApplies(Student s, DateTime month) {
    final from = s.siblingsFrom;
    if (from == null) return true;
    return !DateTime(month.year, month.month, 1)
        .isBefore(DateTime(from.year, from.month, 1));
  }

  /// نصيب [member] في دفعة إخوة عن [months]: الشهور من «سعر الإخوة يسري من»
  /// وبعدين بنصيبه من المشترك (siblingsTotal ÷ [memberCount])، والشهور
  /// قبلها بسعره الفردي — نفس قاعدة [monthlyDue]، عشان الدفعة تطابق المستحق
  /// وما تتولّدش مديونية وهمية (مثلًا 80 مستحق ومدفوع 70).
  static double siblingPaymentShare({
    required Student member,
    required List<DateTime> months,
    required int memberCount,
  }) {
    final total = member.siblingsTotal;
    double sum = 0;
    for (final m in months) {
      if (total != null &&
          memberCount >= 2 &&
          _siblingPriceApplies(member, m)) {
        sum += total / memberCount;
      } else {
        sum += member.effectivePrice;
      }
    }
    return sum;
  }

  static double monthlyDue({
    required Student student,
    required Group? group,
    required DateTime month,
    required List<Attendance> allAttendance,
    // كل طلاب نفس مجموعة الإخوة (بما فيهم الطالب نفسه) — لازمة عشان
    // نقسم الإجمالي المشترك على العدد الفعلي (2 أو 3) بدل /2.0 ثابتة.
    // لو مش متبعتة (استدعاءات قديمة لسه ما اتحدّثتش)، بنفترض 2 توافقًا
    // مع السلوك القديم.
    List<Student>? siblingGroupMembers,
  }) {
    if (student.isFullyExempt) return 0;

    // spec 060 — شهور باقة الحصص: الباقات اللي اتقفلت جوه الشهر ده × سعر الباقة
    // (من غير نسبي ولا مقدّم/مؤخّر). قبل شهر البداية بنفس الحساب الشهري القديم.
    if (_packageActive(group) && _inPackageEra(group!, month)) {
      final charged =
          packagesChargedInMonth(student: student, group: group, month: month);
      if (charged == 0) return 0;
      return charged *
          _flatBase(student, month, siblingGroupMembers) *
          (1 - student.exemptPercent / 100);
    }

    double base;
    if (group != null && group.isPerSession) {
      final attended = sessionsAttended(
          student: student, month: month, allAttendance: allAttendance);
      base = student.price * attended;
    } else {
      base = _flatBase(student, month, siblingGroupMembers);
    }

    // حساب نسبي للشهر الأول (spec 012): شهر انضمام الطالب بس يتحسب
    // بنسبة الأيام المشمولة ÷ 30 (بحد أقصى شهر كامل)، مقرّبًا لأقرب 5 ج.
    // للمجموعات الشهرية فقط — بالحصة بتُحسب بعدد الحصص المحضورة (FR-012).
    final isPerSession = group != null && group.isPerSession;
    if (prorateFirstMonth && !isPerSession) {
      final start = student.attendanceStart ?? student.createdAt;
      if (start != null &&
          start.year == month.year &&
          start.month == month.month) {
        final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
        final daysCovered = daysInMonth - start.day + 1;
        final ratio = (daysCovered / 30).clamp(0.0, 1.0);
        base = _roundTo5(base * ratio);
      }
    }

    return base * (1 - student.exemptPercent / 100);
  }

  /// السعر الأساسي للطالب في شهر [month] قبل الإعفاء والنسبي: سعر الإخوة المشترك
  /// لو ينطبق، وإلا سعره. (استخراج من [monthlyDue] — نفس السلوك بالظبط.)
  static double _flatBase(
      Student student, DateTime month, List<Student>? siblingGroupMembers) {
    double base;
    if (student.siblingGroupId != null &&
        student.siblingsTotal != null &&
        _siblingPriceApplies(student, month)) {
      // عرض الإخوة (2-3): المستحق الشهري الفعلي على كل طالب = الإجمالي
      // المشترك (siblingsTotal) ÷ عدد الأعضاء الفعلي، مش سعره الفردي
      // (student.price) — وإلا كان بيُحتسب عليه كل شهر سعر كامل رغم إن
      // الدفعات الفعلية (عبر مسار الدفع بالـQR) بتسجَّل بنصيبه بس، فكانت
      // المديونية بتتراكم بلا داعي حتى مع الدفع المنتظم بالخصم.
      // spec 035 — القاسم هو العدد "المتفق عليه" آخر قرار واعي، مش
      // العدد الحي — وإلا خروج عضو كان هيقفز بمديونية الباقيين صامتًا
      // قبل ما المدرّس يشوف تنبيه ويقرر.
      final count = _committedOrLiveCount(student, siblingGroupMembers);
      base = student.siblingsTotal! / count;
    } else if (student.siblingId != null &&
        student.siblingsTotal != null &&
        _siblingPriceApplies(student, month)) {
      // بيانات قديمة لسه ما اتحوّلتش لـsiblingGroupId (نادر جدًا بعد
      // migration الإصدار 18 — لو حصل، نفترض زوج بس زي القديم).
      base = student.siblingsTotal! / 2.0;
    } else {
      base = student.price;
    }
    return base;
  }

  /// المديونية المتراكمة على طالب من شهر انضمامه لحد الشهر الحالي —
  /// إجمالي المستحق على كل الشهور مطروح منه إجمالي كل الدفعات (بغض
  /// النظر عن تاريخ كل دفعة). يعني أي دفعة جديدة بتقلّل المديونية
  /// الكلية على طول، حتى لو كانت مسجّلة بتاريخ شهر تاني — الفلوس
  /// بتتحسب كرصيد واحد مش مربوطة بشهر بعينه، فلو الطالب عليه شهر قديم
  /// ودفع دلوقتي، الدفعة دي بتغطّي القديم الأول تلقائيًا.
  static double accumulatedDebt({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required List<Payment> payments,
    List<Student>? siblingGroupMembers,
  }) {
    return accumulatedDebtThrough(
      student: student,
      group: group,
      allAttendance: allAttendance,
      payments: payments,
      month: clock(),
      siblingGroupMembers: siblingGroupMembers,
    );
  }

  /// زي [accumulatedDebt] بالظبط لكن بيحسب المديونية "لحد" شهر معيّن
  /// بدل شهر النهاردة دايمًا — مستخدَمة في شاشات التقارير اللي المدرس
  /// بيتصفّح فيها شهور سابقة (فمينفعش نفترض إن المقصود دايمًا "دلوقتي").
  static double accumulatedDebtThrough({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required List<Payment> payments,
    required DateTime month,
    List<Student>? siblingGroupMembers,
  }) {
    return _remainingThrough(
      student: student,
      group: group,
      allAttendance: allAttendance,
      payments: payments,
      lastMonth: DateTime(month.year, month.month, 1),
      siblingGroupMembers: siblingGroupMembers,
    );
  }

  /// إجمالي المستحق (بدون خصم أي دفعات) من شهر انضمام الطالب لحد شهر
  /// معيّن — مفيد لعرض "الإجمالي" لوحده منفصل عن "المتبقي" (زي شريط
  /// التقدّم في تقرير الطلاب المتأخرين).
  static double totalDueThrough({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required DateTime month,
    List<Student>? siblingGroupMembers,
  }) {
    if (student.isFullyExempt) return 0;
    final start = student.attendanceStart ?? student.createdAt;
    if (start == null) return 0;
    // في وضع "مؤخّر" الشهر الجاري مستثنى لحد ما يخلص (spec 012) —
    // للمجموعات الشهرية فقط؛ بالحصة بتتجاهل الإعداد (FR-012).
    final lastMonth = (group != null && (group.isPerSession || group.isPackage))
        ? DateTime(month.year, month.month, 1)
        : _effectiveLastMonth(month, group);
    var cursor = DateTime(start.year, start.month, 1);
    if (cursor.isAfter(lastMonth)) return 0;

    double totalDue = 0;
    while (!cursor.isAfter(lastMonth)) {
      // الشهور اللي كان الطالب فيها مؤرشف بالكامل مش بتتحسب عليه.
      if (!isPausedMonth(student, cursor)) {
        totalDue += monthlyDue(
            student: student,
            group: group,
            month: cursor,
            allAttendance: allAttendance,
            siblingGroupMembers: siblingGroupMembers);
      }
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return totalDue;
  }

  /// زي [accumulatedDebt] بالظبط، لكن بيُستخدم بس لتحديد وقت ظهور
  /// تنبيه/شارة "متأخر" — مش لحساب المبلغ المستحق نفسه. لو المدرس
  /// حدّد "مهلة سماح" (graceDays) ولسه في أول الشهر (مايتعدّاش يوم
  /// المهلة)، بنستثني الشهر الحالي من الحساب هنا (بس هنا)، فطالب
  /// مديونيته كلها من الشهر الحالي بس هيفضل مايتعتبرش "متأخر" لحد ما
  /// المهلة تخلص — لكن لو عليه شهر أقدم برضو، هيتعتبر متأخر فورًا
  /// (المهلة بتغطي بس الشهر الحالي).
  static bool isOverdue({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required List<Payment> payments,
    required int graceDays,
    List<Student>? siblingGroupMembers,
  }) {
    return graceAwareDebt(
          student: student,
          group: group,
          allAttendance: allAttendance,
          payments: payments,
          graceDays: graceDays,
          siblingGroupMembers: siblingGroupMembers,
        ) >
        0;
  }

  /// الشهر اللي المديونية «المعروضة» بتتحسب لحد عنده بعد مهلة السماح: لو لسه
  /// جوه المهلة، الشهر اللي لسه نازل مديونيته (الجاري في المقدّم، والسابق في
  /// المؤخّر — spec 059) مبيتحسبش لحد ما المهلة تخلص. يوم النزول (يوم المجموعة
  /// لو موجود) هو أول يوم مهلة (عند 1 = زي الأول بالظبط).
  static DateTime graceAwareLastMonth(Group? group, int graceDays) {
    final now = clock();
    final withinGrace = withinGraceWindow(
      now: now,
      graceDays: graceDays,
      arrears: billingArrears,
      billingDay: billingDayFor(group),
    );
    if (!withinGrace) return DateTime(now.year, now.month, 1);
    // المؤخّر (للشهري): الشهر اللي لسه نازل هو السابق، فبنستثنيه ويفضل اللي قبله.
    final skip = (billingArrears && !(group?.isPerSession ?? false)) ? 2 : 1;
    return DateTime(now.year, now.month - skip, 1);
  }

  /// المديونية اللي بتتعرض (لطالب أو لولي أمر): زي [accumulatedDebt] لكن من غير
  /// الشهر اللي لسه جوه مهلة السماح. هي نفسها اللي بتحدد «متأخر» ([isOverdue])،
  /// فالشارة والرقم المعروض وبوابة ولي الأمر دايمًا متفقين. مهلة 0 = نفس
  /// [accumulatedDebt] بالظبط.
  static double graceAwareDebt({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required List<Payment> payments,
    required int graceDays,
    List<Student>? siblingGroupMembers,
  }) {
    // spec 060 — باقة الحصص: مهلة السماح بتتحسب من يوم اكتمال الباقة (مش من أول
    // الشهر). الباقة بتتحسب مديونية لما يعدّي عليها [graceDays] يوم (0 = فورًا).
    if (_packageActive(group) && !student.isFullyExempt) {
      final g = group!;
      final asOf =
          _day(clock()).subtract(Duration(days: graceDays < 0 ? 0 : graceDays));
      final old = totalDueThrough(
        student: student,
        group: g,
        allAttendance: allAttendance,
        month: _lastOldEraMonth(g),
        siblingGroupMembers: siblingGroupMembers,
      );
      final due = old +
          _packageDueAsOf(
            student: student,
            group: g,
            asOf: asOf,
            siblingGroupMembers: siblingGroupMembers,
          );
      final paid = payments.fold<double>(0, (s, p) => s + p.amount);
      final remaining = due - paid;
      return remaining > 0 ? remaining : 0;
    }
    return _remainingThrough(
      student: student,
      group: group,
      allAttendance: allAttendance,
      payments: payments,
      lastMonth: graceAwareLastMonth(group, graceDays),
      siblingGroupMembers: siblingGroupMembers,
    );
  }

  static double _remainingThrough({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required List<Payment> payments,
    required DateTime lastMonth,
    List<Student>? siblingGroupMembers,
  }) {
    if (student.isFullyExempt) return 0;
    final totalDue = totalDueThrough(
        student: student,
        group: group,
        allAttendance: allAttendance,
        month: lastMonth,
        siblingGroupMembers: siblingGroupMembers);
    final totalPaid = payments.fold<double>(0, (s, p) => s + p.amount);
    final remaining = totalDue - totalPaid;
    return remaining > 0 ? remaining : 0;
  }

  // ── تنبيه "متأخر في الدفع" في شاشة الحضور (spec 029) ─────────────

  /// عدد حصص الطالب المحتسبة حضورًا (حاضر أو "متأخر" — spec 011) في
  /// يوم بعينه. مستخدَمة لاستثناء "حصص اليوم" من حساب تنبيه المتأخر
  /// لطلاب المجموعات بالحصة.
  static int sessionsAttendedOn({
    required Student student,
    required DateTime day,
    required List<Attendance> allAttendance,
  }) {
    return allAttendance
        .where((a) =>
            a.studentId == student.id &&
            attendanceCountsAsPresent(a.status) &&
            a.date.year == day.year &&
            a.date.month == day.month &&
            a.date.day == day.day)
        .length;
  }

  /// هل يُعرَض تنبيه "متأخر في الدفع" لهذا الطالب في شاشة الحضور؟
  /// - معفى بالكامل → false.
  /// - مجموعة شهرية / بلا مجموعة → [isOverdue] (يحترم مهلة السماح).
  /// - مجموعة بالحصة → مديونية باقية بعد استثناء قيمة حصص النهاردة →
  ///   يعني عليه رصيد لحصص أقدم من اليوم (حصة اليوم طبيعي هيدفعها).
  static bool showsAttendanceOverdueWarning({
    required Student student,
    required Group? group,
    required List<Attendance> allAttendance,
    required List<Payment> payments,
    required int graceDays,
    List<Student>? siblingGroupMembers,
  }) {
    if (student.isFullyExempt) return false;

    final perSession = group != null && group.isPerSession;
    if (!perSession) {
      return isOverdue(
        student: student,
        group: group,
        allAttendance: allAttendance,
        payments: payments,
        graceDays: graceDays,
        siblingGroupMembers: siblingGroupMembers,
      );
    }

    final debt = accumulatedDebt(
      student: student,
      group: group,
      allAttendance: allAttendance,
      payments: payments,
      siblingGroupMembers: siblingGroupMembers,
    );
    if (debt <= 0.01) return false;

    final todayValue = sessionsAttendedOn(
          student: student,
          day: clock(),
          allAttendance: allAttendance,
        ) *
        student.effectivePrice;

    return (debt - todayValue) > 0.01;
  }
}

/// طالب دخل في نص باقة: عدد الحصص اللي فاتته، وسعر الباقة الكامل، والسعر المقترح بالنسبة.
class PackageShortfall {
  final int missed; // حصص فاتته من الباقة
  final int size; // حصص الباقة
  final double fullPrice;
  final double suggested;
  const PackageShortfall({
    required this.missed,
    required this.size,
    required this.fullPrice,
    required this.suggested,
  });

  int get attends => size - missed;

  /// الفرق اللي بيتسقط لو المدرّس اعتمد السعر المقترح.
  double get discount => fullPrice - suggested;

  /// «بحصة» / «بحصتين» / «بـ3 حصص» / «بـ12 حصة».
  String get missedLabel {
    if (missed == 1) return 'بحصة';
    if (missed == 2) return 'بحصتين';
    return missed <= 10 ? 'بـ$missed حصص' : 'بـ$missed حصة';
  }
}

/// حالة دفع طالب في مجموعة باقة حصص مالوش مديونية.
enum PackagePayState { running, paidUp }
