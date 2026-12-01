// lib/views/students/student_details_page.dart
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:active_class/widgets/whatsapp_send_sheet.dart';
import 'package:active_class/widgets/payment_share_actions.dart';
import 'package:active_class/utils/session_guest.dart';
import 'package:get/get.dart';
import 'package:active_class/utils/whatsapp_launcher.dart';
import 'package:active_class/config/constants.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/controllers/attendance_controller.dart';
import 'package:active_class/controllers/homework_controller.dart';
import 'package:active_class/controllers/payment_controller.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/controllers/session_override_controller.dart';
import 'package:active_class/models/session_override_model.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/homework_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/models/exam_grade_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/widgets/app_panel.dart';
import 'package:active_class/widgets/app_chrome.dart';
import 'package:active_class/widgets/custom_widgets.dart';
import 'package:active_class/widgets/clock_text.dart';
import 'package:active_class/utils/booklet_message.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/payment_note.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/student_statement.dart';
import 'package:active_class/utils/sibling_departure_check.dart';
import 'package:active_class/utils/billing_period.dart';
import 'package:active_class/utils/monthly_report_message.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/team_mode_service.dart';
import 'package:active_class/widgets/edit_student_sheet.dart';
import 'package:active_class/widgets/remove_student_dialog.dart';
import 'package:active_class/widgets/locked_feature.dart';
import 'package:active_class/widgets/archive_event_tile.dart';
import 'package:active_class/utils/archive_history.dart';
import 'package:active_class/views/students/student_performance_tab.dart';
import 'package:active_class/utils/recitation.dart';
import 'package:active_class/views/exams/student_exam_history_page.dart';
import 'package:active_class/views/exams/certificates_sheet.dart';
import 'package:active_class/views/booklets/student_booklets_section.dart';
import 'package:active_class/models/certificate_model.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:media_store_plus/media_store_plus.dart';
import 'package:active_class/widgets/student_points_card.dart';

// أيقونات المجموعات
const _kGroupIconMap = <String, IconData>{
  'group': Icons.groups_rounded,
  'class': Icons.class_rounded,
  'book': Icons.menu_book_rounded,
  'math': Icons.calculate_rounded,
  'science': Icons.science_rounded,
  'language': Icons.language_rounded,
  'code': Icons.code_rounded,
  'star': Icons.star_rounded,
  'music': Icons.music_note_rounded,
  'art': Icons.brush_rounded,
  'sport': Icons.sports_soccer_rounded,
  'english': Icons.translate_rounded,
};

class StudentDetailsPage extends StatefulWidget {
  const StudentDetailsPage({super.key});

  @override
  State<StudentDetailsPage> createState() => _StudentDetailsPageState();
}

class _StudentDetailsPageState extends State<StudentDetailsPage>
    with SingleTickerProviderStateMixin {
  final AttendanceController attendanceController =
      Get.put(AttendanceController());
  final PaymentController paymentController = Get.put(PaymentController());
  final HomeworkController homeworkController = Get.put(HomeworkController());

  Student? student;
  Group? _group;
  List<Group> _groups = [];
  late TabController _tabController;
  // إعداد "الواجب في حضور اليوم": لو مخفي ما يظهرش تبويب الواجب هنا كمان
  // (بيتقرا مرة وقت فتح الشاشة زي صلاحيات الفريق).
  late final bool _showHw = !Get.isRegistered<SettingsController>() ||
      Get.find<SettingsController>().showHomework.value;
  late final bool _showRec = !Get.isRegistered<SettingsController>() ||
      Get.find<SettingsController>().showRecitation.value;
  // التسميع بقى جوه تبويب الواجب (spec 048) → التبويب يظهر لو أي منهم مفعّل.
  late final bool _showHomeworkTab = _showHw || _showRec;
  // بيتقرا مرة واحدة بس وقت فتح الشاشة — متطابق مع باقي أماكن فحص
  // صلاحيات وضع الفريق في التطبيق (بتتحدّث بس عند إعادة الاتصال/فتح
  // التطبيق تاني، مش لحظيًا وسط الاستخدام).
  late final bool _canSeeFinancials = TeamModeService().canSeeFinancials;
  late final bool _canSeeAcademics = TeamModeService().canSeeAcademics;

  @override
  void initState() {
    super.initState();
    student = Get.arguments as Student?;
    _tabController =
        TabController(length: _showHomeworkTab ? 4 : 3, vsync: this);
    if (attendanceController.attendance.isEmpty)
      attendanceController.loadAttendance();
    if (paymentController.payments.isEmpty) paymentController.loadPayments();
    if (homeworkController.homework.isEmpty) homeworkController.loadHomework();
    _loadGroup();
  }

  Future<void> _loadGroup() async {
    final s = student;
    if (s == null) return;
    final List<Object?> results;
    try {
      results = await Future.wait([
        DatabaseService().getGroup(s.groupId),
        DatabaseService().getAllGroups(),
      ]);
    } catch (_) {
      return; // نكمّل من غير بيانات المجموعة بدل ما الشاشة تقع.
    }
    if (mounted) {
      setState(() {
        _group = results[0] as Group?;
        _groups = results[1] as List<Group>;
      });
      // spec 035 — تنبيه "خروج عضو من مجموعة إخوة" لو الطالب ده متأثر.
      final studentCtrl = Get.isRegistered<StudentController>()
          ? Get.find<StudentController>()
          : Get.put(StudentController());
      unawaited(
          checkAndShowSiblingDepartureAlert(context, studentCtrl.students));
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Color get _accentColor {
    final c = _group?.color;
    return c != null ? Color(c) : AppTheme.primaryColor;
  }

  Future<void> _shareMonthlyReport(Student s) async {
    final rawPhone = s.guardianPhone?.trim() ?? '';
    final rawWhatsapp = s.guardianWhatsapp?.trim() ?? '';
    if (rawPhone.isEmpty && rawWhatsapp.isEmpty) {
      ToastHelper.info('أضف رقم أو واتساب ولي الأمر أولاً');
      return;
    }

    // اختيار نوع التقرير: شهر كامل (الافتراضي، مربوط بالفوترة) أو فترة
    // مخصصة (spec 014).
    final kind = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.calendar_month_rounded),
              title: const Text('تقرير شهر'),
              subtitle: const Text('التقرير الشهري المعتاد (حسب صلاحياتك)'),
              onTap: () => Navigator.pop(ctx, 'month'),
            ),
            ListTile(
              leading: const Icon(Icons.date_range_rounded),
              title: const Text('تقرير فترة'),
              subtitle: const Text('من تاريخ لتاريخ — أكاديمي فقط بدون ماليات'),
              onTap: () => Navigator.pop(ctx, 'period'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;

    final settings = Get.find<SettingsController>();
    String? message;

    if (kind == 'month') {
      final collectionMonth = defaultCollectionMonth();
      final picked = await showDatePicker(
        context: context,
        initialDate: collectionMonth,
        firstDate: DateTime(collectionMonth.year - 3, 1, 1),
        lastDate: DateTime(collectionMonth.year, collectionMonth.month + 1, 0),
        helpText: 'اختر شهر التقرير',
      );
      if (picked == null) return;
      final month = DateTime(picked.year, picked.month, 1);
      final start = month;
      final end = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

      final atts = attendanceController.attendance
          .where((a) =>
              a.studentId == s.id &&
              !a.date.isBefore(start) &&
              !a.date.isAfter(end))
          .toList();
      final pays = paymentController.payments
          .where((p) =>
              p.studentId == s.id &&
              !p.date.isBefore(start) &&
              !p.date.isAfter(end))
          .toList();
      final hw = homeworkController.homework
          .where((h) =>
              h.studentId == s.id &&
              !h.date.isBefore(start) &&
              !h.date.isAfter(end))
          .toList();
      final examsMonth = _canSeeAcademics
          ? (await DatabaseService().getStudentExamHistory(s.id!))
              .where((r) =>
                  r.reportMonth.year == month.year &&
                  r.reportMonth.month == month.month)
              .toList()
          : <StudentExamRecord>[];

      message = buildMonthlyReportMessage(
        student: s,
        month: month,
        groupName: _group?.name ?? '-',
        monthAtt: atts,
        monthHw: hw,
        monthPays: pays,
        monthExams: examsMonth,
        teacherName: settings.teacherFullName.value,
        teacherSpecialization: settings.teacherSpecialization.value,
        canSeeFinancials: _canSeeFinancials,
        canSeeAcademics: _canSeeAcademics,
        bookletLines: bookletReportLines(s.id),
      );
    } else {
      // تقرير فترة مخصصة — منتقيي "من" و"إلى"، فلترة بالتاريخ الفعلي
      // (الامتحانات بـ examDate — spec 014 Q1=A)، بدون قسم مالي (Q3=B).
      final now = DateTime.now();
      final from = await showDatePicker(
        context: context,
        initialDate: DateTime(now.year, now.month, 1),
        firstDate: DateTime(2020),
        lastDate: now.add(const Duration(days: 365)),
        helpText: 'من تاريخ',
      );
      if (from == null || !mounted) return;
      final to = await showDatePicker(
        context: context,
        initialDate: from.isAfter(now) ? from : now,
        firstDate: from,
        lastDate: now.add(const Duration(days: 365)),
        helpText: 'إلى تاريخ',
      );
      if (to == null || !mounted) return;
      final start = DateTime(from.year, from.month, from.day);
      final end = DateTime(to.year, to.month, to.day, 23, 59, 59);

      // فترة طويلة جدًا → الرسالة هتطلع ضخمة؛ نحذّر الأول (spec 014).
      final rangeDays = end.difference(start).inDays + 1;
      if (rangeDays > 100) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('فترة طويلة'),
            content: Text(
                'الفترة $rangeDays يوم — الرسالة ممكن تطلع طويلة جدًا. تحب تكمّل؟'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('متابعة')),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }

      final atts = attendanceController.attendance
          .where((a) =>
              a.studentId == s.id &&
              !a.date.isBefore(start) &&
              !a.date.isAfter(end))
          .toList();
      final hw = homeworkController.homework
          .where((h) =>
              h.studentId == s.id &&
              !h.date.isBefore(start) &&
              !h.date.isAfter(end))
          .toList();
      final examsRange = _canSeeAcademics
          ? (await DatabaseService().getStudentExamHistory(s.id!))
              .where((r) =>
                  !r.examDate.isBefore(start) && !r.examDate.isAfter(end))
              .toList()
          : <StudentExamRecord>[];

      message = buildMonthlyReportMessage(
        student: s,
        month: start,
        periodStart: start,
        periodEnd: DateTime(to.year, to.month, to.day),
        groupName: _group?.name ?? '-',
        monthAtt: atts,
        monthHw: hw,
        monthPays: const [],
        monthExams: examsRange,
        teacherName: settings.teacherFullName.value,
        teacherSpecialization: settings.teacherSpecialization.value,
        canSeeFinancials: _canSeeFinancials,
        canSeeAcademics: _canSeeAcademics,
      );
    }

    if (!mounted) return;
    await launchGuardianWhatsapp(
      context: context,
      phone: rawPhone,
      whatsapp: rawWhatsapp,
      message: message,
      dialCode: settings.countryDial.value,
    );
  }

  // ─── حذف الطالب (أرشفة / حذف نهائي) ──────────────────────────────────────
  void _confirmRemove(Student s) {
    if (s.id == null) return;
    // نمسك الـNavigator بتاع الصفحة قبل أي await — استخدام context مباشرة
    // بعده بيولّد تحذير use_build_context_synchronously.
    final pageNavigator = Navigator.of(context);
    // الصفحة دي ممكن توصلها من مسارات معملتش Get.put(StudentController())
    // قبلها خالص (زي بحث الصفحة الرئيسية) — لازم isRegistered بدل find
    // المباشر، وإلا هترمي استثناء.
    final studentCtrl = Get.isRegistered<StudentController>()
        ? Get.find<StudentController>()
        : Get.put(StudentController());
    showRemoveStudentDialog(
      context,
      student: s,
      canDelete: TeamModeService().canDeleteStudentsNow,
      onArchive: () => studentCtrl.archiveStudent(s.id!),
      onDeletePermanently: () => studentCtrl.deleteStudent(s.id!),
      onRemoved: () => pageNavigator.pop(),
    );
  }

  // ─── شهادة تقدير لطالب واحد (spec 018) ──────────────────────────────────
  Future<void> _openStudentCertificate(Student s) async {
    if (s.id == null) return;
    final history = await DatabaseService().getStudentExamHistory(s.id!);
    final passed = history
        .where(
            (r) => r.grade != null && !r.isAbsent && r.grade! > r.passingGrade)
        .toList();
    if (!mounted) return;
    if (passed.isEmpty) {
      ToastHelper.info('الطالب لسه مجابش أكتر من درجة النجاح في أي امتحان');
      return;
    }

    StudentExamRecord? rec = passed.first;
    if (passed.length > 1) {
      rec = await showModalBottomSheet<StudentExamRecord>(
        context: context,
        builder: (_) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text('اختَر امتحانًا للشهادة',
                    style: TextStyle(
                        fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
              ),
              ...passed.map((r) => ListTile(
                    title: Text(r.examName,
                        style: const TextStyle(fontFamily: 'Cairo')),
                    subtitle: Text(
                        '${FormatHelper.formatGrade(r.grade!)} / ${FormatHelper.formatGrade(r.maxGrade)}',
                        style:
                            const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                    onTap: () => Navigator.pop(context, r),
                  )),
            ],
          ),
        ),
      );
    }
    if (rec == null || !mounted) return;

    final settings = Get.find<SettingsController>();
    final pct = rec.maxGrade > 0 ? rec.grade! / rec.maxGrade * 100 : 0.0;
    final tn = settings.teacherFullName.value.trim();
    final ts = settings.teacherSpecialization.value.trim();
    final data = CertificateData(
      studentName: s.name,
      kind: CertKind.examExcellence,
      achievementText: 'تقديرًا لتفوّقه في امتحان «${rec.examName}»',
      gradeText:
          'الدرجة: ${FormatHelper.formatGrade(rec.grade!)} من ${FormatHelper.formatGrade(rec.maxGrade)} (${pct.toStringAsFixed(0)}%)',
      dateText: FormatHelper.formatFullDate(rec.examDate),
      teacherName: tn.isEmpty ? null : tn,
      teacherSpecialization: ts.isEmpty ? null : ts,
      teacherTitle: settings.teacherTitle,
    );
    Get.to(() => CertificatesSheet(
          title: 'شهادة تقدير — ${s.name}',
          fileName: 'شهادة_${s.name}',
          items: [data],
        ));
  }

  // ─── تعديل الطالب ────────────────────────────────────────────────────────
  Future<void> _editStudent(Student s) async {
    final updated = await showEditStudentSheet(
      context,
      student: s,
      accentColor: _accentColor,
      groups: _groups,
    );
    if (updated != null && mounted) {
      setState(() => student = updated);
      _loadGroup();
    }
  }

  // ─── Build ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final s = student;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('تفاصيل الطالب')),
        body: const Center(child: Text('لم يتم العثور على بيانات الطالب')),
      );
    }

    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = t.brand;
    final initials = s.name.trim().isNotEmpty ? s.name.trim()[0] : '؟';

    return Scaffold(
      backgroundColor: t.page,
      appBar: buildBoardAppBar(
        context,
        title: 'بيانات الطالب',
        actions: [
          IconButton(
            tooltip: 'رسالة واتساب',
            icon: const Icon(Icons.chat_rounded),
            onPressed: () => showStudentWhatsappSheet(context, s),
          ),
          IconButton(
            tooltip: 'تعديل بيانات الطالب',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () => _editStudent(s),
          ),
          if (_canSeeAcademics)
            IconButton(
              tooltip: 'شهادة تقدير',
              icon: const Icon(Icons.workspace_premium_rounded),
              onPressed: () => _openStudentCertificate(s),
            ),
          PopupMenuButton<String>(
            tooltip: 'المزيد',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              if (v == 'qr') _showQRDialog(context, s);
              if (v == 'delete') _confirmRemove(s);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'qr',
                child: Row(children: [
                  Icon(Icons.qr_code_rounded, size: 20),
                  SizedBox(width: 10),
                  Text('عرض QR'),
                ]),
              ),
              if (!s.isArchived)
                PopupMenuItem(
                  value: 'delete',
                  child: Row(children: [
                    Icon(Icons.delete_outline_rounded,
                        size: 20, color: t.danger),
                    const SizedBox(width: 10),
                    Text('حذف الطالب', style: TextStyle(color: t.danger)),
                  ]),
                ),
            ],
          ),
        ],
      ),
      body: Obx(() {
        final studentAtts = attendanceController.attendance
            .where((a) => a.studentId == s.id)
            .toList();
        final studentPays = paymentController.payments
            .where((p) => p.studentId == s.id)
            .toList();
        final studentHomework = homeworkController.homework
            .where((h) => h.studentId == s.id)
            .toList();
        final presentCount = studentAtts
            .where((a) => attendanceCountsAsPresent(a.status))
            .length;
        final absentCount = studentAtts
            .where(
                (a) => normalizeAttendanceStatus(a.status) == ATTENDANCE_ABSENT)
            .length;
        final attRate = studentAtts.isEmpty
            ? 0.0
            : (presentCount / studentAtts.length) * 100;
        // spec 038 — "إجمالي المدفوعات" رقم مالي حقيقي (فلوس دخلت
        // فعليًا من ولي الأمر)، فيستبعد صفوف إسقاط المديونية. المديونية
        // المتبقية تحت (accumulatedDebt) تفضل تاخد studentPays الكاملة
        // عشان الإسقاط يصفّرها فعليًا (راجع research.md § تفصيل تقني مهم).
        final totalPaid = studentPays
            .where((p) => p.isCollection)
            .fold<double>(0.0, (sum, p) => sum + p.amount);
        final siblingMembers = Get.isRegistered<StudentController>()
            ? Get.find<StudentController>().students
            : null;
        // الكامل (للإسقاط) والمعروض بعد مهلة السماح (للكارت والتفاصيل والإيصال).
        final rawDebt = PricingHelper.accumulatedDebt(
          student: s,
          group: _group,
          allAttendance: studentAtts,
          payments: studentPays,
          siblingGroupMembers: siblingMembers,
        );
        final graceDays = Get.isRegistered<SettingsController>()
            ? Get.find<SettingsController>().paymentGraceDays.value
            : 0;
        final accumulatedDebt = PricingHelper.graceAwareDebt(
          student: s,
          group: _group,
          allAttendance: studentAtts,
          payments: studentPays,
          graceDays: graceDays,
          siblingGroupMembers: siblingMembers,
        );

        return NestedScrollView(
          headerSliverBuilder: (_, __) => [
            SliverToBoxAdapter(
              child: Column(children: [
                // ── Header ─────────────────────────────────────────────
                _buildHeader(context, s, initials, primary, isDark,
                    presentCount, absentCount, attRate, totalPaid),
                // ── نقاط الطالب ومستواه (بنسبة الالتزام) ───────────────
                if (_canSeeAcademics)
                  StudentPointsCard(
                      student: s,
                      groupName: _group?.name,
                      refreshKey: studentAtts.length +
                          studentHomework.length),
                // ── Actions ────────────────────────────────────────────
                _buildActions(context, s, primary),
                // ── TabBar ─────────────────────────────────────────────
                _buildTabBar(primary, isDark),
              ]),
            ),
          ],
          body: TabBarView(
            controller: _tabController,
            children: [
              _AttendanceTab(
                  transferAt: s.groupSince,
                  groupName: _group?.name,
                  attendance: studentAtts,
                  presentCount: presentCount,
                  absentCount: absentCount,
                  attRate: attRate,
                  accentColor: primary,
                  groupOverrides: Get.isRegistered<SessionOverrideController>()
                      ? Get.find<SessionOverrideController>()
                          .overrides
                          .where((o) =>
                              o.groupId == s.groupId &&
                              // طالب اتنقل: الحصص الاستثنائية قبل انضمامه للمجموعة ما تخصّوش.
                              (s.groupSince == null ||
                                  !DateTime(o.date.year, o.date.month,
                                          o.date.day)
                                      .isBefore(DateTime(
                                          s.groupSince!.year,
                                          s.groupSince!.month,
                                          s.groupSince!.day))))
                          .toList()
                      : const [],
                  archiveEvents: Get.isRegistered<AttendanceController>()
                      ? Get.find<AttendanceController>()
                          .archiveEvents
                          .where((e) => e.studentId == s.id)
                          .toList()
                      : const []),
              // spec 050 — الأداء: مؤشرات + اتجاه + إرسال لولي الأمر
              _canSeeAcademics
                  ? StudentPerformanceTab(
                      key: ValueKey('perf_${s.id}'),
                      student: s,
                      groupName: _group?.name)
                  : const LockedSectionPlaceholder(),
              if (_showHomeworkTab)
                _HomeworkTab(
                    homework: studentHomework,
                    attendance: studentAtts,
                    showHomework: _showHw,
                    showRecitation: _showRec,
                    accentColor: primary),
              _canSeeFinancials
                  ? _PaymentsTab(
                      student: s,
                      group: _group,
                      allAttendance: studentAtts,
                      siblingGroupMembers: Get.isRegistered<StudentController>()
                          ? Get.find<StudentController>().students
                          : null,
                      payments: studentPays,
                      totalPaid: totalPaid,
                      accumulatedDebt: accumulatedDebt,
                      rawDebt: rawDebt,
                      graceDays: graceDays,
                      accentColor: primary)
                  : const LockedSectionPlaceholder(),
            ],
          ),
        );
      }),
    );
  }

  // ─── Header ───────────────────────────────────────────────────────────────
  Widget _buildHeader(
      BuildContext context,
      Student s,
      String initials,
      Color primary,
      bool isDark,
      int presentCount,
      int absentCount,
      double attRate,
      double totalPaid) {
    final t = context.tokens;
    // ألوان الأرقام فوق السبورة: درجات الوضع الداكن لأن خلفيتها غامقة دايمًا.
    final on = AppTokens.dark;
    final rateColor = attRate >= 75
        ? on.positive
        : attRate >= 50
            ? t.chalk
            : on.danger;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: t.board,
        borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(AppRadius.board)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpace.lg, AppSpace.xs, AppSpace.lg, AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Avatar + اسم
            Row(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: t.chalk,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(initials,
                      style: AppType.greeting.copyWith(color: t.onChalk)),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(s.name,
                        style: AppType.greeting.copyWith(color: t.boardInk),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Wrap(spacing: AppSpace.sm, runSpacing: 4, children: [
                      _HeaderBadge(Icons.qr_code_rounded, s.code),
                      if (_group != null)
                        _HeaderBadge(
                            _kGroupIconMap[_group!.icon ?? ''] ??
                                Icons.groups_rounded,
                            _group!.name),
                    ]),
                  ])),
            ]),

            // معلومات إضافية
            if ((s.guardianPhone?.isNotEmpty ?? false) ||
                s.birthDate != null ||
                s.attendanceStart != null) ...[
              const SizedBox(height: AppSpace.md),
              Wrap(spacing: AppSpace.md, runSpacing: 6, children: [
                if (s.guardianPhone?.isNotEmpty ?? false)
                  _InfoChip(Icons.phone_rounded, s.guardianPhone!),
                if (s.attendanceStart != null)
                  _InfoChip(Icons.date_range_rounded,
                      'منذ ${FormatHelper.formatDate(s.attendanceStart)}'),
                if (s.birthDate != null)
                  _InfoChip(
                      Icons.cake_rounded, FormatHelper.formatDate(s.birthDate)),
              ]),
            ],

            const SizedBox(height: AppSpace.lg),

            // أرقام (من غير خلفيات ملوّنة، اللون على الرقم بس)
            Row(children: [
              Expanded(
                  child: BoardStat(
                      label: 'نسبة الحضور',
                      value: '${attRate.toStringAsFixed(0)}%',
                      color: rateColor)),
              Expanded(
                  child: BoardStat(
                      label: 'حضور',
                      value: '$presentCount',
                      color: on.positive)),
              Expanded(
                  child: BoardStat(
                      label: 'غياب',
                      value: '$absentCount',
                      color: absentCount > 0 ? on.danger : t.boardInkSoft)),
              Expanded(
                  child: BoardStat(
                      label: 'مدفوع',
                      value: _canSeeFinancials
                          ? FormatHelper.formatCurrency(totalPaid)
                          : '🔒',
                      color: t.boardInk)),
            ]),
          ],
        ),
      ),
    );
  }

  // ─── Actions ──────────────────────────────────────────────────────────────
  Widget _buildActions(BuildContext context, Student s, Color primary) {
    final t = context.tokens;
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
      child: Row(children: [
        _ActionChip(
          icon: Icons.chat_rounded,
          label: 'تقرير واتساب',
          color: t.positive,
          onTap: () => _shareMonthlyReport(s),
        ),
        const SizedBox(width: 8),
        _ActionChip(
          icon: Icons.qr_code_rounded,
          label: 'QR Code',
          color: primary,
          onTap: () => _showQRDialog(context, s),
        ),
        const SizedBox(width: 8),
        _ActionChip(
          icon: Icons.assignment_rounded,
          label: 'الامتحانات',
          color: primary,
          locked: !_canSeeAcademics,
          onTap: () => Get.to(() =>
              StudentExamHistoryPage(studentId: s.id!, studentName: s.name)),
        ),
        if (s.guardianPhone?.isNotEmpty ?? false) ...[
          const SizedBox(width: 8),
          _ActionChip(
            icon: Icons.phone_rounded,
            label: 'اتصال',
            color: primary,
            onTap: () async {
              final uri = Uri(scheme: 'tel', path: s.guardianPhone);
              if (await canLaunchUrl(uri)) await launchUrl(uri);
            },
          ),
        ],
      ]),
    );
  }

  // ─── TabBar ───────────────────────────────────────────────────────────────
  Widget _buildTabBar(Color primary, bool isDark) {
    final t = context.tokens;
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
      child: Container(
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: t.line),
        ),
        padding: const EdgeInsets.all(4),
        child: TabBar(
          controller: _tabController,
          indicator: BoxDecoration(
            color: t.board,
            borderRadius: BorderRadius.circular(AppRadius.control - 4),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          labelColor: t.boardInk,
          unselectedLabelColor: t.inkSoft,
          labelStyle: AppType.caption.copyWith(fontWeight: FontWeight.w700),
          unselectedLabelStyle: AppType.caption,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          tabs: [
            const Tab(text: 'سجل الحضور'),
            const Tab(text: 'الأداء'),
            if (_showHomeworkTab)
              Tab(
                  text: _showHw
                      ? (_showRec ? 'واجب وتسميع' : 'الواجب')
                      : 'التسميع'),
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown, child: Text('المدفوعات'))),
                  if (!_canSeeFinancials) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.lock_rounded, size: 12),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── QR Dialog ────────────────────────────────────────────────────────────
  void _showQRDialog(BuildContext context, Student s) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('QR Code', textAlign: TextAlign.center),
        content: SizedBox(
          width: 280,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s.name,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                textAlign: TextAlign.center),
            if (_group != null) ...[
              const SizedBox(height: 4),
              Text('المجموعة: ${_group!.name}',
                  style: const TextStyle(fontSize: 13),
                  textAlign: TextAlign.center),
            ],
            const SizedBox(height: 14),
            if (s.code.trim().isEmpty)
              const Text('لا يوجد كود', style: TextStyle(color: Colors.red))
            else
              Container(
                decoration: BoxDecoration(
                  border: Border.all(
                      color: _accentColor.withValues(alpha: 0.3), width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(8),
                child: QrImageView(
                    data: s.code,
                    version: QrVersions.auto,
                    size: 200,
                    backgroundColor: Colors.white),
              ),
            const SizedBox(height: 10),
            Text(s.code,
                style: TextStyle(color: context.tokens.inkSoft, fontSize: 13)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق')),
          FilledButton.icon(
            onPressed: s.code.trim().isEmpty
                ? null
                : () async {
                    final ok = await _saveStudentQrImage(s);
                    if (!ctx.mounted) return;
                    if (ok) {
                      ToastHelper.success('تم حفظ صورة QR');
                    } else {
                      ToastHelper.error('تعذر حفظ صورة QR');
                    }
                  },
            style: FilledButton.styleFrom(
                backgroundColor: context.tokens.brand,
                minimumSize: const Size(44, 44)),
            icon: const Icon(Icons.download_rounded),
            label: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  // ─── Save QR ──────────────────────────────────────────────────────────────
  Future<bool> _saveStudentQrImage(Student s) async {
    try {
      const int qrSize = 700;
      const double padding = 40, spacing = 24;
      final painter = QrPainter(
        data: s.code,
        version: QrVersions.auto,
        eyeStyle: const QrEyeStyle(color: Color(0xFF000000)),
        dataModuleStyle: const QrDataModuleStyle(color: Color(0xFF000000)),
      );
      final ui.Image qrImage = await painter.toImage(qrSize.toDouble());

      const tsTitle = TextStyle(
          color: Colors.black,
          fontSize: 48,
          fontWeight: FontWeight.w600,
          fontFamily: 'Cairo');
      const tsSub =
          TextStyle(color: Colors.black, fontSize: 36, fontFamily: 'Cairo');

      final tpName = TextPainter(
        text: TextSpan(text: s.name, style: tsTitle),
        textAlign: TextAlign.center,
        textDirection: ui.TextDirection.rtl,
      )..layout(maxWidth: qrSize.toDouble());

      final groupLine = (_group?.name.isNotEmpty ?? false)
          ? 'المجموعة: ${_group!.name}'
          : null;
      final TextPainter? tpGroup = groupLine == null
          ? null
          : (TextPainter(
              text: TextSpan(text: groupLine, style: tsSub),
              textAlign: TextAlign.center,
              textDirection: ui.TextDirection.rtl)
            ..layout(maxWidth: qrSize.toDouble()));

      final tpCode = TextPainter(
        text: TextSpan(text: 'الكود: ${s.code}', style: tsSub),
        textAlign: TextAlign.center,
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: qrSize.toDouble());

      final double textH =
          tpName.height + (tpGroup?.height ?? 0) + tpCode.height + spacing * 2;
      final int w = (qrSize + padding * 2).round();
      final int h = (padding + qrSize + spacing + textH + padding).round();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..color = const Color(0xFFFFFFFF));
      final qrL = (w - qrSize) / 2;
      canvas.drawImageRect(
          qrImage,
          Rect.fromLTWH(0, 0, qrSize.toDouble(), qrSize.toDouble()),
          Rect.fromLTWH(qrL, padding, qrSize.toDouble(), qrSize.toDouble()),
          Paint());

      double y = padding + qrSize + spacing;
      tpName.paint(canvas, Offset((w - tpName.width) / 2, y));
      y += tpName.height + 8;
      if (tpGroup != null) {
        tpGroup.paint(canvas, Offset((w - tpGroup.width) / 2, y));
        y += tpGroup.height + 8;
      }
      tpCode.paint(canvas, Offset((w - tpCode.width) / 2, y));

      final byteData = await (await recorder.endRecording().toImage(w, h))
          .toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return false;

      await Permission.storage.request();
      await MediaStore.ensureInitialized();
      MediaStore.appFolder = 'ActiveClass';

      final tmpDir = await getTemporaryDirectory();
      final tmpFile = File('${tmpDir.path}/student_qr_${s.code}.png');
      await tmpFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      var saveInfo = await MediaStore().saveFile(
          tempFilePath: tmpFile.path,
          dirType: DirType.photo,
          dirName: DirType.photo.defaults);
      if (saveInfo?.uri == null) {
        saveInfo = await MediaStore().saveFile(
            tempFilePath: tmpFile.path,
            dirType: DirType.download,
            dirName: DirType.download.defaults);
      }

      final success = saveInfo?.uri != null;
      if (success) {
        try {
          final path = await MediaStore()
              .getFilePathFromUri(uriString: saveInfo!.uri.toString());
          if (path != null && path.isNotEmpty) {
            await DatabaseService().updateStudent(s.copyWith(qrPath: path));
          }
        } catch (_) {}
      }
      return success;
    } catch (_) {
      return false;
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Header helpers
// ─────────────────────────────────────────────────────────────────────────────
class _HeaderBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  const _HeaderBadge(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.tokens.boardLine,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: Colors.white, size: 13),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _InfoChip(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: Colors.white.withValues(alpha: 0.8), size: 13),
      const SizedBox(width: 4),
      Text(label,
          style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Action chip
// ─────────────────────────────────────────────────────────────────────────────
class _ActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool locked;
  const _ActionChip(
      {required this.icon,
      required this.label,
      required this.color,
      required this.onTap,
      this.locked = false});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Expanded(
      child: LockBadge(
        locked: locked,
        child: Material(
          color: t.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
            side: BorderSide(color: t.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: locked ? showLockedPermissionHint : onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: color, size: 22),
                    const SizedBox(height: 2),
                    Text(label,
                        style: AppType.caption.copyWith(
                            color: t.ink, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Attendance tab
// ─────────────────────────────────────────────────────────────────────────────
class _AttendanceTab extends StatelessWidget {
  final List<Attendance> attendance;
  final int presentCount;
  final int absentCount;
  final double attRate;
  final Color accentColor;
  final List<SessionOverride> groupOverrides;
  // spec 047 — أحداث أرشفة/استعادة الطالب (عرض فقط بين السجلات).
  final List<ArchiveEvent> archiveEvents;
  // spec 060 — تاريخ انضمام الطالب لمجموعته الحالية (لو اتنقل) واسمها.
  final DateTime? transferAt;
  final String? groupName;

  const _AttendanceTab({
    this.transferAt,
    this.groupName,
    required this.attendance,
    required this.presentCount,
    required this.absentCount,
    required this.attRate,
    required this.accentColor,
    this.groupOverrides = const [],
    this.archiveEvents = const [],
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // إعدادات إظهار التفاعل/التسميع (لو المدرس أخفاهم ما يظهروش هنا كمان).
    final cfg = Get.find<SettingsController>();
    final showInteraction = cfg.showInteraction.value;
    // spec 047 — سجلات الحضور + أحداث الأرشفة مرتّبة بالتاريخ. الأحداث
    // للعرض فقط: العدّادات تحت (حاضر/المجموع) تحسب سجلات الحضور بس.
    final sorted = mergeAttendanceAndArchive(attendance, archiveEvents,
        transferAt: transferAt, groupName: groupName);

    // تجميع بالشهر
    final Map<String, List<TimelineItem>> byMonth = {};
    for (final a in sorted) {
      final label = DateFormat('MMMM yyyy', 'ar').format(a.at);
      (byMonth[label] ??= []).add(a);
    }
    final months = byMonth.keys.toList();

    if (sorted.isEmpty) {
      return Center(
        child: SingleChildScrollView(
            child: EmptyState(
          icon: Icons.calendar_today_rounded,
          title: 'لا توجد سجلات حضور',
          subtitle: 'سيظهر هنا سجل الحضور عند التسجيل',
        )),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // شريط التقدم
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.tokens.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.tokens.line),
          ),
          child: Column(children: [
            Row(children: [
              Expanded(
                  child: _MiniStat(
                      'حضور', '$presentCount', context.tokens.positive)),
              Expanded(
                  child:
                      _MiniStat('غياب', '$absentCount', context.tokens.danger)),
              Expanded(
                  child: _MiniStat(
                      'النسبة',
                      '${attRate.toStringAsFixed(0)}%',
                      attRate >= 75
                          ? context.tokens.positive
                          : attRate >= 50
                              ? context.tokens.caution
                              : context.tokens.danger)),
            ]),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: attendance.isEmpty ? 0 : attRate / 100,
                minHeight: 8,
                backgroundColor: context.tokens.danger.withValues(alpha: 0.15),
                valueColor: AlwaysStoppedAnimation(attRate >= 75
                    ? context.tokens.positive
                    : attRate >= 50
                        ? context.tokens.cautionBar
                        : context.tokens.danger),
              ),
            ),
          ]),
        ),

        const SizedBox(height: 16),

        // spec 032 — حصص ملغاة / تعويضية / إضافية للمجموعة
        if (groupOverrides.isNotEmpty) ...[
          _SessionOverridesSection(overrides: groupOverrides, isDark: isDark),
          const SizedBox(height: 16),
        ],

        // قائمة بالشهر
        ...months.map((month) {
          final list = byMonth[month]!;
          final recordsOnly =
              list.whereType<AttendanceItem>().map((e) => e.record).toList();
          final mPresent = recordsOnly
              .where((a) => attendanceCountsAsPresent(a.status))
              .length;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, top: 4),
                  child: Row(children: [
                    Text(month,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 14)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: context.tokens.positive.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('$mPresent/${recordsOnly.length}',
                          style: const TextStyle(
                              color: Colors.green,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: context.tokens.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.tokens.line),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 0, indent: 56),
                    itemBuilder: (_, i) {
                      final item = list[i];
                      if (item is ArchiveItem) {
                        return ArchiveEventTile(event: item.event);
                      }
                      if (item is TransferItem) {
                        final t = context.tokens;
                        return ListTile(
                          leading: Icon(Icons.swap_horiz_rounded,
                              color: t.brand, size: 22),
                          title: Text(
                              item.groupName == null
                                  ? 'انتقل لمجموعة جديدة'
                                  : 'انضم لمجموعة ${item.groupName}',
                              style: AppType.label.copyWith(color: t.ink)),
                          subtitle: Text(
                              '${FormatHelper.formatFullDate(item.at)} — الحضور اللي قبل كده كان في مجموعته السابقة',
                              style:
                                  AppType.caption.copyWith(color: t.inkSoft)),
                        );
                      }
                      final a = (item as AttendanceItem).record;
                      final norm = normalizeAttendanceStatus(a.status);
                      final isLate = norm == ATTENDANCE_LATE;
                      final counts = attendanceCountsAsPresent(a.status);
                      final c = attendanceStatusColor(norm);
                      return ListTile(
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isLate
                                ? Icons.schedule_rounded
                                : counts
                                    ? Icons.check_rounded
                                    : Icons.close_rounded,
                            color: c,
                            size: 18,
                          ),
                        ),
                        title: Text(FormatHelper.formatFullDate(a.date),
                            style: const TextStyle(fontSize: 13)),
                        // حصة تعويضية (ضيف في مجموعة تانية) + spec 040: إيموجي
                        // التفاعل لنفس اليوم لو مسجَّل.
                        subtitle: () {
                          final parts = <String>[
                            if (guestGroupIdOf(a) != null)
                              'حصة تعويضية (ضيف في مجموعة تانية)',
                            if (showInteraction &&
                                interactionEmoji(a.interaction).isNotEmpty)
                              '${interactionEmoji(a.interaction)} ${interactionLabel(a.interaction)}',
                          ];
                          return parts.isEmpty
                              ? null
                              : Text(parts.join(' · '),
                                  style: const TextStyle(fontSize: 11));
                        }(),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(a.status,
                              style: TextStyle(
                                  color: c,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700)),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ]);
        }),
      ],
    );
  }
}

// spec 032 — قسم "حصص ملغاة / تعويضية / إضافية" أعلى سجل حضور الطالب.
// عرض فقط — مش بيتحسب في نسبة الحضور (اللي مبنية على صفوف attendance).
class _SessionOverridesSection extends StatelessWidget {
  final List<SessionOverride> overrides;
  final bool isDark;
  const _SessionOverridesSection(
      {required this.overrides, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final sorted = List.of(overrides)..sort((a, b) => b.date.compareTo(a.date));
    final df = DateFormat('d MMMM yyyy', 'ar');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.tokens.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('حصص استثنائية',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        const SizedBox(height: 8),
        ...sorted.map((o) {
          final Color c;
          final String label;
          switch (o.type) {
            case SessionOverrideType.cancelled:
              c = const Color(0xFFEF4444);
              label = 'الحصة اتلغت';
              break;
            case SessionOverrideType.makeup:
              c = const Color(0xFF10B981);
              label = o.compensatesDate != null
                  ? 'حصة معوّضة عن ${df.format(o.compensatesDate!)}'
                  : 'حصة معوّضة';
              break;
            case SessionOverrideType.extra:
              c = const Color(0xFF6366F1);
              label = 'حصة إضافية';
              break;
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Icon(Icons.circle, size: 8, color: c),
              const SizedBox(width: 8),
              Text(df.format(o.date),
                  style:
                      TextStyle(fontSize: 12, color: context.tokens.inkSoft)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700, color: c)),
              ),
            ]),
          );
        }),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Homework + recitation tab (إعادة تصميم 2026-10-15)
// ─────────────────────────────────────────────────────────────────────────────
class _DayEntry {
  Homework? hw;
  int? rec;
  int recMax = kRecitationDefaultMax;
  _DayEntry();
}

// لون الدرجة بنسبتها لدرجتها العظمى (≥80% أخضر، ≥50% كهرماني).
Color _recColor(int g, int max) => g >= max * 0.8
    ? const Color(0xFF10B981)
    : g >= max * 0.5
        ? const Color(0xFFF59E0B)
        : const Color(0xFFEF4444);

Color _rateColor(double pct) => pct >= 75
    ? const Color(0xFF10B981)
    : pct >= 50
        ? const Color(0xFFF59E0B)
        : const Color(0xFFEF4444);

enum _HwFilter { all, homework, recitation }

class _HomeworkTab extends StatefulWidget {
  final List<Homework> homework;
  final List<Attendance> attendance; // لدرجات التسميع (spec 048)
  final bool showHomework;
  final bool showRecitation;
  final Color accentColor;

  const _HomeworkTab({
    required this.homework,
    this.attendance = const [],
    this.showHomework = true,
    this.showRecitation = true,
    required this.accentColor,
  });

  @override
  State<_HomeworkTab> createState() => _HomeworkTabState();
}

class _HomeworkTabState extends State<_HomeworkTab> {
  _HwFilter _filter = _HwFilter.all;

  static const _recAccent = Color(0xFF0EA5E9);
  static const _hwAccent = Color(0xFF3B82F6);

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final recMaxNow = currentRecitationMax(
        Get.isRegistered<SettingsController>()
            ? Get.find<SettingsController>().recitationMax.value
            : null);

    // يوم واحد = واجب و/أو درجة تسميع
    final days = <DateTime, _DayEntry>{};
    if (w.showHomework) {
      for (final h in w.homework) {
        final d = DateTime(h.date.year, h.date.month, h.date.day);
        (days[d] ??= _DayEntry()).hw = h;
      }
    }
    if (w.showRecitation) {
      for (final a in w.attendance) {
        final g = recitationGradeOf(a);
        if (g == null) continue;
        final d = DateTime(a.date.year, a.date.month, a.date.day);
        final e = (days[d] ??= _DayEntry());
        e.rec = g;
        e.recMax = recitationMaxOf(a);
      }
    }

    // ── إحصاءات الواجب ──
    final hwList = w.showHomework ? w.homework : const <Homework>[];
    final done = hwList
        .where((h) => normalizeHomeworkStatus(h.status) == HOMEWORK_DONE)
        .length;
    final partial = hwList
        .where((h) => normalizeHomeworkStatus(h.status) == HOMEWORK_PARTIAL)
        .length;
    final notDone = hwList
        .where((h) => normalizeHomeworkStatus(h.status) == HOMEWORK_NOT_DONE)
        .length;
    final hwTotal = done + partial + notDone;
    // الناقص = نص درجة في نسبة الالتزام
    final hwRate =
        hwTotal == 0 ? 0.0 : ((done + partial * 0.5) / hwTotal) * 100;

    // ── إحصاءات التسميع ──
    final hasRec = w.showRecitation && recitationCount(w.attendance) > 0;
    final monthStart = DateTime(DateTime.now().year, DateTime.now().month, 1);
    final recMonthAvg =
        recitationAverage(w.attendance, month: monthStart, scaleTo: recMaxNow);
    final recTotalAvg = recitationAverage(w.attendance, scaleTo: recMaxNow);
    final recMonthN = recitationCount(w.attendance, month: monthStart);
    final recTotalN = recitationCount(w.attendance);

    final hasHwStats = w.showHomework && hwTotal > 0;
    final canFilter = hasHwStats && hasRec;

    // ── الأيام بعد الفلتر ──
    bool pass(_DayEntry e) {
      switch (_filter) {
        case _HwFilter.all:
          return true;
        case _HwFilter.homework:
          return e.hw != null;
        case _HwFilter.recitation:
          return e.rec != null;
      }
    }

    final sortedDays = days.keys.where((d) => pass(days[d]!)).toList()
      ..sort((a, b) => b.compareTo(a));

    final Map<String, List<DateTime>> byMonth = {};
    for (final d in sortedDays) {
      final label = DateFormat('MMMM yyyy', 'ar').format(d);
      (byMonth[label] ??= []).add(d);
    }

    if (days.isEmpty) {
      return Center(
        child: SingleChildScrollView(
            child: EmptyState(
          icon: Icons.menu_book_outlined,
          title: w.showHomework && w.showRecitation
              ? 'لا توجد سجلات واجب أو تسميع'
              : w.showRecitation
                  ? 'لا توجد درجات تسميع'
                  : 'لا توجد سجلات واجب',
          subtitle: 'سيظهر هنا السجل عند التسجيل',
        )),
      );
    }

    BoxDecoration cardDeco() => BoxDecoration(
          color: context.tokens.surface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: isDark
              ? []
              : [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 3))
                ],
        );

    Widget filterChip(String label, _HwFilter f, Color c) {
      final on = _filter == f;
      return GestureDetector(
        onTap: () => setState(() => _filter = f),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          decoration: BoxDecoration(
            color: on ? c.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: on ? c : Colors.grey.withValues(alpha: 0.35),
                width: on ? 1.5 : 1),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                  color: on ? c : context.tokens.inkSoft)),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // ═══ نظرة عامة: عمودين (الواجب | التسميع) ═══
        if (hasHwStats || hasRec)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: cardDeco(),
            child: IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasHwStats)
                      Expanded(
                        child: _HwOverviewColumn(
                          icon: Icons.menu_book_rounded,
                          title: 'الواجب',
                          value: '${hwRate.toStringAsFixed(0)}%',
                          caption: 'نسبة الالتزام',
                          progress: hwRate / 100,
                          color: _rateColor(hwRate),
                          lines: [
                            'عمل $done  •  ناقص $partial  •  لم يعمل $notDone',
                          ],
                        ),
                      ),
                    if (hasHwStats && hasRec)
                      VerticalDivider(
                          width: 24,
                          thickness: 1,
                          color: Colors.grey.withValues(alpha: 0.2)),
                    if (hasRec)
                      Expanded(
                        child: Builder(builder: (_) {
                          final useMonth = recMonthAvg != null;
                          final main = useMonth ? recMonthAvg : recTotalAvg;
                          final frac = main == null ? 0.0 : main / recMaxNow;
                          return _HwOverviewColumn(
                            icon: Icons.record_voice_over_rounded,
                            title: 'التسميع',
                            value: '${recitationAverageLabel(main)}/$recMaxNow',
                            caption: useMonth
                                ? 'متوسط هذا الشهر ($recMonthN)'
                                : 'المتوسط الإجمالي',
                            progress: frac.clamp(0.0, 1.0),
                            color: _rateColor(frac * 100),
                            lines: [
                              if (useMonth)
                                'الإجمالي ${recitationAverageLabel(recTotalAvg)}/$recMaxNow ($recTotalN مرة)'
                              else
                                '$recTotalN مرة',
                            ],
                          );
                        }),
                      ),
                  ]),
            ),
          ),

        // ═══ الفلتر ═══
        if (canFilter) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, children: [
            filterChip('الكل', _HwFilter.all, widget.accentColor),
            filterChip('الواجب', _HwFilter.homework, _hwAccent),
            filterChip('التسميع', _HwFilter.recitation, _recAccent),
          ]),
        ],
        const SizedBox(height: 16),

        if (sortedDays.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text('مفيش سجلات للفلتر ده',
                  style:
                      TextStyle(color: context.tokens.inkSoft, fontSize: 13)),
            ),
          ),

        // ═══ الشهور ═══
        ...byMonth.entries.map((entry) {
          final month = entry.key;
          final list = entry.value;
          final mHw = list.where((d) => days[d]!.hw != null).toList();
          final mDone = mHw
              .where((d) =>
                  normalizeHomeworkStatus(days[d]!.hw!.status) !=
                  HOMEWORK_NOT_DONE)
              .length;
          final mRecs = [
            for (final d in list)
              if (days[d]!.rec != null) days[d]!.rec! / days[d]!.recMax
          ];
          final mRecAvg = mRecs.isEmpty
              ? null
              : mRecs.reduce((a, b) => a + b) / mRecs.length * recMaxNow;

          Widget pill(String t, Color c) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(t,
                    style: TextStyle(
                        color: c, fontSize: 11, fontWeight: FontWeight.w800)),
              );

          return Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8, right: 2, left: 2),
                child: Row(children: [
                  Expanded(
                    child: Text(month,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 14.5)),
                  ),
                  if (mHw.isNotEmpty && _filter != _HwFilter.recitation)
                    pill('📖 $mDone/${mHw.length}', _hwAccent),
                  if (mRecAvg != null && _filter != _HwFilter.homework) ...[
                    const SizedBox(width: 6),
                    pill(
                        '🎤 ${recitationAverageLabel(double.parse(mRecAvg.toStringAsFixed(1)))}/$recMaxNow',
                        _recAccent),
                  ],
                ]),
              ),
              Container(
                decoration: cardDeco(),
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0)
                      Divider(
                          height: 1,
                          indent: 70,
                          endIndent: 12,
                          color: Colors.grey.withValues(alpha: 0.15)),
                    _HwDayRow(
                      day: list[i],
                      entry: days[list[i]]!,
                      showHomework:
                          w.showHomework && _filter != _HwFilter.recitation,
                      showRecitation:
                          w.showRecitation && _filter != _HwFilter.homework,
                    ),
                  ],
                ]),
              ),
            ]),
          );
        }),
      ],
    );
  }
}

/// عمود في كارت النظرة العامة: عنوان + رقم كبير + شريط + أسطر شرح.
class _HwOverviewColumn extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String caption;
  final double progress;
  final Color color;
  final List<String> lines;
  const _HwOverviewColumn({
    required this.icon,
    required this.title,
    required this.value,
    required this.caption,
    required this.progress,
    required this.color,
    required this.lines,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(title,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: context.tokens.inkSoft)),
        ]),
        const SizedBox(height: 8),
        Text(value,
            style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: color,
                height: 1.1)),
        const SizedBox(height: 2),
        Text(caption,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: context.tokens.inkSoft)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: color.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        const SizedBox(height: 8),
        for (final l in lines)
          Text(l,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: context.tokens.inkSoft)),
      ],
    );
  }
}

/// صف يوم: مربع التاريخ + خانتين ثابتتين (الواجب | التسميع) متحاذيتين.
class _HwDayRow extends StatelessWidget {
  final DateTime day;
  final _DayEntry entry;
  final bool showHomework;
  final bool showRecitation;
  const _HwDayRow({
    required this.day,
    required this.entry,
    required this.showHomework,
    required this.showRecitation,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final h = entry.hw;
    final norm = h == null ? null : normalizeHomeworkStatus(h.status);
    final hwColor = norm == HOMEWORK_DONE
        ? const Color(0xFF10B981)
        : norm == HOMEWORK_PARTIAL
            ? const Color(0xFFF59E0B)
            : const Color(0xFFEF4444);
    final dash = Text('—',
        style: TextStyle(color: context.tokens.inkSoft, fontSize: 14));

    Widget hwSlot() {
      if (h == null)
        return Align(alignment: AlignmentDirectional.centerStart, child: dash);
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: hwColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: hwColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(homeworkStatusLabel(h.status),
                style: TextStyle(
                    color: hwColor, fontSize: 12, fontWeight: FontWeight.w800)),
          ]),
        ),
      );
    }

    Widget recSlot() {
      final g = entry.rec;
      if (g == null) {
        return Align(alignment: AlignmentDirectional.centerStart, child: dash);
      }
      final c = _recColor(g, entry.recMax);
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          width: 78,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('🎤 $g/${entry.recMax}',
                style: TextStyle(
                    color: c, fontSize: 12, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (g / entry.recMax).clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: c.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation(c),
              ),
            ),
          ]),
        ),
      );
    }

    final dateBox = Container(
      width: 46,
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(DateFormat('d', 'ar').format(day),
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w900, height: 1.1)),
        Text(DateFormat('EEE', 'ar').format(day),
            style: TextStyle(fontSize: 10, color: context.tokens.inkSoft)),
      ]),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(children: [
        dateBox,
        const SizedBox(width: 12),
        if (showHomework) Expanded(flex: 5, child: hwSlot()),
        if (showHomework && showRecitation) const SizedBox(width: 8),
        if (showRecitation)
          showHomework
              ? SizedBox(width: 82, child: recSlot())
              : Expanded(child: recSlot()),
      ]),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniStat(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text(value,
          style: TextStyle(
              color: color, fontWeight: FontWeight.w900, fontSize: 18)),
      Text(label,
          style: TextStyle(color: context.tokens.inkSoft, fontSize: 11)),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Payments tab
// ─────────────────────────────────────────────────────────────────────────────
class _PaymentsTab extends StatelessWidget {
  final Student student;
  final Group? group;
  final List<Attendance> allAttendance;
  final List<Student>? siblingGroupMembers;
  final List<Payment> payments;
  final double totalPaid;
  final double accumulatedDebt;
  // الكامل بدون مهلة السماح (لإسقاط المديونية) + أيام المهلة (لتفاصيل المديونية).
  final double rawDebt;
  final int graceDays;
  final Color accentColor;

  const _PaymentsTab({
    required this.student,
    required this.group,
    required this.allAttendance,
    required this.siblingGroupMembers,
    required this.payments,
    required this.totalPaid,
    required this.accumulatedDebt,
    required this.rawDebt,
    required this.graceDays,
    required this.accentColor,
  });

  // spec 038 — نافذة تأكيد صريحة قبل إسقاط المديونية (FR-002/FR-003).
  Future<void> _confirmWriteOff(BuildContext context) async {
    final paymentController = Get.find<PaymentController>();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Obx(() {
        final busy = paymentController.writeOffBusy.value;
        return AlertDialog(
          title: const Text('إسقاط المديونية'),
          content: Text(
            'هيتم تسجيل إسقاط بمبلغ ${rawDebt.toStringAsFixed(0)} ج '
            'وتصفير مديونية الطالب بالكامل.\n\n'
            'الإجراء ده مش بيترجع فيه تلقائيًا — لو حصل غلط، الحل الوحيد '
            'هو حذف عملية "إسقاط مديونية" يدويًا من سجل المدفوعات.',
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final error = await paymentController.writeOffDebt(
                        student: student,
                        group: group,
                        allAttendance: allAttendance,
                        payments: payments,
                        siblingGroupMembers: siblingGroupMembers,
                      );
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (error != null) {
                        ToastHelper.error(error);
                      } else {
                        ToastHelper.success('تم إسقاط المديونية');
                      }
                    },
              style: FilledButton.styleFrom(
                  backgroundColor: context.tokens.danger),
              child: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('تأكيد'),
            ),
          ],
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sorted = List.of(payments)..sort((a, b) => b.date.compareTo(a.date));

    // تجميع بالشهر
    final Map<String, List<Payment>> byMonth = {};
    for (final p in sorted) {
      final label = DateFormat('MMMM yyyy', 'ar').format(p.date);
      (byMonth[label] ??= []).add(p);
    }
    final months = byMonth.keys.toList();

    final packageGroup =
        group != null && group!.isPackage && group!.packageStartDate != null;
    if (sorted.isEmpty &&
        accumulatedDebt <= 0 &&
        !packageGroup &&
        !studentHasBooklets(student.id!)) {
      return Center(
        child: SingleChildScrollView(
            child: EmptyState(
          icon: Icons.payments_rounded,
          title: 'لا توجد مدفوعات',
          subtitle: 'سيظهر هنا سجل المدفوعات عند الإضافة',
        )),
      );
    }

    // تواريخ الدفعات بتتحدّث تلقائيًا مع تغيير نظام الساعة عن طريق
    // ClockPaymentDateText (تفاعلية داخليًا) — مفيش داعي للفّ الشاشة كلها.
    return _buildList(context, isDark, months, byMonth);
  }

  /// تفاصيل المديونية المتراكمة: الشهور اللي لسه عليها متبقي (الدفعات بتغطي
  /// الأقدم الأول، نفس منطق كشف الحساب)، ومجموعها = المديونية المتراكمة.
  Widget _debtMonthsBreakdown(BuildContext context) {
    final t = context.tokens;
    final rows = StudentStatement.build(
      student: student,
      group: group,
      allAttendance: allAttendance,
      payments: payments,
      siblingGroupMembers: siblingGroupMembers,
      graceDays: graceDays,
    ).unpaidMonths;
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: t.danger.withValues(alpha: 0.25)),
          const SizedBox(height: 8),
          Text('تفاصيل المديونية',
              style: AppType.caption.copyWith(color: t.inkSoft)),
          const SizedBox(height: 4),
          for (final m in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(
                  child: Text(
                    'شهر ${DateFormat('MMMM yyyy', 'ar').format(m.month)}'
                    '${(m.paid + m.writtenOff) > 0.5 ? ' (باقي من ${FormatHelper.formatCurrency(m.due)})' : ''}',
                    style: AppType.body.copyWith(color: t.ink),
                  ),
                ),
                CurrencyText(m.remaining,
                    style: AppType.label.copyWith(color: t.danger)),
              ]),
            ),
        ],
      ),
    );
  }

  /// spec 060 — بطاقة تقدّم باقة الحصص: الباقة الجارية وعدد الباقات المحسوبة على الطالب.
  Widget _packageProgressCard(BuildContext context) {
    final t = context.tokens;
    final g = group!;
    final p = PricingHelper.packageProgress(g);
    final charged = PricingHelper.chargeablePackageDates(student, g).length;
    final state = PricingHelper.packagePayState(
        student: student, group: g, debt: accumulatedDebt);
    final paidAhead = state != null &&
        PricingHelper.packagePaidAhead(
          student: student,
          group: g,
          payments: payments,
          allAttendance: allAttendance,
          siblingGroupMembers: siblingGroupMembers,
        );
    final stateLabel = paidAhead
        ? 'مدفوعة مقدّمًا'
        : state == PackagePayState.paidUp
            ? 'مدفوع بالكامل'
            : state == PackagePayState.running
                ? 'باقة جارية'
                : (accumulatedDebt > 0
                ? 'مستحق عليه ${FormatHelper.formatCurrency(accumulatedDebt)}'
                : null);
    final stateColor = state == null ? t.danger : t.positive;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.line),
      ),
      child: Row(children: [
        Icon(Icons.inventory_2_rounded, color: t.inkSoft, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (stateLabel != null)
                Text(stateLabel,
                    style: AppType.label.copyWith(
                        color: state == PackagePayState.running && stateLabel == 'باقة جارية'
                            ? t.brand
                            : stateColor)),
              Text('الباقة الجارية', style: AppType.caption.copyWith(color: t.inkSoft)),
              Text('${p.inCurrent} من ${p.size} حصة',
                  style: AppType.label.copyWith(color: t.ink)),
            ],
          ),
        ),
        Text('باقات اتقفلت عليه: $charged',
            style: AppType.caption.copyWith(color: t.inkSoft)),
      ]),
    );
  }

  Widget _buildList(BuildContext context, bool isDark, List<String> months,
      Map<String, List<Payment>> byMonth) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // spec 060 — تقدّم باقة الحصص لمجموعة باقة.
        if (group != null && group!.isPackage && group!.packageStartDate != null) ...[
          _packageProgressCard(context),
          const SizedBox(height: 12),
        ],
        // مديونية متراكمة — بتظهر بس لو فيه فعلاً مبلغ متأخر (مجموع
        // "المستحق - المدفوع" لكل شهر من انضمام الطالب لحد دلوقتي)
        if (accumulatedDebt > 0) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
                  context.tokens.danger.withValues(alpha: isDark ? 0.12 : 0.06),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: context.tokens.danger.withValues(alpha: 0.25)),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.tokens.danger.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.report_gmailerrorred_rounded,
                    color: Colors.red, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('مديونية متراكمة',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                      CurrencyText(accumulatedDebt,
                          style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Colors.red)),
                    ]),
              ),
            ]),
              // تفاصيل المديونية: كل شهر عليه متبقي وكام.
              _debtMonthsBreakdown(context),
            ]),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _confirmWriteOff(context),
              icon: const Icon(Icons.remove_circle_outline_rounded,
                  color: Colors.red, size: 18),
              label: const Text('إسقاط المديونية',
                  style: TextStyle(color: Colors.red)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        // spec 041 — الملازم (منفصلة تمامًا عن مديونية الاشتراك)
        StudentBookletsSection(studentId: student.id!),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => showStatementActions(
              context,
              student: student,
              group: group,
              allAttendance: allAttendance,
              payments: payments,
              siblingGroupMembers: siblingGroupMembers,
            ),
            icon: const Icon(Icons.description_rounded, size: 18),
            label: const Text('كشف حساب'),
          ),
        ),
        // إجمالي
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.tokens.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.tokens.line),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: context.tokens.positive.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.payments_rounded,
                  color: Colors.green, size: 22),
            ),
            const SizedBox(width: 14),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('إجمالي المدفوعات',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              CurrencyText(totalPaid,
                  style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.green)),
            ]),
            const Spacer(),
            Text('${payments.length} دفعة',
                style: TextStyle(color: context.tokens.inkSoft, fontSize: 12)),
          ]),
        ),

        const SizedBox(height: 16),

        // قائمة بالشهر
        ...months.map((month) {
          final list = byMonth[month]!;
          final mTotal = list.fold<double>(0, (s, p) => s + p.amount);
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, top: 4),
                  child: Row(children: [
                    Text(month,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 14)),
                    const Spacer(),
                    CurrencyText(mTotal,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Colors.green,
                            fontSize: 13)),
                  ]),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: context.tokens.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.tokens.line),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 0, indent: 56),
                    itemBuilder: (_, i) {
                      final p = list[i];
                      // spec 038 — سطر إسقاط مديونية له شكل مميز (أيقونة/لون
                      // مختلفين) عشان يتفرق فورًا عن دفعة نقدية فعلية.
                      final isWriteOff = p.isWriteOff;
                      final rowColor = isWriteOff
                          ? context.tokens.caution
                          : context.tokens.positive;
                      return ListTile(
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: rowColor.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                              isWriteOff
                                  ? Icons.remove_circle_outline_rounded
                                  : Icons.check_rounded,
                              color: rowColor,
                              size: 18),
                        ),
                        title: ClockPaymentDateText(p.date,
                            style: const TextStyle(fontSize: 13)),
                        subtitle: PaymentNote.readable(p.note,
                                    hideMonths: group?.isPackage == true) !=
                                null
                            ? Text(
                                PaymentNote.readable(p.note,
                                    hideMonths: group?.isPackage == true)!,
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isWriteOff
                                        ? FontWeight.w700
                                        : FontWeight.normal,
                                    color: isWriteOff
                                        ? context.tokens.caution
                                        : context.tokens.inkSoft))
                            : null,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          CurrencyText(p.amount,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: rowColor,
                                  fontSize: 14)),
                          if (!isWriteOff)
                            IconButton(
                              icon: const Icon(Icons.receipt_long_rounded,
                                  size: 20),
                              tooltip: 'إيصال',
                              constraints: const BoxConstraints(
                                  minWidth: 44, minHeight: 44),
                              onPressed: () => showReceiptActions(
                                context,
                                student: student,
                                group: group,
                                payment: p,
                                remaining: accumulatedDebt,
                              ),
                            ),
                        ]),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ]);
        }),
      ],
    );
  }
}
