// lib/controllers/qr_controller.dart
import 'dart:async';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:active_class/utils/payment_note.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/notification_service.dart';
import 'package:active_class/services/parent_portal_service.dart';
import 'package:active_class/config/constants.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/controllers/attendance_controller.dart';
import 'package:active_class/controllers/dashboard_controller.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/auto_absent.dart';

enum QRMode { attendance, payment }

class QRController extends GetxController {
  final DatabaseService _dbService = DatabaseService();
  final Rx<QRMode> mode = QRMode.attendance.obs;
  final RxBool isProcessing = false.obs;
  final Rx<Student?> scannedStudent = Rx<Student?>(null);
  final Rx<Payment?> lastPayment = Rx<Payment?>(null);
  // id صف الدفعة اللي confirmPayment() لسه سجّلها للطالب الممسوح نفسه
  // (مش لسيبلنج) — عشان قايمة "دفعوا اليوم" (SessionLogController) تقدر
  // تربط عنصرها بالدفعة الحقيقية وتشيله لو اتحذفت بعدين.
  final Rxn<int> lastConfirmedPaymentId = Rxn<int>();
  // تفاصيل آخر دفعة "عرض إخوة" — صف لكل أخ بنصيبه الفعلي (total ÷ العدد)
  // عشان سجل جلسة الدفع يضيف عنصرًا لكل أخ باسمه ومبلغه الصحيح، بدل
  // عنصر واحد بالمبلغ الإجمالي على الطالب الممسوح. فاضية لو الدفعة عادية.
  final List<
      ({
        int? paymentId,
        String studentName,
        double amount,
        String? guardianPhone,
      })> lastSiblingSplit = [];
  final RxBool isPreparingPayment = false.obs;
  final RxList<DateTime> upcomingMonths = <DateTime>[].obs;
  final RxList<DateTime> selectedMonths = <DateTime>[].obs;
  final RxDouble totalAmount = 0.0.obs;
  final Rx<double?> overrideAmount = Rx<double?>(null);
  final RxString overrideNote = ''.obs;

  // spec 060 — طالب دخل في نص باقة حصص: المدرّس اعتمد السعر المقترح (الفرق بيتسقط بعد الدفع).
  final RxBool packageShortfallApplied = false.obs;
  double _packageDiscount = 0;
  // المبلغ المحدد هو دفع باقة مقدّمًا/سعر مخفّض (مش «زيادة عن المستحق» بالغلط).
  bool _packageAdvance = false;

  /// هنت «أقل من الباقة بحصتين» للطالب الممسوح (null لو مفيش). مش بيظهر لعرض الإخوة.
  PackageShortfall? get packageShortfallHint {
    if (isPreparingPayment.value) return null;
    final s = scannedStudent.value;
    if (s == null) return null;
    if (s.siblingGroupId != null && s.siblingsTotal != null) return null;
    return PricingHelper.packageShortfall(
      student: s,
      group: _scannedGroup.value,
      payments: _scannedPayments,
      siblingGroupMembers: _allStudents,
    );
  }

  /// المجموعة الممسوحة باقة حصص جاهزة (ليها تاريخ بداية)؟
  bool get isPackageGroup =>
      _scannedGroup.value?.isPackage == true &&
      _scannedGroup.value?.packageStartDate != null;

  /// تقدّم الباقة الجارية وسعرها للطالب الممسوح (null لو مش مجموعة باقة).
  ({int inCurrent, int size, double price})? get packageInfo {
    final g = _scannedGroup.value;
    final s = scannedStudent.value;
    if (g == null || s == null || !isPackageGroup) return null;
    final p = PricingHelper.packageProgress(g);
    return (
      inCurrent: p.inCurrent,
      size: p.size,
      price: PricingHelper.packagePrice(s, _allStudents),
    );
  }

  /// باقة جارية (ولا باقة اتقفلت) أو مدفوع بالكامل (باقات اتقفلت واتدفعت)، أو null.
  PackagePayState? get packageState {
    final s = scannedStudent.value;
    if (s == null) return null;
    return PricingHelper.packagePayState(
      student: s,
      group: _scannedGroup.value,
      debt: scannedStudentDebt,
    );
  }

  /// دفع الباقة الجارية مقدّمًا بسعرها (لسه ما اتقفلتش فمفيش مستحق).
  void payPackageInAdvance() {
    final info = packageInfo;
    if (info == null || info.price <= 0) return;
    if (selectedMonths.isEmpty) {
      final now = DateTime.now();
      selectedMonths.add(upcomingMonths.isNotEmpty
          ? upcomingMonths.first
          : DateTime(now.year, now.month));
    }
    setOverride(amount: info.price, note: 'دفع باقة مقدّمًا');
    _packageAdvance = true;
  }

  void _ensureMonthSelected() {
    if (selectedMonths.isNotEmpty) return;
    final now = DateTime.now();
    selectedMonths.add(upcomingMonths.isNotEmpty
        ? upcomingMonths.first
        : DateTime(now.year, now.month));
  }

  /// دفع المستحق على الباقات اللي اتقفلت كله (الجزء من «تعديل»).
  void payPackageDue() {
    if (!isPackageGroup) return;
    final debt = scannedStudentDebt;
    if (debt <= 0.01) return;
    _ensureMonthSelected();
    setOverride(amount: debt, note: 'دفع باقات مستحقة');
    _packageAdvance = true;
  }

  /// الباقة الجارية لسه ما اتقفلتش بس الطالب دافع سعرها مقدّمًا (أو أكتر).
  bool get packagePaidAhead {
    final s = scannedStudent.value;
    if (s == null || !isPackageGroup) return false;
    return PricingHelper.packagePaidAhead(
      student: s,
      group: _scannedGroup.value,
      payments: _scannedPayments,
      allAttendance: _scannedAttendance,
      siblingGroupMembers: _allStudents,
    );
  }

  /// بيعتمد السعر المقترح: المبلغ يبقى السعر المخفّض، والفرق يتسقط مع الدفعة.
  void applyPackageShortfall() {
    final hint = packageShortfallHint;
    if (hint == null) return;
    // دفع مقدّم (الباقة لسه ما اتقفلتش) ممكن ما يكونش فيه شهر مختار — نختار أول شهر.
    if (selectedMonths.isEmpty) {
      final now = DateTime.now();
      selectedMonths.add(upcomingMonths.isNotEmpty
          ? upcomingMonths.first
          : DateTime(now.year, now.month));
    }
    setOverride(amount: hint.suggested, note: 'سعر باقة مخفّض');
    _packageDiscount = hint.discount;
    _packageAdvance = true;
    packageShortfallApplied.value = true;
  }

  void undoPackageShortfall() {
    setOverride(amount: null);
    _packageDiscount = 0;
    _packageAdvance = false;
    packageShortfallApplied.value = false;
  }

  // للمجموعات المسعّرة بالحصة — لازم بيانات المجموعة والحضور عشان
  // نحسب المستحق الحقيقي بدل سعر ثابت شهري. Rx عشان الواجهة (اختيار
  // شهر مقابل دفع حصة) تتحدّث فورًا أول ما بيانات المجموعة توصل، مش
  // تفضل واقفة على قيمة الطالب اللي قبله.
  final Rx<Group?> _scannedGroup = Rx<Group?>(null);
  List<Attendance> _scannedAttendance = [];
  List<Payment> _scannedPayments = [];

  Future<void> handleScan(String code) async {
    if (isProcessing.value) return;
    final normalized = code.trim();
    if (normalized.isEmpty) {
      ToastHelper.error('رمز QR غير صالح');
      return;
    }
    isProcessing.value = true;
    try {
      final student = await _dbService.getStudentByCodeLoose(normalized);
      if (student == null) {
        scannedStudent.value = null;
        _clearPaymentState();
        ToastHelper.error('الطالب غير موجود لهذا الكود ($normalized)');
        return;
      }
      // كود QR مطبوع قديم لسه شغال فعليًا (البحث مش مفلتر) — لو الطالب
      // اتأرشف، نرفض صراحةً بدل ما نكمل تسجيل حضور/دفع لطالب مفروض
      // مختفي من الشغل النشط (راجع research.md قرار 5).
      if (student.isArchived) {
        scannedStudent.value = null;
        _clearPaymentState();
        ToastHelper.error(
            'الطالب "${student.name}" مؤرشف — استرجعه أولاً من شاشة الأرشيف');
        return;
      }
      scannedStudent.value = student;
      if (mode.value == QRMode.attendance) {
        await _recordAttendance(student);
      } else {
        await _preparePayment(student);
      }
    } catch (e) {
      ToastHelper.error('تعذر معالجة المسح');
    } finally {
      isProcessing.value = false;
    }
  }

  Future<void> _recordAttendance(Student student) async {
    final now = DateTime.now();

    // تأكد إن مجموعة الطالب أصلاً ليها حصة النهاردة (حسب جدولها الأسبوعي)
    // قبل ما نسجّل الحضور تلقائيًا بمجرد المسح. لو المجموعة ملهاش جدول
    // مُدخَل، بنسمح عادي (الميزة اختيارية ومبنية على وجود جدول).
    final group = await _dbService.getGroup(student.groupId);
    if (group != null &&
        Get.isRegistered<AttendanceController>() &&
        !Get.find<AttendanceController>().groupHasSessionOnDay(group, now)) {
      ToastHelper.error('مجموعة "${group.name}" ليس لها حصة اليوم');
      return;
    }

    // حساب "متأخر" تلقائيًا (spec 011): لو الإعداد مفعّل ومجموعة الطالب ليها
    // وقت بداية مجدول اليوم، والمسح بعد (البداية + مهلة التأخير) → "متأخر".
    // بدون جدول أو الإعداد معطّل → "حاضر".
    var status = ATTENDANCE_PRESENT;
    try {
      final settings = Get.find<SettingsController>();
      if (settings.qrAutoLateEnabled.value &&
          group != null &&
          Get.isRegistered<AttendanceController>()) {
        final start = Get.find<AttendanceController>()
            .sessionStartTimeForGroupOnDay(group, now);
        if (start != null) {
          final threshold =
              start.add(Duration(minutes: settings.lateGraceMinutes.value));
          if (now.isAfter(threshold)) status = ATTENDANCE_LATE;
        }
      }
    } catch (_) {}

    final attendance = Attendance(
      studentId: student.id!,
      date: now,
      status: status,
      notes: 'تم عبر QR',
    );

    // spec 046 — لو الطالب اتعلّم "غياب تلقائي" النهاردة (الحصة قفلت قبل
    // ما يتمسح)، المسح يحوّل السجل لحاضر/متأخر بدل ما يترفض كتكرار. أي سجل
    // تاني (يدوي) يكمّل في المسار الحالي بلا تغيير.
    try {
      final todays = await _dbService.getAttendanceByStudent(student.id!);
      final auto = todays.firstWhereOrNull((a) =>
          isAutoAbsent(a) &&
          a.date.year == now.year &&
          a.date.month == now.month &&
          a.date.day == now.day);
      if (auto != null) {
        await _dbService.updateAttendance(auto.copyWith(
          status: status,
          notes: 'تم عبر QR',
          clearInteraction: true,
        ));
        if (Get.isRegistered<AttendanceController>()) {
          await Get.find<AttendanceController>().loadAttendance();
        }
        unawaited(ParentPortalService().pushStudentSummary(student.id!));
        unawaited(NotificationService().scheduleLatePaymentReminder());
        ToastHelper.success('تم تسجيل الحضور بنجاح');
        return;
      }
    } catch (_) {
      // أي فشل في الفحص ده → نكمّل بالمسار العادي.
    }

    try {
      final att = Get.find<AttendanceController>();
      await att.addAttendance(attendance);
    } catch (_) {
      // AttendanceController مش مسجّل حاليًا (نادر — يحصل لو المدرّس
      // مسح QR للحضور من غير ما يفتح شاشة الحضور قبل كده في نفس
      // الجلسة). addAttendance بتاعتها هي اللي بتنشر لبوابة أولياء
      // الأمور عادةً، فالمسار البديل ده لازم يعمل نفس الحاجة يدويًا —
      // من غيره الحضور بيتسجّل صح في قاعدة البيانات بس مايوصلش خالص
      // لصفحة المتابعة العامة.
      await _dbService.insertAttendance(attendance);
      unawaited(ParentPortalService().pushStudentSummary(student.id!));
    }
  }

  Future<void> _preparePayment(Student student) async {
    // بنصفّر بيانات الطالب السابق وبنحط علم تحميل قبل أي await — لحد ما
    // بيانات المجموعة/الحضور الجديدة توصل بالكامل. من غير العلم ده،
    // الواجهة ممكن تعرض استنتاج غلط (زي "مدفوع بالكامل لهذا الشهر")
    // بناءً على بيانات ناقصة/قديمة لحظة الانتقال بين طالب وتاني.
    isPreparingPayment.value = true;
    if (packageShortfallApplied.value) {
      overrideAmount.value = null;
      overrideNote.value = '';
    }
    packageShortfallApplied.value = false;
    _packageDiscount = 0;
    _scannedGroup.value = null;
    _scannedAttendance = [];
    _scannedPayments = [];
    upcomingMonths.clear();
    selectedMonths.clear();
    try {
      _scannedGroup.value = await _dbService.getGroup(student.groupId);
      _scannedAttendance =
          _scannedGroup.value != null && _scannedGroup.value!.isPerSession
              ? await _dbService.getAttendanceByStudent(student.id!)
              : [];

      final payments = await _dbService.getPaymentsByStudent(student.id!);
      _scannedPayments = payments;
      final latest = payments.isNotEmpty ? payments.first : null;
      lastPayment.value = latest;
      // لمجموعات "بالحصة": الشهر المعروض افتراضيًا لازم يفضل الشهر
      // الحالي دايمًا، مهما كان آخر دفعة — عكس المجموعات الشهرية، حصة
      // جديدة ممكن تتحضّر وتفضل مستحقة في **نفس** الشهر اللي اتسجّلت
      // فيه دفعة سابقة بالفعل (مثلاً دفع 5 حصص في أغسطس، وبعدين حضر
      // حصة سادسة لسه في أغسطس نفسه). لو استخدمنا نفس منطق "انتقل
      // للشهر الجاي بعد أي دفعة" بتاع الاشتراك الشهري، الحصة الجديدة
      // دي كانت هتختفي (الفلترة بتاعة selectedSessionsCount بتتقيّد
      // بـselectedMonths)، فزرار "دفع حصة متأخرة" يفضل من غير أي أثر
      // (0 حصة مستحقة ظاهريًا) رغم إن الطالب فعلًا عليه حصة لسه متدفعتش.
      final isPerSession = _scannedGroup.value?.isPerSession ?? false;
      final nowMonth = DateTime(DateTime.now().year, DateTime.now().month);
      // بالحصة: نبدأ من شهر انضمام الطالب مش الشهر الحالي — عشان عدّ
      // الحصص غير المدفوعة وتواريخها (unpaidSessionsCount / unpaidSessionDates
      // ودفع كل المستحق) يشمل المتأخر القديم كله ويطابق المديونية
      // المتراكمة (PricingHelper.accumulatedDebt). كل الشهور من الانضمام
      // للشهر الحالي بتتحدد تلقائيًا — مفيش "اختيار شهور" في الواجهة
      // للمجموعات دي فمفيش أثر بصري. راجع specs/026.
      final DateTime start;
      if (isPerSession) {
        final joined = student.attendanceStart ?? student.createdAt;
        start = joined != null
            ? DateTime(joined.year, joined.month)
            : nowMonth;
      } else {
        start = _oldestUnpaidMonth(student, _scannedGroup.value, payments);
      }
      final months = _buildUpcomingMonths(start, perSession: isPerSession);
      upcomingMonths.assignAll(months);
      // اختار أقدم شهر تلقائيًا فقط لو هو شهر **فات** (متأخر فعلًا). الشهر
      // الحالي أو أي شهر جاي بيفضل غير مختار عشان المدرس هو اللي يقرر
      // يحصّله دلوقتي ولا لأ — من غير ما نخصم عليه بالغلط.
      if (isPerSession) {
        // كل الشهور من الانضمام لحد الشهر الحالي (شامل).
        selectedMonths
            .assignAll(months.where((m) => !m.isAfter(nowMonth)).toList());
      } else {
        final autoSelect = start.isBefore(nowMonth);
        selectedMonths
            .assignAll(autoSelect && months.isNotEmpty ? [months.first] : []);
      }
      _sessionsCoveredByQuickPay = 0;
      resetSessionsToPaySelection();
      _recalculateTotal();
    } finally {
      isPreparingPayment.value = false;
    }
  }

  DateTime? _extractLastPaidMonth(Payment? payment) {
    if (payment == null) return null;
    final last = PaymentNote.parse(payment.note).lastMonth;
    if (last != null) return last;
    return DateTime(payment.date.year, payment.date.month);
  }

  /// أقدم شهر لسه ما اتغطّاش بالدفعات لطالب "شهري". **مبني على المبلغ**
  /// (مش على ملاحظات الدفعات) عشان يطابق بالظبط طريقة حساب "المتبقّي
  /// عليه" (PricingHelper.accumulatedDebt): الدفعات رصيد واحد بيغطّي
  /// أقدم الشهور الأول (FIFO). بنمشي من شهر بداية الحضور ونجمّع المستحق
  /// شهر بشهر لحد ما يتعدّى إجمالي المدفوع — أول شهر يتعدّى = أول شهر
  /// غير مغطّى. كده الشاشة بتبدأ من أغسطس المستحق مش سبتمبر، وبعد دفع
  /// أغسطس بتظهر سبتمبر.
  DateTime _oldestUnpaidMonth(
      Student student, Group? group, List<Payment> payments) {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    if (student.isFullyExempt) return current;
    final startDate = student.attendanceStart ?? student.createdAt;
    if (startDate == null) return current;
    var cursor = DateTime(startDate.year, startDate.month);
    if (cursor.isAfter(current)) return current;

    final paidTotal = payments.fold<double>(0, (s, p) => s + p.amount);
    var cumulativeDue = 0.0;
    var guard = 0;
    while (guard < 240) {
      final due = PricingHelper.monthlyDue(
        student: student,
        group: group,
        month: cursor,
        allAttendance: _scannedAttendance,
        siblingGroupMembers: _allStudents,
      );
      if (cumulativeDue + due > paidTotal + 0.01) return cursor;
      cumulativeDue += due;
      cursor = DateTime(cursor.year, cursor.month + 1);
      guard++;
    }
    return current;
  }

  List<DateTime> _buildUpcomingMonths(DateTime start, {bool perSession = false}) {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    // بالحصة: من [start] لحد الشهر الحالي بالظبط — بلا شهور مستقبلية (مفيش
    // "اختيار شهور" في الواجهة للمجموعات دي) وبلا سقف 12 (طالب متأخر أكتر
    // من سنة لازم يشوف كل المتأخر). سقف حارس 60 لتجنّب حلقة غير منتهية
    // لو التواريخ فسدت.
    if (perSession) {
      final months = <DateTime>[];
      var c = DateTime(start.year, start.month);
      if (c.isAfter(current)) return [current];
      while (!c.isAfter(current) && months.length < 60) {
        months.add(c);
        c = DateTime(c.year, c.month + 1);
      }
      return months;
    }
    // من [start] لحد الشهر الحالي + شهرين قدّام، بحد أدنى 4 شهور وأقصى 12
    // (عشان طالب متأخر شهور كتير يشوف كل المتأخر مش 4 بس).
    var end = DateTime(current.year, current.month + 2);
    final minEnd = DateTime(start.year, start.month + 3);
    if (end.isBefore(minEnd)) end = minEnd;
    final months = <DateTime>[];
    var c = DateTime(start.year, start.month);
    while (!c.isAfter(end) && months.length < 12) {
      months.add(c);
      c = DateTime(c.year, c.month + 1);
    }
    return months;
  }

  void toggleMonth(DateTime month) {
    final exists = selectedMonths
        .any((m) => m.year == month.year && m.month == month.month);
    if (exists) {
      selectedMonths
          .removeWhere((m) => m.year == month.year && m.month == month.month);
    } else {
      selectedMonths.add(month);
    }
    selectedMonths.sort((a, b) => a.compareTo(b));
    _recalculateTotal();
  }

  void selectFirstMonth() {
    if (upcomingMonths.isEmpty) {
      selectedMonths.clear();
    } else {
      selectedMonths.assignAll([upcomingMonths.first]);
    }
    _recalculateTotal();
  }

  void selectThreeMonths() {
    if (upcomingMonths.isEmpty) {
      selectedMonths.clear();
    } else {
      final take = upcomingMonths.take(3).toList();
      selectedMonths.assignAll(take);
    }
    _recalculateTotal();
  }

  void selectAllUpcoming() {
    selectedMonths.assignAll(upcomingMonths);
    _recalculateTotal();
  }

  void clearSelection() {
    selectedMonths.clear();
    _recalculateTotal();
  }

  String formatMonth(DateTime month) {
    return DateFormat('MMMM yyyy', 'ar').format(month);
  }

  String get lastPaidMonthText {
    final payment = lastPayment.value;
    if (payment == null) return 'لا توجد مدفوعات سابقة';
    final paymentDateText = DateFormat('yyyy-MM-dd HH:mm').format(payment.date);
    // بالحصة: مفيش معنى لاسم "الشهر" هنا — الدفعة كانت لحصة/حصص، مش
    // لاشتراك شهر بعينه. نعرض التاريخ والوقت بس.
    if (isPerSessionGroup) return paymentDateText;
    final month = _extractLastPaidMonth(payment);
    final monthText =
        month == null ? formatMonth(payment.date) : formatMonth(month);
    return '$monthText - $paymentDateText';
  }

  Future<bool> confirmPayment() async {
    // منع الدخول المتكرر: ضغطة مزدوجة سريعة على "تأكيد الدفع" كانت
    // بتشغّل confirmPayment مرتين قبل ما isProcessing يترفع (كان بيترفع
    // بعد التحقّقات مش في الأول)، فتتسجّل دفعتين لنفس الطالب — سواء عادي
    // أو في مسار عرض الإخوة. لازم يكون أول سطر.
    if (isProcessing.value) return false;
    final student = scannedStudent.value;
    if (student == null) {
      ToastHelper.error('لا يوجد طالب محدد');
      return false;
    }
    // باقة حصص: مفيش «اختيار شهور» في الواجهة (الدفع بالباقة)، فنختار شهر تلقائيًا.
    if (isPackageGroup) _ensureMonthSelected();
    if (selectedMonths.isEmpty) {
      ToastHelper.info('يرجى اختيار شهر واحد على الأقل');
      return false;
    }
    // مجموعات بالحصة بس — مينفعش تتسجل دفعة لطالب لسه ماحضرش أي حصة
    // فعليًا في الشهور المختارة (غير كده المبلغ المحسوب هيبقى صفر بصمت).
    // بنسمح بتجاوز الشرط ده لو المدرس حدّد مبلغ يدوي بنفسه (override).
    if (isPerSessionGroup &&
        selectedSessionsCount == 0 &&
        overrideAmount.value == null) {
      ToastHelper.error('الطالب لسه متسجلش حضور لأي حصة في الفترة المختارة');
      return false;
    }
    // للمجموعات بالحصة، لازم يتم الضغط على "دفع حصة اليوم" الأول عشان
    // يحدّد سعر حصة واحدة بالظبط (override). من غيره، الحساب العادي
    // (_computeBaseAmount) بيرجّع إجمالي كل الحصص المحضورة في الشهر
    // بالكامل من غير ما يخصم أي دفعات سابقة — يعني تأكيد مباشر من غير
    // الزرار كان ممكن يحسب نفس المبلغ الكامل تاني في كل ضغطة (دفع
    // مضاعف). ده مش حالة "بالحصة" لسه غير مدعومة إن المدرس يختار
    // يدفع لعدة حصص دفعة واحدة، غير عن طريق الزرار المخصص لده.
    if (isPerSessionGroup && overrideAmount.value == null) {
      ToastHelper.error('اضغط "دفع الحصص المستحقة" الأول');
      return false;
    }
    // نفس منع تكرار الدفع بتاع payAllUnpaidSessions، لكن هنا كمان عشان
    // زر "تأكيد الدفع" العادي ممكن يتضغط مباشرة من غير المرور بيه.
    if (fullyPaidUp) {
      ToastHelper.error('تم تسجيل دفعة لكل الحصص المستحقة بالفعل');
      return false;
    }
    // بنلقط عدد الحصص اللي هنسجل دفعة عنها دلوقتي *قبل* أي إدراج في
    // القاعدة، عشان نحفظه جوه note الدفعة (sessions=N) — ده اللي بيخلي
    // _paidSessionsInSelectedMonths يحسب صح لاحقًا حتى لو دفعة واحدة
    // غطّت أكتر من حصة (زي حصة إمبارح وحصة النهاردة مع بعض). لو الدفعة
    // مش جاية من payAllUnpaidSessions (يعني من حوار "تعديل" اليدوي)،
    // بنستنتج العدد من المبلغ ÷ سعر الحصة كأفضل تقدير.
    final sessionsBeingPaid = !isPerSessionGroup
        ? 0
        : _sessionsCoveredByQuickPay > 0
            ? _sessionsCoveredByQuickPay
            : (overrideAmount.value != null && student.effectivePrice > 0
                ? (overrideAmount.value! / student.effectivePrice)
                    .round()
                    .clamp(1, 999)
                : unpaidSessionsCount);
    isProcessing.value = true;
    lastSiblingSplit.clear();
    try {
      final now = DateTime.now();
      final labels = selectedMonths.map(formatMonth).toList();
      final keys = selectedMonths.map(_encodeMonth).toList();
      // حماية من شهر مش منطقي (مثلًا سنة قدّام) بيبوّظ حساب «آخر شهر مدفوع».
      if (selectedMonths.any((m) => PaymentNote.isImplausibleMonth(m, now))) {
        ToastHelper.error(
            'فيه شهر بعيد عن الوقت الحالي — راجع الشهور المختارة');
        return false;
      }
      final custom = overrideAmount.value;
      final customNote = overrideNote.value.trim();
      // للمجموعات بالحصة بيبقى النص "تم دفع X حصة" مش اسم الشهر — عشان
      // ميوهمش المدرس إنه دافع اشتراك الشهر كله وهو أصلاً دافع حصة أو حصص.
      final paymentLabel = isPerSessionGroup
          ? (sessionsBeingPaid == 1 ? 'حصة واحدة' : '$sessionsBeingPaid حصة')
          : _successMessage(labels);

      // عرض الإخوة مبني على سعر باقة شهرية مشتركة — مالوش معنى لمجموعات
      // بالحصة (فيها كل حصة بسعرها المنفصل)، وميصحش يتطبّق على طالب معفى
      // بالكامل (كان هيتحسب عليه نص باقة رغم إعفائه). في الحالتين دول
      // بنسيب الحساب يكمل عادي على الطالب الممسوح لوحده بدل عرض الإخوة.
      if (student.siblingGroupId != null &&
          student.siblingsTotal != null &&
          !isPerSessionGroup &&
          !student.isFullyExempt) {
        // "باقي" أعضاء المجموعة — لازم excludeId عشان الطالب الممسوح
        // ما يترجعش هنا كمان، وإلا members = [student, student, ...] فيتسجّل
        // عليه دفعتين ويضيع نصيب أخ تاني. راجع specs/007-three-sibling-support.
        final others = await _dbService.getStudentsInSiblingGroup(
            student.siblingGroupId!,
            excludeId: student.id);
        final members = [student, ...others];
        final memberCount = members.length;
        if (memberCount >= 2) {
          // بدون مبلغ يدوي: كل أخ بنصيبه حسب كل شهر (سعر الإخوة من تاريخ
          // سريانه، والشهور قبله بالسعر الفردي).
          double shareOf(Student m) => custom != null
              ? custom / memberCount
              : PricingHelper.siblingPaymentShare(
                  member: m,
                  months: selectedMonths.toList(),
                  memberCount: memberCount);
          final extra = [
            if (custom != null) 'custom=1',
            if (customNote.isNotEmpty) 'note=$customNote',
            'siblings=$memberCount',
          ].join(';');
          final note = 'months=${keys.join(',')};$extra';
          for (final m in members) {
            final each = shareOf(m);
            final insertedId = await _dbService.insertPayment(Payment(
                studentId: m.id!,
                date: now,
                amount: each,
                note: note,
                createdAt: now));
            // نلقط id دفعة الطالب الممسوح نفسه بس (مش إخوته) — هو اللي
            // بيتسجّل في سجل "دفعوا اليوم".
            if (m.id == student.id) lastConfirmedPaymentId.value = insertedId;
            // كل أخ بنصيبه الفعلي — عشان السجل يعرض التوزيعة الصح.
            lastSiblingSplit.add((
              paymentId: insertedId,
              studentName: m.name,
              amount: each,
              guardianPhone: m.guardianPhone,
            ));
            unawaited(ParentPortalService().pushStudentSummary(m.id!));
          }
          _refreshDashboard();
          // مسار الدفع عن طريق QR ده بيتم من غير المرور بـ
          // PaymentController خالص، فمن غير النداء ده كان تذكير الدفع
          // المتأخر بيفضل مايعرفش إن الطالب دفع فعليًا.
          unawaited(NotificationService().scheduleLatePaymentReminder());
          final otherNames = others.map((s) => s.name).join(' و');
          ToastHelper.success(
              'عرض الإخوة: ${student.name} و $otherNames • $paymentLabel ✅',
              title: 'تم الدفع');
          _clearPaymentState();
          return true;
        }
      }

      final base = _computeBaseAmount(student);
      final amount = custom ?? base;
      // دفعة بصفر ما لهاش معنى (كانت بتتسجّل بصمت وتظهر «تم الدفع ✅»): لو مفيش مستحق على
      // الشهور المختارة نوضّح ونمنع، والمدرّس يختار «تعديل» لو عايز يدفع مبلغ مقدّم.
      if (amount <= 0.01) {
        ToastHelper.error(
            'مفيش مبلغ مستحق على الشهور المختارة. اضغط «تعديل» لو عايز تدفع مبلغ مقدّمًا.');
        return false;
      }
      final extra = [
        if (custom != null) 'custom=1',
        if (customNote.isNotEmpty) 'note=$customNote',
        if (isPerSessionGroup) 'sessions=$sessionsBeingPaid',
      ].join(';');
      final note = extra.isEmpty
          ? 'months=${keys.join(',')}'
          : 'months=${keys.join(',')};$extra';
      final payment = Payment(
        studentId: student.id!,
        date: now,
        amount: amount,
        note: note,
        createdAt: now,
      );
      lastConfirmedPaymentId.value = await _dbService.insertPayment(payment);
      if (packageShortfallApplied.value && _packageDiscount > 0.01) {
        await _dbService.insertPayment(Payment(
          studentId: student.id!,
          date: now,
          amount: _packageDiscount,
          note: kPackageProrateNote,
          storedKind: PaymentKind.writeOff,
          createdAt: now,
        ));
      }
      unawaited(ParentPortalService().pushStudentSummary(student.id!));
      _refreshDashboard();
      unawaited(NotificationService().scheduleLatePaymentReminder());
      ToastHelper.success('تم دفع $paymentLabel ✅', title: 'تم الدفع');
      _clearPaymentState();
      return true;
    } catch (_) {
      ToastHelper.error('تعذر تسجيل الدفع');
      return false;
    } finally {
      isProcessing.value = false;
    }
  }

  void _refreshDashboard() {
    if (Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().loadDashboardData();
    }
  }

  String _encodeMonth(DateTime month) {
    final year = month.year.toString().padLeft(4, '0');
    final mon = month.month.toString().padLeft(2, '0');
    return '$year-$mon';
  }

  String _successMessage(List<String> labels) {
    if (labels.length == 1) return labels.first;
    if (labels.length == 2) return '${labels.first} و${labels.last}';
    final allButLast = labels.sublist(0, labels.length - 1).join('، ');
    return '$allButLast و${labels.last}';
  }

  void _recalculateTotal() {
    final custom = overrideAmount.value;
    if (custom != null) {
      totalAmount.value = custom;
      return;
    }
    final s = scannedStudent.value;
    if (s != null &&
        s.siblingGroupId != null &&
        s.siblingsTotal != null &&
        !isPerSessionGroup &&
        !s.isFullyExempt) {
      final all = _allStudents;
      final members = all == null
          ? <Student>[s]
          : all.where((x) => x.siblingGroupId == s.siblingGroupId).toList();
      final list = members.isEmpty ? <Student>[s] : members;
      final count = list.length < 2 ? 2 : list.length;
      final months = selectedMonths.toList();
      totalAmount.value = list.length < 2
          ? PricingHelper.siblingPaymentShare(
                  member: s, months: months, memberCount: count) *
              count
          : list.fold<double>(
              0,
              (sum, m) =>
                  sum +
                  PricingHelper.siblingPaymentShare(
                      member: m, months: months, memberCount: count));
      return;
    }
    // بالحصة: بنعرض قيمة عدد الحصص المختار دفعها دلوقتي بس (sessionsToPay)،
    // مش إجمالي كل الحصص المستحقة بالضرورة — عشان الرقم المعروض هنا
    // يطابق دايمًا اللي هيتحصّل فعليًا لو المدرس ضغط "دفع الحصص المستحقة".
    if (isPerSessionGroup && s != null) {
      totalAmount.value = s.effectivePrice * effectiveSessionsSelected;
      return;
    }
    totalAmount.value = _computeBaseAmount(s);
  }

  // المستحق الفعلي على الشهور المختارة (من غير أي تعديل يدوي) — بيُستخدم
  // في الواجهة لمقارنة المبلغ المُعدَّل يدويًا بيه وعرض تأكيد لو زاد
  // عنه، بدل رفض الحفظ مباشرة.
  double get baseAmountForSelection => _computeBaseAmount(scannedStudent.value);

  /// هل المبلغ المُعدَّل يدويًا (overrideAmount) أكبر من المستحق الفعلي
  /// على الشهور المختارة؟ الواجهة بتستخدمها عشان تعرض تأكيد إضافي قبل
  /// الحفظ بدل ما ترفضه على طول.
  bool get overrideExceedsDue =>
      !_packageAdvance &&
      overrideAmount.value != null &&
      overrideAmount.value! > baseAmountForSelection + 0.01;

  // نفس مصدر المديونية المتراكمة المستخدم في كل شاشات الدفع التانية
  // (تفاصيل المجموعة، تفاصيل الطالب، شاشة تسجيل الدفع) — عشان الحالة
  // المعروضة هنا تتطابق دايمًا مع باقي التطبيق، بدل حساب منفصل خاص
  // بشاشة الـQR كان بيدّي نتيجة مختلفة أحيانًا.
  // كل طلاب التطبيق — لازمة لـPricingHelper عشان يقسم إجمالي الإخوة على
  // العدد الفعلي (2 أو 3). من غيرها بيفترض 2 دايمًا فتظهر مديونية وهمية
  // على طالب في مجموعة إخوة من 3. راجع specs/007-three-sibling-support.
  List<Student>? get _allStudents => Get.isRegistered<StudentController>()
      ? Get.find<StudentController>().students
      : null;

  double get scannedStudentDebt {
    final s = scannedStudent.value;
    if (s == null) return 0;
    return PricingHelper.accumulatedDebt(
      student: s,
      group: _scannedGroup.value,
      allAttendance: _scannedAttendance,
      payments: _scannedPayments,
      siblingGroupMembers: _allStudents,
    );
  }

  // سعر الحصة الفعلي للطالب الممسوح (بعد الإعفاء) — مقام تحويل المديونية
  // لعدد حصص. صفر لو مفيش طالب أو الطالب معفى بالكامل.
  double get _effPrice => scannedStudent.value?.effectivePrice ?? 0;

  // المديونية المتراكمة محوّلة لعدد حصص كاملة (floor) — للعرض في شاشة
  // الدفع بالماسح للمجموعات بالحصة. صفر لو السعر غير صالح. راجع specs/026.
  int get scannedStudentDebtSessions =>
      _effPrice > 0 ? (scannedStudentDebt / _effPrice).floor() : 0;

  // معاينة لحظية: كام حصة كاملة يغطّيها [amount] من المديونية.
  int sessionsCoveredBy(double amount) =>
      _effPrice > 0 ? (amount / _effPrice).floor() : 0;

  // معاينة لحظية: المتبقّي من المديونية بعد دفع [amount] (لا يقل عن صفر).
  double debtRemainingAfter(double amount) =>
      (scannedStudentDebt - amount).clamp(0.0, double.infinity).toDouble();

  /// يضبط دفعة بمبلغ حرّ على حساب المديونية المتراكمة (للمجموعات بالحصة
  /// فقط). بيرجع true لو المبلغ اتقبل واتضبط الـoverride — الواجهة بعدها
  /// بتعرض شريط "المبلغ المعدّل" والمدرس بيكمل بزر "تأكيد الدفع".
  /// منع الزيادة عن المديونية سلوك النسخة الأولى (مفيش رصيد مقدّم من هنا).
  bool applyDebtAmountPayment(double amount) {
    if (!isPerSessionGroup) return false;
    final s = scannedStudent.value;
    if (s == null) return false;
    if (amount <= 0) {
      ToastHelper.error('أدخل مبلغًا صحيحًا');
      return false;
    }
    final debt = scannedStudentDebt;
    if (debt <= 0.01) {
      ToastHelper.error('الطالب مفيهوش أي مديونية حاليًا');
      return false;
    }
    if (amount > debt + 0.01) {
      ToastHelper.error(
          'المبلغ أكبر من المديونية المتراكمة (${FormatHelper.formatCurrency(debt)})');
      return false;
    }
    final sessions = sessionsCoveredBy(amount);
    setOverride(amount: amount, note: 'دفعة من المديونية');
    // لازم بعد setOverride مباشرة (بيصفّرها) — عشان confirmPayment يسجّل
    // sessions=N الصح في note الدفعة بدل ما يقدّرها من round(المبلغ/السعر).
    _sessionsCoveredByQuickPay = sessions;
    return true;
  }

  bool get scannedStudentOverdue {
    final s = scannedStudent.value;
    if (s == null) return false;
    final graceDays = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>().paymentGraceDays.value
        : 0;
    return PricingHelper.isOverdue(
      student: s,
      group: _scannedGroup.value,
      allAttendance: _scannedAttendance,
      payments: _scannedPayments,
      graceDays: graceDays,
      siblingGroupMembers: _allStudents,
    );
  }

  // المستحق الأساسي (بدون تعديل يدوي/إخوة): شهري ثابت، أو بالحصة على حسب
  // عدد الحصص المحضورة فعليًا في الشهور المختارة، مع تطبيق نسبة الإعفاء.
  // بيستخدم PricingHelper (نفس مصدر الحساب في شاشة المدفوعات) عشان
  // القيمتين متطابقين دايمًا ومتشملين خصم الإعفاء الجزئي.
  double _computeBaseAmount(Student? s) {
    if (s == null || selectedMonths.isEmpty) return 0;
    double grossDue = 0;
    for (final month in selectedMonths) {
      grossDue += PricingHelper.monthlyDue(
        student: s,
        group: _scannedGroup.value,
        month: month,
        allAttendance: _scannedAttendance,
        siblingGroupMembers: _allStudents,
      );
    }
    // للمجموعات بالحصة الحساب بعدد الحصص غير المدفوعة (sessions= في
    // الـnote) مش بالمبلغ التراكمي — نسيبه زي ما هو.
    if (isPerSessionGroup) return grossDue;

    // اطرح اللي اتدفع بالفعل ويغطّي الشهور دي (FIFO): إجمالي المدفوع
    // ناقص المستحق على الشهور اللي قبل أقدم شهر مختار. من غير ده كان
    // بيعرض قيمة الشهر كاملة حتى لو الطالب دفع جزء منه بالفعل (bug).
    final sorted = [...selectedMonths]..sort();
    final prev = DateTime(sorted.first.year, sorted.first.month - 1);
    final dueBefore = PricingHelper.totalDueThrough(
      student: s,
      group: _scannedGroup.value,
      allAttendance: _scannedAttendance,
      month: prev,
      siblingGroupMembers: _allStudents,
    );
    final totalPaid = _scannedPayments.fold<double>(0, (a, p) => a + p.amount);
    final creditTowardSelected =
        (totalPaid - dueBefore).clamp(0.0, grossDue).toDouble();
    return (grossDue - creditTowardSelected)
        .clamp(0.0, double.infinity)
        .toDouble();
  }

  // هل الطالب الممسوح/المختار من مجموعة مسعّرة بالحصة؟ تُستخدم في الواجهة
  // عشان تبدّل نصوص "شهر" بـ"حصة" في ملخص الدفع وزر التأكيد.
  bool get isPerSessionGroup => _scannedGroup.value?.isPerSession == true;

  // عدد الحصص المحضورة فعليًا ضمن الشهور المختارة — بديل selectedMonths.length
  // في عرض الملخص للمجموعات بالحصة (0 لو المجموعة شهرية).
  int get selectedSessionsCount {
    if (!isPerSessionGroup) return 0;
    int count = 0;
    for (final month in selectedMonths) {
      count += _scannedAttendance
          .where((a) =>
              attendanceCountsAsPresent(a.status) &&
              a.date.year == month.year &&
              a.date.month == month.month)
          .length;
    }
    return count;
  }

  // إجمالي عدد الحصص اللي اتغطّت بدفعات سابقة ضمن الشهور المختارة —
  // بنقرأ العدد المُخزَّن في note كل دفعة ("sessions=N") بدل ما نعتبر
  // كل دفعة = حصة واحدة بالظبط، لأن دفعة واحدة ممكن تغطي كذا حصة مع
  // بعض (زي حصة إمبارح وحصة النهاردة سُددوا في دفعة واحدة).
  int get _paidSessionsInSelectedMonths {
    if (!isPerSessionGroup) return 0;
    var total = 0;
    for (final p in _scannedPayments) {
      final inRange = selectedMonths
          .any((m) => p.date.year == m.year && p.date.month == m.month);
      if (!inRange) continue;
      final match = RegExp(r'sessions=(\d+)').firstMatch(p.note ?? '');
      total += match != null ? int.parse(match.group(1)!) : 1;
    }
    return total;
  }

  // عدد الحصص اللي حضرها الطالب ولسه ماتدفعش عنها — ده اللي المفروض
  // يتحصّل فعليًا (مش كل الحصص اللي حضرها من الأول).
  int get unpaidSessionsCount {
    if (!isPerSessionGroup) return 0;
    final unpaid = selectedSessionsCount - _paidSessionsInSelectedMonths;
    return unpaid < 0 ? 0 : unpaid;
  }

  // عدد الحصص اللي فعليًا هيتحصّل عنها لو ضغط المدرس "دفع الحصص المستحقة"
  // دلوقتي — بياخد في الاعتبار اختياره (sessionsToPay) لو عايز يدفع
  // جزء من المتأخر بس، مش كل حصص unpaidSessionsCount مجبَر عليها.
  int get effectiveSessionsSelected {
    final unpaid = unpaidSessionsCount;
    return unpaid > 0 ? sessionsToPay.value.clamp(1, unpaid) : 0;
  }

  // تواريخ الحصص المستحقة بالظبط (عشان المدرس يشوف "إمبارح + النهاردة"
  // بدل رقم مجرد). مفيش ربط فعلي بين كل دفعة وحصة بعينها في القاعدة،
  // فبنفترض إن الدفعات بتتحصّل على أقدم الحصص الأول (FIFO) — يعني لو
  // اتحصّل حصة واحدة من أصل اتنين، بنعتبرها غطّت الأقدم وسايبة الأحدث.
  List<DateTime> get unpaidSessionDates {
    if (!isPerSessionGroup) return [];
    final dates = <DateTime>[];
    for (final month in selectedMonths) {
      dates.addAll(_scannedAttendance
          .where((a) =>
              attendanceCountsAsPresent(a.status) &&
              a.date.year == month.year &&
              a.date.month == month.month)
          .map((a) => DateTime(a.date.year, a.date.month, a.date.day)));
    }
    dates.sort();
    final paid = _paidSessionsInSelectedMonths;
    return paid >= dates.length ? dates : dates.sublist(paid);
  }

  // هل الطالب حاضر حصص فعلًا ومدفوعله عنها كلها؟ (يمنع تكرار الدفع سواء
  // عن طريق "دفع الحصص المستحقة" أو زر "تأكيد الدفع" مباشرة).
  bool get fullyPaidUp =>
      isPerSessionGroup &&
      selectedSessionsCount > 0 &&
      unpaidSessionsCount == 0;

  // عدد الحصص اللي المدرس دلوقتي مختار يدفع عنها من أصل unpaidSessionsCount
  // — بيسمح بدفع جزء من الحصص المتأخرة بدل ما يكون إجباري تدفع كل
  // المتأخر مرة واحدة (مثلاً ولي الأمر جاي يدفع حصة واحدة بس من أصل
  // اتنين متأخرين). الافتراضي = كل الحصص المستحقة.
  final RxInt sessionsToPay = 1.obs;

  // عدد الحصص اللي فعليًا هتتغطّي بالدفعة الجاية — بنحفظه عشان نضمن إن
  // note الدفعة (sessions=N) بيطابق بالظبط المبلغ المحسوب هنا، حتى لو
  // المدرس بعدين استخدم "تعديل" وغيّر المبلغ يدويًا (وقتها بنرجع نحسب
  // العدد من المبلغ/السعر بدل الاعتماد على القيمة القديمة هنا).
  int _sessionsCoveredByQuickPay = 0;

  // بيتنادى مرة واحدة بس مع كل طالب جديد بيتمسح — الافتراضي دايمًا "ادفع
  // كل الحصص المستحقة" (مش بس clamp للقيمة القديمة)، عشان القيمة اللي
  // فضلت من طالب سابق (زي 1) متفضلش عالقة كافتراض غلط لطالب جديد عنده
  // أكتر من حصة مستحقة.
  void resetSessionsToPaySelection() {
    final unpaid = unpaidSessionsCount;
    sessionsToPay.value = unpaid > 0 ? unpaid : 1;
  }

  void setSessionsToPay(int count) {
    final unpaid = unpaidSessionsCount;
    if (unpaid <= 0) return;
    sessionsToPay.value = count.clamp(1, unpaid);
    if (overrideAmount.value == null) {
      // لسه ماضغطش زر الدفع — بس نحدّث "الإجمالي" المعروض ليطابق العدد
      // الجديد فورًا.
      _recalculateTotal();
    } else {
      // ضغط الزرار قبل كده وبعدين غيّر العدد — لازم نعيد حساب المبلغ
      // المُعلَّق (override) بنفس العدد الجديد فورًا، وإلا هيفضل المبلغ
      // القديم متزامن مع عدد قديم غلط لحد ما يضغط الزرار تاني.
      payAllUnpaidSessions();
    }
  }

  // دفع عدد الحصص المختار (sessionsToPay) من أصل الحصص المستحقة — بيغطّي
  // حالة إن الطالب اتأخر يدفع كذا حصة (مثلاً حصة إمبارح وحصة النهاردة)
  // لكن ولي الأمر عايز يدفع حصة واحدة بس دلوقتي مش الاتنين مع بعض.
  void payAllUnpaidSessions() {
    final s = scannedStudent.value;
    if (s == null || !isPerSessionGroup) return;
    if (selectedSessionsCount == 0) {
      ToastHelper.error('الطالب لسه متسجلش حضور لأي حصة في الفترة المختارة');
      return;
    }
    final unpaid = unpaidSessionsCount;
    if (unpaid <= 0) {
      ToastHelper.error('تم تسجيل دفعة لكل الحصص المستحقة بالفعل');
      return;
    }
    final count = sessionsToPay.value.clamp(1, unpaid);
    setOverride(
      amount: s.effectivePrice * count,
      note: count == 1 ? 'دفع حصة واحدة' : 'دفع $count حصص',
    );
    // لازم بعد setOverride مباشرة — setOverride بيصفّر القيمة دي لأنه
    // مستخدم كمان من حوار "تعديل" اليدوي اللي مش هنعرف فيه عدد الحصص.
    _sessionsCoveredByQuickPay = count;
  }

  void setOverride({double? amount, String? note}) {
    overrideAmount.value = amount;
    overrideNote.value = note?.trim() ?? '';
    // أي تعديل يدوي بيلغي علم «دفع باقة مقدّمًا» (الدوال اللي تحت بترجّعه بعد النداء).
    _packageAdvance = false;
    // أي استخدام تاني لـ setOverride غير payAllUnpaidSessions (زي حوار
    // "تعديل" اليدوي) معناه إحنا مش متأكدين بالظبط كام حصة اتغطّت —
    // confirmPayment هيرجع يحسبها من المبلغ/السعر بدل ما يفترض القيمة
    // القديمة دي.
    _sessionsCoveredByQuickPay = 0;
    _recalculateTotal();
  }

  void _clearPaymentState() {
    scannedStudent.value = null;
    lastPayment.value = null;
    upcomingMonths.clear();
    selectedMonths.clear();
    totalAmount.value = 0;
    overrideAmount.value = null;
    overrideNote.value = '';
    packageShortfallApplied.value = false;
    _packageDiscount = 0;
    _packageAdvance = false;
    _scannedGroup.value = null;
    _scannedAttendance = [];
  }
}
