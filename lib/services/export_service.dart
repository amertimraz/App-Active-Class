// lib/services/export_service.dart
// خدمة تصدير PDF لتقارير Active Class

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:excel/excel.dart' as xl;
import 'dart:io';
import 'dart:typed_data';

import 'package:active_class/models/student_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/homework_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/exam_model.dart';
import 'package:active_class/models/exam_submission_model.dart';
import 'package:active_class/config/constants.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/utils/debtors_report.dart';
import 'package:active_class/utils/recitation.dart';
import 'package:active_class/utils/recitation_session.dart';
import 'package:active_class/utils/performance.dart';
import 'package:active_class/utils/pdf_text.dart';
import 'package:active_class/utils/student_statement.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:get/get.dart';

// ═══════════════════════════════════════════════════════════════════════
//  ExportFormat — صيغة ملف التصدير (spec 023 — تصدير نتائج الامتحان)
// ═══════════════════════════════════════════════════════════════════════
enum ExportFormat { xlsx, pdf }

// ═══════════════════════════════════════════════════════════════════════
//  ExportResult
// ═══════════════════════════════════════════════════════════════════════
class ExportResult {
  final bool success;
  final String? path;
  final String? error;
  ExportResult.ok(this.path)
      : success = true,
        error = null;
  ExportResult.fail(this.error)
      : success = false,
        path = null;
}

// ═══════════════════════════════════════════════════════════════════════
//  ExportService
// ═══════════════════════════════════════════════════════════════════════
class ExportService {
  static final ExportService _i = ExportService._();
  factory ExportService() => _i;
  ExportService._();

  // ── الألوان الرئيسية ──────────────────────────────────────────────
  static const _primary = PdfColor.fromInt(0xFF1565C0);
  static const _accent = PdfColor.fromInt(0xFF42A5F5);
  static const _success = PdfColor.fromInt(0xFF2E7D32);
  static const _warning = PdfColor.fromInt(0xFFF57F17);
  static const _error = PdfColor.fromInt(0xFFC62828);
  static const _grey = PdfColor.fromInt(0xFF757575);
  static const _lightGrey = PdfColor.fromInt(0xFFF5F5F5);
  static const _white = PdfColors.white;

  pw.Font? _regular;
  pw.Font? _bold;

  Future<void> _loadFonts() async {
    if (_regular != null) return;
    final regData = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
    _regular = pw.Font.ttf(regData);
    _bold = pw.Font.ttf(boldData);
  }

  pw.TextStyle _style({
    double size = 11,
    bool bold = false,
    PdfColor color = PdfColors.black,
  }) =>
      pw.TextStyle(
        font: bold ? _bold : _regular,
        fontBold: _bold,
        fontSize: size,
        color: color,
      );

  // ─────────────────────────────────────────────────────────────────
  //  تقرير الدفعات الشهري
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportPaymentsPDF({
    required DateTime month,
    required List<Student> students,
    required List<Payment> payments,
    required List<Group> groups,
    required List<Attendance> attendance,
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();

      // إجمالي كل مدفوعات الطالب (بغض النظر عن تاريخها) مقابل إجمالي
      // المستحق من شهر انضمامه لحد الشهر ده — نفس منطق المديونية المتراكمة
      // (PricingHelper) المستخدم في باقي التطبيق، عشان عمود "الحالة" هنا
      // ميقولش "لم يدفع" على طالب دافع مقدَّمًا شهر فات، أو "مكتمل" على
      // طالب لسه عليه شهر قديم.
      final paidMap = <int, double>{};
      for (final p in payments) {
        paidMap.update(p.studentId, (v) => v + p.amount,
            ifAbsent: () => p.amount);
      }
      // spec 038 — نسخة مفلترة تستبعد إسقاط المديونية، تُستخدم فقط
      // لحساب totalPaid (رقم مالي حقيقي) تحت — paidMap الأصلية تفضل
      // شاملة الإسقاط لأن عمود "الحالة" لكل طالب لازم يعكس إن مديونيته
      // اتصفّرت فعليًا (راجع research.md § تفصيل تقني مهم).
      final realPaidMap = <int, double>{};
      for (final p in payments.where((p) => p.isCollection)) {
        realPaidMap.update(p.studentId, (v) => v + p.amount,
            ifAbsent: () => p.amount);
      }
      final groupById = {for (final g in groups) g.id: g};

      // ترتيب: المجموعة ثم الاسم
      final sorted = List<Student>.from(students)
        ..sort((a, b) {
          final gc = a.groupId.compareTo(b.groupId);
          return gc != 0 ? gc : a.name.compareTo(b.name);
        });

      double totalExpected = 0;
      double totalPaid = 0;
      for (final s in sorted) {
        if (!s.isFullyExempt) {
          totalExpected += PricingHelper.totalDueThrough(
            student: s,
            group: groupById[s.groupId],
            month: month,
            allAttendance: attendance,
            siblingGroupMembers: students,
          );
          totalPaid += realPaidMap[s.id] ?? 0;
        }
      }

      final monthLabel = DateFormat('MMMM yyyy', 'ar').format(month);

      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _pageHeader('تقرير الدفعات — $monthLabel'),
        footer: (ctx) => _pageFooter(ctx),
        build: (ctx) => [
          _summaryRow(totalExpected, totalPaid, sorted.length, monthLabel),
          pw.SizedBox(height: 16),
          _paymentsTable(sorted, paidMap, groupById, month, attendance),
        ],
      ));

      return _savePdf(doc, 'payments_${_fileMonth(month)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  تقرير مدفوعات اليوم (قائمة معاملات، مش تقرير شهري لكل الطلاب)
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportTodayPaymentsPDF({
    required DateTime date,
    required List<
            ({
              String studentName,
              String studentCode,
              String groupName,
              double amount,
              DateTime time,
            })>
        entries,
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();
      final dateLabel = DateFormat('EEEE، d MMMM yyyy', 'ar').format(date);
      final total = entries.fold<double>(0, (sum, e) => sum + e.amount);

      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _pageHeader('مدفوعات اليوم — $dateLabel'),
        footer: (ctx) => _pageFooter(ctx),
        build: (ctx) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: _lightGrey,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
              border: pw.Border.all(color: _accent, width: 0.5),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _statBox('عدد الدفعات', '${entries.length}', _primary),
                _statBox('الإجمالي', _fmt(total), _success),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _todayPaymentsTable(entries),
        ],
      ));

      return _savePdf(
          doc, 'today_payments_${DateFormat('yyyy_MM_dd').format(date)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  pw.Widget _todayPaymentsTable(
      List<
              ({
                String studentName,
                String studentCode,
                String groupName,
                double amount,
                DateTime time,
              })>
          entries) {
    const headers = ['#', 'الاسم', 'الكود', 'المجموعة', 'الوقت', 'المبلغ'];
    final colWidths = [
      pw.FixedColumnWidth(25),
      pw.FlexColumnWidth(3),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(2),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
    ];

    final rows = <List<pw.Widget>>[];
    rows.add(headers.map((h) => _th(h)).toList());

    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final isEven = i % 2 == 0;
      rows.add([
        _td('${i + 1}', isEven: isEven),
        _td(e.studentName, isEven: isEven, bold: true),
        _td(e.studentCode, isEven: isEven),
        _td(e.groupName, isEven: isEven),
        _td(DateFormat('HH:mm').format(e.time), isEven: isEven),
        _td(_fmt(e.amount), isEven: isEven, bold: true, color: _success),
      ]);
    }

    return pw.Table(
      columnWidths: {
        for (var i = 0; i < colWidths.length; i++) i: colWidths[i]
      },
      border: pw.TableBorder.all(color: _grey, width: 0.3),
      children: rows.map((r) => pw.TableRow(children: r)).toList(),
    );
  }

  // ─────────────────────────────────────────────────────────────────
  //  تقرير الحضور الشهري
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportAttendancePDF({
    required DateTime month,
    // spec 014 — لو != null: تقرير فترة [month, periodEnd] شاملاً الطرفين
    // (month هنا = تاريخ البداية الفعلي، مش أول الشهر).
    DateTime? periodEnd,
    required List<Student> students,
    required List<Attendance> attendance,
    required List<Group> groups,
    // الواجب في نفس التقرير (عمود + نسبة التزام) — لو سويتش الواجب شغّال.
    List<Homework> homework = const [],
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();

      final isRange = periodEnd != null;
      final start = isRange
          ? DateTime(month.year, month.month, month.day)
          : DateTime(month.year, month.month, 1);
      final end = isRange
          ? DateTime(periodEnd.year, periodEnd.month, periodEnd.day, 23, 59, 59)
          : DateTime(month.year, month.month + 1, 0, 23, 59, 59);

      final attHwMap = _homeworkReportEnabled()
          ? _hwMapOf(homework, start, end)
          : <int, Map<DateTime, String>>{};

      final rangeAtt = attendance
          .where((a) => !a.date.isBefore(start) && !a.date.isAfter(end))
          .toList();

      // Map: studentId → Map<تاريخ اليوم, Attendance> — السجل الكامل
      // (مش status بس) عشان عمود التفاعل (spec 040) يقدر يوصله.
      final attMap = <int, Map<DateTime, Attendance>>{};
      for (final a in rangeAtt) {
        final d = DateTime(a.date.year, a.date.month, a.date.day);
        attMap.putIfAbsent(a.studentId, () => {})[d] = a;
      }
      final groupById = {for (final g in groups) g.id: g};

      final sorted = List<Student>.from(students)
        ..sort((a, b) {
          final gc = a.groupId.compareTo(b.groupId);
          return gc != 0 ? gc : a.name.compareTo(b.name);
        });

      final label = isRange
          ? _periodLabel(start, periodEnd)
          : DateFormat('MMMM yyyy', 'ar').format(month);

      // ننشئ صفحات منفصلة لكل مجموعة لأن الجدول عريض
      final byGroup = <int, List<Student>>{};
      for (final s in sorted) {
        byGroup.putIfAbsent(s.groupId, () => []).add(s);
      }

      for (final entry in byGroup.entries) {
        final g = groupById[entry.key];
        final gLabel = g?.name ?? 'مجموعة ${entry.key}';
        final gStudents = entry.value;

        doc.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          textDirection: pw.TextDirection.rtl,
          margin: const pw.EdgeInsets.all(20),
          header: (_) => _pageHeader('تقرير الحضور — $gLabel — $label'),
          footer: (ctx) => _pageFooter(ctx),
          build: (ctx) => [
            _attendanceTable(gStudents, attMap, start, end, isRange,
                hwMap: attHwMap),
            pw.SizedBox(height: 12),
            _attendanceSummary(gStudents, attMap, hwMap: attHwMap),
          ],
        ));
      }

      return _savePdf(
          doc,
          isRange
              ? 'attendance_${_fileRange(start, periodEnd)}'
              : 'attendance_${_fileMonth(month)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  تقرير الواجب الشهري
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportHomeworkPDF({
    required DateTime month,
    // spec 014 — لو != null: تقرير فترة [month, periodEnd] شاملاً الطرفين.
    DateTime? periodEnd,
    required List<Student> students,
    required List<Homework> homework,
    required List<Group> groups,
    // درجات التسميع على سجلات الحضور (عمود تسميع + متوسط) — لو السويتش شغّال.
    List<Attendance> attendance = const [],
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();

      final isRange = periodEnd != null;
      final start = isRange
          ? DateTime(month.year, month.month, month.day)
          : DateTime(month.year, month.month, 1);
      final end = isRange
          ? DateTime(periodEnd.year, periodEnd.month, periodEnd.day, 23, 59, 59)
          : DateTime(month.year, month.month + 1, 0, 23, 59, 59);

      final recRecords = _recitationReportEnabled()
          ? attendance
              .where((a) =>
                  !a.date.isBefore(start) &&
                  !a.date.isAfter(end) &&
                  recitationGradeOf(a) != null)
              .toList()
          : <Attendance>[];
      final recByStudent = <int, List<Attendance>>{};
      for (final a in recRecords) {
        recByStudent.putIfAbsent(a.studentId, () => []).add(a);
      }

      final rangeHw = homework
          .where((h) => !h.date.isBefore(start) && !h.date.isAfter(end))
          .toList();

      final hwMap = <int, Map<DateTime, String>>{};
      for (final h in rangeHw) {
        final d = DateTime(h.date.year, h.date.month, h.date.day);
        hwMap.putIfAbsent(h.studentId, () => {})[d] = h.status;
      }
      final groupById = {for (final g in groups) g.id: g};

      final sorted = List<Student>.from(students)
        ..sort((a, b) {
          final gc = a.groupId.compareTo(b.groupId);
          return gc != 0 ? gc : a.name.compareTo(b.name);
        });

      final label = isRange
          ? _periodLabel(start, periodEnd)
          : DateFormat('MMMM yyyy', 'ar').format(month);

      final byGroup = <int, List<Student>>{};
      for (final s in sorted) {
        byGroup.putIfAbsent(s.groupId, () => []).add(s);
      }

      for (final entry in byGroup.entries) {
        final g = groupById[entry.key];
        final gLabel = g?.name ?? 'مجموعة ${entry.key}';
        final gStudents = entry.value;

        doc.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          textDirection: pw.TextDirection.rtl,
          margin: const pw.EdgeInsets.all(20),
          header: (_) => _pageHeader('تقرير الواجب — $gLabel — $label'),
          footer: (ctx) => _pageFooter(ctx),
          build: (ctx) => [
            _homeworkTable(gStudents, hwMap, start, end, isRange,
                recByStudent: recByStudent),
            pw.SizedBox(height: 12),
            _homeworkSummary(gStudents, hwMap, recByStudent: recByStudent),
          ],
        ));
      }

      return _savePdf(
          doc,
          isRange
              ? 'homework_${_fileRange(start, periodEnd)}'
              : 'homework_${_fileMonth(month)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  spec 050 — تقرير مستوى الطالب (صفحة A4 واحدة، بلا بيانات مالية)
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportStudentPerformancePDF(
    StudentPerformance p, {
    String teacherName = '',
    String teacherSpecialization = '',
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();
      final monthLabel = DateFormat('MMMM yyyy', 'ar').format(p.month);

      PdfColor trendColor(PerfTrend t) {
        switch (t) {
          case PerfTrend.up:
            return _success;
          case PerfTrend.down:
            return _error;
          default:
            return _grey;
        }
      }

      String pct(double? v) => v == null
          ? '—'
          : (v == v.roundToDouble()
              ? '${v.toInt()}%'
              : '${v.toStringAsFixed(1)}%');

      String trendText(PerfIndicator i) {
        if (i.trend == PerfTrend.none || i.delta == null) return '—';
        final d = i.delta!;
        final r = d.abs() == d.abs().roundToDouble()
            ? d.abs().toInt().toString()
            : d.abs().toStringAsFixed(1);
        return '${trendWord(i.trend)} (${d >= 0 ? '+' : '-'}$r)';
      }

      final rows = <pw.TableRow>[
        pw.TableRow(children: [
          _th('المؤشر'),
          _th('نسبة الشهر'),
          _th('الشهر السابق'),
          _th('الاتجاه'),
          _th('التقييم'),
          _th('عدد العينات'),
        ]),
      ];
      for (var i = 0; i < p.indicators.length; i++) {
        final ind = p.indicators[i];
        final even = i % 2 == 0;
        rows.add(pw.TableRow(children: [
          _td(ind.kind.label, isEven: even, bold: true),
          _td(pct(ind.current), isEven: even, bold: true),
          _td(pct(ind.previous), isEven: even),
          _td(trendText(ind), isEven: even, color: trendColor(ind.trend)),
          _td(ind.level.isEmpty ? '—' : ind.level, isEven: even),
          _td(
              ind.current == null
                  ? '—'
                  : ind.kind.samplesLabel(ind.currentSamples),
              isEven: even,
              size: 9),
        ]));
      }

      final histRows = <pw.TableRow>[
        pw.TableRow(children: [
          _th('الشهر'),
          for (final ind in p.indicators) _th(ind.kind.label),
        ]),
      ];
      for (var m = 0; m < p.months.length; m++) {
        final even = m % 2 == 0;
        histRows.add(pw.TableRow(children: [
          _td(DateFormat('MMMM yyyy', 'ar').format(p.months[m]),
              isEven: even, bold: true, size: 9),
          for (final ind in p.indicators)
            _td(pct(ind.series[m]), isEven: even, size: 9),
        ]));
      }

      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _pageHeader('تقرير مستوى الطالب — $monthLabel'),
            pw.SizedBox(height: 12),
            pw.Text(fixArabicForPdf('الطالب: ${p.name}'),
                style: _style(size: 15, bold: true)),
            pw.SizedBox(height: 2),
            pw.Text(fixArabicForPdf('المجموعة: ${p.groupName}'),
                style: _style(size: 11, color: _grey)),
            pw.SizedBox(height: 14),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              children: rows,
            ),
            pw.SizedBox(height: 18),
            pw.Text('اتجاه آخر ${p.months.length} شهور',
                style: _style(size: 12, bold: true, color: _primary)),
            pw.SizedBox(height: 6),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              children: histRows,
            ),
            pw.Spacer(),
            if (teacherName.trim().isNotEmpty ||
                teacherSpecialization.trim().isNotEmpty) ...[
              pw.Text(
                  fixArabicForPdf(
                      'المعلم: ${teacherName.trim().isEmpty ? '-' : teacherName.trim()}'
                      '    التخصص: ${teacherSpecialization.trim().isEmpty ? '-' : teacherSpecialization.trim()}'),
                  style: _style(size: 10)),
              pw.SizedBox(height: 4),
            ],
            pw.Text(
                'تم الإنشاء: ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())} — Active Class',
                style: _style(size: 9, color: _grey)),
          ],
        ),
      ));

      return _savePdf(doc,
          'performance_${p.studentId}_${DateFormat('yyyyMM').format(p.month)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  تقرير ملخص المجموعات
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportGroupsSummaryPDF({
    required DateTime month,
    required List<Student> students,
    required List<Payment> payments,
    required List<Attendance> attendance,
    required List<Group> groups,
    // الواجب (نسبة التزام لكل مجموعة) — لو سويتش الواجب شغّال.
    List<Homework> homework = const [],
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();

      final monthHw = _homeworkReportEnabled()
          ? homework
              .where((h) =>
                  h.date.year == month.year && h.date.month == month.month)
              .toList()
          : <Homework>[];
      final monthAtt = attendance
          .where(
              (a) => a.date.year == month.year && a.date.month == month.month)
          .toList();

      // إجمالي كل مدفوعات الطالب لحد الآن، لا مدفوعات الشهر ده بس — نفس
      // منطق المديونية المتراكمة في باقي التطبيق.
      final paidMap = <int, double>{};
      for (final p in payments) {
        paidMap.update(p.studentId, (v) => v + p.amount,
            ifAbsent: () => p.amount);
      }
      final presentMap = <int, int>{};
      for (final a in monthAtt) {
        if (attendanceCountsAsPresent(a.status)) {
          presentMap.update(a.studentId, (v) => v + 1, ifAbsent: () => 1);
        }
      }

      final monthLabel = DateFormat('MMMM yyyy', 'ar').format(month);

      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _pageHeader('ملخص المجموعات — $monthLabel'),
        footer: (ctx) => _pageFooter(ctx),
        build: (ctx) => [
          _groupsSummaryTable(
              groups, students, paidMap, presentMap, month, attendance,
              monthHw: monthHw, monthRec: monthAtt),
        ],
      ));

      return _savePdf(doc, 'summary_${_fileMonth(month)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  قائمة الطلاب اللي عليهم مديونية (للطباعة) — بايتات PDF جاهزة
  //  للمعاينة/الطباعة (Printing.layoutPdf). مرتّبة بالمجموعة ثم الاسم.
  // ─────────────────────────────────────────────────────────────────
  Future<Uint8List> buildDebtorsPdf({
    required DateTime month,
    required List<DebtorRow> rows,
    String? groupLabel,
  }) async {
    await _loadFonts();
    final doc = pw.Document();
    final monthLabel = DateFormat('MMMM yyyy', 'ar').format(month);
    final printedAt = DateFormat('yyyy/MM/dd HH:mm').format(DateTime.now());
    final title = groupLabel == null
        ? 'الطلاب عليهم مديونية — حتى $monthLabel'
        : 'الطلاب عليهم مديونية — $groupLabel — حتى $monthLabel';
    final total = debtorsTotal(rows);

    final headers = [
      '#',
      'الاسم',
      'الكود',
      'المجموعة',
      'هاتف ولي الأمر',
      'المطلوب',
      'المتبقي'
    ];
    final tableRows = <pw.TableRow>[
      pw.TableRow(children: headers.map((h) => _th(h)).toList()),
      for (var i = 0; i < rows.length; i++)
        pw.TableRow(children: [
          _td('${i + 1}', isEven: i.isEven),
          _td(rows[i].name, isEven: i.isEven, bold: true),
          _td(rows[i].code, isEven: i.isEven),
          _td(rows[i].groupName, isEven: i.isEven),
          _td(rows[i].guardianPhone.isEmpty ? '—' : rows[i].guardianPhone,
              isEven: i.isEven),
          _td(_fmt(rows[i].due), isEven: i.isEven),
          _td(_fmt(rows[i].remaining), isEven: i.isEven, color: _error),
        ]),
    ];

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      header: (_) => _pageHeader(title),
      footer: (ctx) => _pageFooter(ctx),
      build: (ctx) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: _lightGrey,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            border: pw.Border.all(color: _accent, width: 0.5),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              _statBox('عدد الطلاب', '${rows.length}', _primary),
              _statBox('إجمالي المتبقي', _fmt(total), _error),
              _statBox('تاريخ الطباعة', printedAt, _grey),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Table(
          columnWidths: const {
            0: pw.FixedColumnWidth(25),
            1: pw.FlexColumnWidth(3),
            2: pw.FlexColumnWidth(1.5),
            3: pw.FlexColumnWidth(2),
            4: pw.FlexColumnWidth(2.2),
            5: pw.FlexColumnWidth(1.5),
            6: pw.FlexColumnWidth(1.5),
          },
          children: tableRows,
        ),
        pw.SizedBox(height: 10),
        pw.Align(
          alignment: pw.Alignment.centerLeft,
          child: pw.Text('الإجمالي: ${_fmt(total)}',
              style: _style(size: 12, bold: true, color: _error)),
        ),
      ],
    ));
    return doc.save();
  }

  // ─────────────────────────────────────────────────────────────────
  //  مشاركة ملف PDF
  // ─────────────────────────────────────────────────────────────────
  // ─────────────────────────────────────────────────────────────────
  //  تقرير التسميع لليوم (شاشة قائمة التسميع): صفحة لكل مجموعة
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportRecitationPDF({
    required DateTime date,
    required List<RecitationReportGroup> groups,
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();
      final dateLabel = DateFormat('EEEE d MMMM yyyy', 'ar').format(date);

      for (final g in groups) {
        final avg = g.averageFraction;
        doc.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          textDirection: pw.TextDirection.rtl,
          margin: const pw.EdgeInsets.all(24),
          header: (_) => _pageHeader('تقرير التسميع — ${g.groupName} — $dateLabel'),
          footer: (ctx) => _pageFooter(ctx),
          build: (ctx) => [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
              children: [
                _statBox('الدرجة العظمى', '${g.max}', _primary),
                _statBox('سمّع', '${g.graded.length} / ${g.rows.length}', _success),
                _statBox(
                    'المتوسط',
                    avg == null ? '—' : (avg * g.max).toStringAsFixed(1),
                    _accent),
                _statBox('تراجع', '${g.lowCount}', _error),
                _statBox('نجوم', '${g.starCount}', _warning),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(4),
                1: const pw.FlexColumnWidth(2),
                2: const pw.FlexColumnWidth(2),
                3: const pw.FlexColumnWidth(2),
              },
              children: [
                pw.TableRow(children: [
                  _th('الطالب'),
                  _th('الحضور'),
                  _th('الدرجة'),
                  _th('التقييم'),
                ]),
                for (var i = 0; i < g.rows.length; i++)
                  _recitationPdfRow(g, g.rows[i], i.isEven),
              ],
            ),
          ],
        ));
      }

      return _savePdf(doc, 'recitation_${DateFormat('yyyyMMdd').format(date)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  pw.TableRow _recitationPdfRow(
      RecitationReportGroup g, RecitationReportRow r, bool even) {
    final lvl = recitationLevelOf(r.grade, g.max);
    final label = switch (lvl) {
      RecitationLevel.star => 'نجمة تميّز',
      RecitationLevel.low => 'تراجع مستوى',
      RecitationLevel.ok => 'جيد',
      RecitationLevel.none => '—',
    };
    final color = switch (lvl) {
      RecitationLevel.star => _warning,
      RecitationLevel.low => _error,
      RecitationLevel.ok => _success,
      RecitationLevel.none => _grey,
    };
    return pw.TableRow(children: [
      _td(r.studentName, isEven: even),
      _td(r.attendanceLabel, isEven: even),
      _td(r.grade == null ? '—' : '${r.grade} / ${g.max}',
          isEven: even, bold: r.grade != null),
      _td(label, isEven: even, color: color, bold: lvl != RecitationLevel.none),
    ]);
  }

  // ─────────────────────────────────────────────────────────────────
  //  كشف حساب طالب (مستحق / مدفوع / مُسقَط / متبقي بالشهور)
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportStudentStatementPDF({
    required Student student,
    required String groupName,
    required StudentStatement statement,
    String teacherName = '',
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();
      final s = statement;
      final bal = s.balance;
      String mLabel(DateTime d) => DateFormat('MMMM yyyy', 'ar').format(d);

      final rows = <pw.TableRow>[
        pw.TableRow(children: [
          _th('الشهر'),
          _th('المستحق'),
          _th('المدفوع'),
          _th('مُسقَط'),
          _th('المتبقي'),
        ]),
      ];
      for (var i = 0; i < s.months.length; i++) {
        final m = s.months[i];
        final even = i.isEven;
        rows.add(pw.TableRow(children: [
          _td(mLabel(m.month), isEven: even),
          _td(_fmt(m.due), isEven: even),
          _td(_fmt(m.paid), isEven: even, color: _success),
          _td(m.writtenOff > 0 ? _fmt(m.writtenOff) : '—', isEven: even),
          _td(m.remaining > 0.5 ? _fmt(m.remaining) : '—',
              isEven: even,
              bold: m.remaining > 0.5,
              color: m.remaining > 0.5 ? _error : null),
        ]));
      }

      final payRows = <pw.TableRow>[
        pw.TableRow(children: [_th('التاريخ'), _th('المبلغ'), _th('عن شهر')]),
      ];
      for (var i = 0; i < s.payments.length; i++) {
        final pm = s.payments[i];
        payRows.add(pw.TableRow(children: [
          _td(DateFormat('yyyy-MM-dd').format(pm.date), isEven: i.isEven),
          _td(_fmt(pm.amount), isEven: i.isEven, color: _success),
          _td(pm.months.isEmpty ? '—' : pm.months.map(mLabel).join('، '),
              isEven: i.isEven, size: 9),
        ]));
      }

      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _pageHeader('كشف حساب — ${student.name}'),
        footer: (ctx) => _pageFooter(ctx),
        build: (ctx) => [
          pw.Text(
              fixArabicForPdf(
                  '${student.code} • $groupName${teacherName.isEmpty ? '' : ' • $teacherName'}'),
              style: _style(size: 10, color: _grey)),
          pw.SizedBox(height: 10),
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: _lightGrey,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
              border: pw.Border.all(color: _accent, width: 0.5),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _statBox('المستحق', _fmt(s.totalDue), _grey),
                _statBox('المدفوع', _fmt(s.totalPaid), _success),
                if (s.totalWrittenOff > 0.5)
                  _statBox('مُسقَط', _fmt(s.totalWrittenOff), _warning),
                _statBox('المتبقي', _fmt(bal), bal > 0.5 ? _error : _success),
              ],
            ),
          ),
          if (s.advance > 0.5) ...[
            pw.SizedBox(height: 6),
            pw.Text(fixArabicForPdf('رصيد زيادة: ${_fmt(s.advance)}'),
                style: _style(size: 10, color: _success)),
          ],
          pw.SizedBox(height: 14),
          pw.Text(fixArabicForPdf('تفصيل الشهور'),
              style: _style(size: 12, bold: true, color: _primary)),
          pw.SizedBox(height: 4),
          if (s.months.isEmpty)
            pw.Text(fixArabicForPdf('لا توجد مستحقات'),
                style: _style(size: 10, color: _grey))
          else
            pw.Table(
              border: pw.TableBorder.all(color: _grey, width: 0.3),
              children: rows,
            ),
          pw.SizedBox(height: 14),
          pw.Text(fixArabicForPdf('الدفعات'),
              style: _style(size: 12, bold: true, color: _primary)),
          pw.SizedBox(height: 4),
          if (s.payments.isEmpty)
            pw.Text(fixArabicForPdf('لا توجد دفعات'),
                style: _style(size: 10, color: _grey))
          else
            pw.Table(
              columnWidths: const {
                0: pw.FlexColumnWidth(1.5),
                1: pw.FlexColumnWidth(1.5),
                2: pw.FlexColumnWidth(3),
              },
              border: pw.TableBorder.all(color: _grey, width: 0.3),
              children: payRows,
            ),
        ],
      ));

      return _savePdf(doc, 'statement_${_sanitizeFileName(student.code)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  إيصال دفع واحد (A5)
  // ─────────────────────────────────────────────────────────────────
  Future<ExportResult> exportPaymentReceiptPDF({
    required Student student,
    required String groupName,
    required double amount,
    required DateTime date,
    required List<DateTime> months,
    double? remaining,
    String teacherName = '',
    String teacherSpecialization = '',
  }) async {
    try {
      await _loadFonts();
      final doc = pw.Document();
      String mLabel(DateTime d) => DateFormat('MMMM yyyy', 'ar').format(d);
      pw.Widget line(String k, String v, {PdfColor? color, bool bold = false}) =>
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(fixArabicForPdf(k),
                    style: _style(size: 11, color: _grey)),
                pw.Flexible(
                  child: pw.Text(fixArabicForPdf(v),
                      style: _style(
                          size: 12,
                          bold: bold,
                          color: color ?? PdfColors.black),
                      textAlign: pw.TextAlign.left),
                ),
              ],
            ),
          );

      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a5,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _pageHeader('إيصال دفع'),
            pw.SizedBox(height: 14),
            if (teacherName.isNotEmpty)
              pw.Text(
                  fixArabicForPdf(
                      '$teacherName${teacherSpecialization.isEmpty ? '' : ' — $teacherSpecialization'}'),
                  style: _style(size: 11, bold: true)),
            pw.SizedBox(height: 10),
            line('الطالب', '${student.name} (${student.code})'),
            if (groupName.trim().isNotEmpty) line('المجموعة', groupName),
            pw.Divider(color: _grey, thickness: 0.4),
            line('المبلغ المدفوع', _fmt(amount), color: _success, bold: true),
            if (months.isNotEmpty) line('عن', months.map(mLabel).join('، ')),
            line('التاريخ', DateFormat('yyyy-MM-dd').format(date)),
            if (remaining != null)
              line('المتبقي', remaining > 0.5 ? _fmt(remaining) : 'لا يوجد',
                  color: remaining > 0.5 ? _error : _success, bold: true),
            pw.Spacer(),
            pw.Center(
                child: pw.Text(fixArabicForPdf('شكرًا لكم'),
                    style: _style(size: 11, color: _grey))),
          ],
        ),
      ));

      return _savePdf(
          doc,
          'receipt_${_sanitizeFileName(student.code)}_'
          '${DateFormat('yyyyMMdd_HHmm').format(date)}');
    } catch (e) {
      return ExportResult.fail('فشل إنشاء PDF: $e');
    }
  }

  Future<void> sharePDF(String path) async {
    try {
      await Share.shareXFiles(
        [XFile(path)],
        text: 'تقرير Active Class — ${p.basename(path)}',
      );
    } catch (_) {}
  }

  // ══════════════════════════════════════════════════════════════════
  //  Private builders
  // ══════════════════════════════════════════════════════════════════

  pw.Widget _pageHeader(String title) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _primary, width: 2),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            child: pw.Text(fixArabicForPdf(title),
                style: _style(size: 14, bold: true, color: _primary),
                maxLines: 2),
          ),
          pw.SizedBox(width: 8),
          pw.Text('Active Class', style: _style(size: 10, color: _grey)),
        ],
      ),
    );
  }

  pw.Widget _pageFooter(pw.Context ctx) {
    final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: _grey, width: 0.5),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
              style: _style(size: 9, color: _grey)),
          pw.Text('تم التصدير: $now', style: _style(size: 9, color: _grey)),
        ],
      ),
    );
  }

  // ── ملخص الدفعات ─────────────────────────────────────────────────
  pw.Widget _summaryRow(double expected, double paid, int count, String month) {
    final remaining = (expected - paid).clamp(0.0, double.infinity);
    final rate = expected > 0 ? (paid / expected * 100) : 0.0;

    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: _lightGrey,
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
        border: pw.Border.all(color: _accent, width: 0.5),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
        children: [
          _statBox('إجمالي الطلاب', '$count طالب', _primary),
          _statBox('المتوقع', _fmt(expected), _grey),
          _statBox('المحصّل', _fmt(paid), _success),
          _statBox(
              'المتبقي', _fmt(remaining), remaining > 0 ? _error : _success),
          _statBox(
              'نسبة التحصيل',
              '${rate.toStringAsFixed(1)}%',
              rate >= 80
                  ? _success
                  : rate >= 50
                      ? _warning
                      : _error),
        ],
      ),
    );
  }

  pw.Widget _statBox(String label, String value, PdfColor color) {
    return pw.Column(children: [
      pw.Text(value, style: _style(size: 13, bold: true, color: color)),
      pw.SizedBox(height: 2),
      pw.Text(label, style: _style(size: 9, color: _grey)),
    ]);
  }

  // ── جدول الدفعات ─────────────────────────────────────────────────
  pw.Widget _paymentsTable(List<Student> students, Map<int, double> paidMap,
      Map<int?, Group> groupById, DateTime month, List<Attendance> attendance) {
    const headers = [
      '#',
      'الاسم',
      'الكود',
      'المجموعة',
      'المطلوب',
      'المدفوع',
      'المتبقي',
      'الحالة'
    ];
    final colWidths = [
      pw.FixedColumnWidth(25),
      pw.FlexColumnWidth(3),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(2),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
    ];

    final rows = <List<pw.Widget>>[];

    // Header
    rows.add(headers.map((h) => _th(h)).toList());

    // Rows
    for (var i = 0; i < students.length; i++) {
      final s = students[i];
      final group = groupById[s.groupId];
      final paid = paidMap[s.id] ?? 0;
      final due = PricingHelper.totalDueThrough(
        student: s,
        group: group,
        month: month,
        allAttendance: attendance,
        siblingGroupMembers: students,
      );
      final remaining = (due - paid).clamp(0.0, double.infinity);
      final isEven = i % 2 == 0;

      String status;
      PdfColor statusColor;
      if (s.isFullyExempt) {
        status = 'معفى';
        statusColor = _success;
      } else if (paid >= due && due > 0) {
        status = 'مكتمل';
        statusColor = _success;
      } else if (paid > 0) {
        status = 'جزئي';
        statusColor = _warning;
      } else {
        status = 'لم يدفع';
        statusColor = _error;
      }

      rows.add([
        _td('${i + 1}', isEven: isEven),
        _td(s.name, isEven: isEven, bold: true),
        _td(s.code, isEven: isEven),
        _td(group?.name ?? '—', isEven: isEven),
        _td(_fmt(due), isEven: isEven),
        _td(_fmt(paid), isEven: isEven),
        _td(_fmt(remaining),
            isEven: isEven, color: remaining > 0 ? _error : _success),
        _tdStatus(status, statusColor, isEven: isEven),
      ]);
    }

    return pw.Table(
      columnWidths: {
        for (var i = 0; i < colWidths.length; i++) i: colWidths[i]
      },
      children: rows.map((cells) => pw.TableRow(children: cells)).toList(),
    );
  }

  int _recitationMaxNow() =>
      currentRecitationMax(Get.isRegistered<SettingsController>()
          ? Get.find<SettingsController>().recitationMax.value
          : null);

  /// spec 048 — إعداد "درجة التسميع" (ظاهرة افتراضيًا) يتحكم في ظهورها
  /// في تقارير الحضور.
  bool _recitationReportEnabled() => Get.isRegistered<SettingsController>()
      ? Get.find<SettingsController>().showRecitation.value
      : true;

  /// سويتش "الواجب" يتحكم في ظهوره في تقارير الحضور والملخصات (تقرير الواجب
  /// نفسه بيفضل يتطبع).
  bool _homeworkReportEnabled() => Get.isRegistered<SettingsController>()
      ? Get.find<SettingsController>().showHomework.value
      : true;

  /// خريطة واجب (طالب → يوم → حالة) داخل [start, end].
  Map<int, Map<DateTime, String>> _hwMapOf(
      Iterable<Homework> hw, DateTime start, DateTime end) {
    final m = <int, Map<DateTime, String>>{};
    for (final h in hw) {
      if (h.date.isBefore(start) || h.date.isAfter(end)) continue;
      final d = DateTime(h.date.year, h.date.month, h.date.day);
      m.putIfAbsent(h.studentId, () => {})[d] = h.status;
    }
    return m;
  }

  /// (عمل، لم يعمل) — الناقص بيتحسب "عمل" زي تقرير الواجب.
  ({int done, int notDone}) _hwCounts(Map<DateTime, String>? m) {
    var done = 0, notDone = 0;
    for (final v in (m ?? const <DateTime, String>{}).values) {
      final n = normalizeHomeworkStatus(v);
      if (n == HOMEWORK_DONE || n == HOMEWORK_PARTIAL) {
        done++;
      } else if (n == HOMEWORK_NOT_DONE) {
        notDone++;
      }
    }
    return (done: done, notDone: notDone);
  }

  // ── جدول الحضور ──────────────────────────────────────────────────
  pw.Widget _attendanceTable(
      List<Student> students,
      Map<int, Map<DateTime, Attendance>> attMap,
      DateTime start,
      DateTime end,
      bool isRange,
      {Map<int, Map<DateTime, String>> hwMap = const {}}) {
    // أعمدة الأيام = التواريخ اللي فيها تسجيل حصص فعلي فقط (spec 013 US5).
    // في وضع الفترة (spec 014) الترويسة تعرض يوم/شهر عشان الفترة اللي
    // بتمتد على أكتر من شهر ما يحصلش فيها لبس.
    final dateSet = <DateTime>{};
    for (final m in attMap.values) {
      dateSet.addAll(m.keys);
    }
    final sortedDates = dateSet.toList()..sort();
    if (sortedDates.isEmpty) {
      final label = isRange
          ? 'الفترة ${_periodLabel(start, end)}'
          : DateFormat('MMMM yyyy', 'ar').format(start);
      return pw.Text('لا توجد حصص مسجّلة في $label',
          style: _style(size: 10, color: _grey));
    }
    final n = sortedDates.length;

    final colWidths = <int, pw.TableColumnWidth>{
      0: const pw.FlexColumnWidth(2.5), // الاسم
    };
    for (var i = 1; i <= n; i++) {
      colWidths[i] = const pw.FixedColumnWidth(18);
    }
    colWidths[n + 1] = const pw.FixedColumnWidth(30); // حضور
    colWidths[n + 2] = const pw.FixedColumnWidth(30); // غياب
    // spec 048 — عمود متوسط التسميع (بس لو مفعّل وفيه درجات في الجدول ده)
    final hasRecitation = _recitationReportEnabled() &&
        students.any((s) => recitationCount((attMap[s.id] ?? {}).values) > 0);
    // عمود الواجب (عمل/إجمالي) — بس لو فيه واجب مسجّل لأي طالب في الجدول ده.
    final hasHomework = hwMap.isNotEmpty &&
        students.any((s) => (hwMap[s.id] ?? const {}).isNotEmpty);
    var extraCol = n + 3;
    if (hasHomework) colWidths[extraCol++] = const pw.FixedColumnWidth(34);
    if (hasRecitation) colWidths[extraCol++] = const pw.FixedColumnWidth(34);

    final rows = <pw.TableRow>[];

    final headerCells = <pw.Widget>[_th('الاسم', size: 8)];
    for (final d in sortedDates) {
      final head = isRange ? '${d.day}/${d.month}' : '${d.day}';
      headerCells.add(_thSmall('$head\n${_weekdayShort(d.weekday)}'));
    }
    headerCells.add(_th('ح', size: 8));
    headerCells.add(_th('غ', size: 8));
    if (hasHomework) headerCells.add(_th('واجب', size: 7));
    if (hasRecitation) headerCells.add(_th('تسميع', size: 7));
    rows.add(pw.TableRow(children: headerCells));

    for (var i = 0; i < students.length; i++) {
      final s = students[i];
      final sAtt = attMap[s.id] ?? {};
      final isEven = i % 2 == 0;
      int presentCount = 0;
      int absentCount = 0;

      final cells = <pw.Widget>[
        _td(s.name, isEven: isEven, bold: true, size: 8),
      ];
      for (final d in sortedDates) {
        final record = sAtt[d];
        final norm = normalizeAttendanceStatus(record?.status);
        if (norm == ATTENDANCE_LATE) {
          presentCount++; // "متأخر" حضور (spec 011)
          cells.add(_attCell(true, isEven,
              late: true, interaction: record?.interaction));
        } else if (norm == ATTENDANCE_PRESENT) {
          presentCount++;
          cells.add(_attCell(true, isEven, interaction: record?.interaction));
        } else if (norm == ATTENDANCE_ABSENT) {
          absentCount++;
          cells.add(_attCell(false, isEven));
        } else {
          cells.add(_attCell(null, isEven));
        }
      }
      cells.add(_td('$presentCount', isEven: isEven, color: _success, size: 9));
      cells.add(_td('$absentCount', isEven: isEven, color: _error, size: 9));
      if (hasHomework) {
        final c = _hwCounts(hwMap[s.id]);
        final t = c.done + c.notDone;
        cells.add(_td(t == 0 ? '—' : '${c.done}/$t',
            isEven: isEven,
            color: t == 0
                ? _grey
                : (c.done / t >= 0.75
                    ? _success
                    : c.done / t >= 0.5
                        ? _warning
                        : _error),
            size: 9));
      }
      if (hasRecitation) {
        cells.add(_td(
            recitationAverageLabel(
                recitationAverage(sAtt.values, scaleTo: _recitationMaxNow())),
            isEven: isEven,
            size: 9));
      }
      rows.add(pw.TableRow(children: cells));
    }

    return pw.Table(columnWidths: colWidths, children: rows);
  }

  pw.Widget _attendanceSummary(
      List<Student> students, Map<int, Map<DateTime, Attendance>> attMap,
      {Map<int, Map<DateTime, String>> hwMap = const {}}) {
    int totalPresent = 0;
    int totalAbsent = 0;
    int totalLate = 0;
    var hasAnyInteraction = false;
    for (final s in students) {
      final sAtt = attMap[s.id] ?? {};
      totalPresent +=
          sAtt.values.where((v) => attendanceCountsAsPresent(v.status)).length;
      totalLate += sAtt.values
          .where((v) => normalizeAttendanceStatus(v.status) == ATTENDANCE_LATE)
          .length;
      totalAbsent += sAtt.values
          .where(
              (v) => normalizeAttendanceStatus(v.status) == ATTENDANCE_ABSENT)
          .length;
      if (!hasAnyInteraction &&
          sAtt.values.any((v) => normalizeInteraction(v.interaction) != null)) {
        hasAnyInteraction = true;
      }
    }
    final total = totalPresent + totalAbsent;
    final rate = total > 0 ? (totalPresent / total * 100) : 0.0;
    // spec 048 — متوسط التسميع لكل المجموعة (لو مفعّل وفيه درجات)
    final recAvg = _recitationReportEnabled()
        ? recitationAverage(students.expand((s) => (attMap[s.id] ?? {}).values),
            scaleTo: _recitationMaxNow())
        : null;

    // التزام الواجب لكل المجموعة (لو فيه واجب مسجّل)
    var hwDone = 0, hwNot = 0;
    for (final s in students) {
      final c = _hwCounts(hwMap[s.id]);
      hwDone += c.done;
      hwNot += c.notDone;
    }
    final hwTotal = hwDone + hwNot;
    final hwRate = hwTotal > 0 ? hwDone / hwTotal * 100 : 0.0;

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _lightGrey,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              _statBox('إجمالي الحضور', '$totalPresent جلسة', _success),
              if (totalLate > 0)
                _statBox('منها متأخر', '$totalLate جلسة', _warning),
              _statBox('إجمالي الغياب', '$totalAbsent جلسة', _error),
              if (hwTotal > 0)
                _statBox(
                    'التزام الواجب',
                    '${hwRate.toStringAsFixed(0)}%',
                    hwRate >= 75
                        ? _success
                        : hwRate >= 50
                            ? _warning
                            : _error),
              if (recAvg != null)
                _statBox(
                    'متوسط التسميع',
                    '${recitationAverageLabel(recAvg)}/${_recitationMaxNow()}',
                    _success),
              _statBox(
                  'نسبة الحضور',
                  '${rate.toStringAsFixed(1)}%',
                  rate >= 80
                      ? _success
                      : rate >= 60
                          ? _warning
                          : _error),
            ],
          ),
        ),
        // spec 040 — مفتاح ألوان التفاعل، يظهر بس لو فيه أي تفاعل مسجَّل
        // في نطاق التقرير ده (تفادي إرباك تقرير مفيهوش أي تفاعل خالص).
        if (hasAnyInteraction) ...[
          pw.SizedBox(height: 6),
          pw.Text(
            'لون النقطة يدل على التفاعل: بنفسجي = نشيط، أزرق = عادي، رمادي = غير متفاعل',
            style: _style(size: 8, color: _grey),
          ),
        ],
      ],
    );
  }

  // ── جدول الواجب ──────────────────────────────────────────────────
  pw.Widget _homeworkTable(
      List<Student> students,
      Map<int, Map<DateTime, String>> hwMap,
      DateTime start,
      DateTime end,
      bool isRange,
      {Map<int, List<Attendance>> recByStudent = const {}}) {
    // أعمدة الأيام = تواريخ التسجيل الفعلي فقط (spec 013 US5)؛ ترويسة
    // يوم/شهر في وضع الفترة (spec 014).
    final dateSet = <DateTime>{};
    for (final m in hwMap.values) {
      dateSet.addAll(m.keys);
    }
    final sortedDates = dateSet.toList()..sort();
    if (sortedDates.isEmpty) {
      final label = isRange
          ? 'الفترة ${_periodLabel(start, end)}'
          : DateFormat('MMMM yyyy', 'ar').format(start);
      return pw.Text('لا يوجد واجب مسجّل في $label',
          style: _style(size: 10, color: _grey));
    }
    final n = sortedDates.length;

    final colWidths = <int, pw.TableColumnWidth>{
      0: const pw.FlexColumnWidth(2.5),
    };
    for (var i = 1; i <= n; i++) {
      colWidths[i] = const pw.FixedColumnWidth(18);
    }
    colWidths[n + 1] = const pw.FixedColumnWidth(30);
    colWidths[n + 2] = const pw.FixedColumnWidth(30);
    // عمود متوسط التسميع (بس لو فيه درجات لأي طالب في الجدول ده)
    final hasRec =
        students.any((s) => (recByStudent[s.id] ?? const []).isNotEmpty);
    if (hasRec) colWidths[n + 3] = const pw.FixedColumnWidth(36);

    final rows = <pw.TableRow>[];

    final headerCells = <pw.Widget>[_th('الاسم', size: 8)];
    for (final d in sortedDates) {
      final head = isRange ? '${d.day}/${d.month}' : '${d.day}';
      headerCells.add(_thSmall('$head\n${_weekdayShort(d.weekday)}'));
    }
    headerCells.add(_th('عمل', size: 8));
    headerCells.add(_th('لم يعمل', size: 8));
    if (hasRec) headerCells.add(_th('تسميع', size: 7));
    rows.add(pw.TableRow(children: headerCells));

    for (var i = 0; i < students.length; i++) {
      final s = students[i];
      final sHw = hwMap[s.id] ?? {};
      final isEven = i % 2 == 0;
      int doneCount = 0;
      int notDoneCount = 0;

      final cells = <pw.Widget>[
        _td(s.name, isEven: isEven, bold: true, size: 8),
      ];
      for (final d in sortedDates) {
        // الناقص يُحتسب كـ"عمل" في تقرير الواجب PDF (محاولة تُحتسب).
        final status = normalizeHomeworkStatus(sHw[d]);
        if (status == HOMEWORK_DONE || status == HOMEWORK_PARTIAL) {
          doneCount++;
          cells.add(_attCell(true, isEven));
        } else if (status == HOMEWORK_NOT_DONE) {
          notDoneCount++;
          cells.add(_attCell(false, isEven));
        } else {
          cells.add(_attCell(null, isEven));
        }
      }
      cells.add(_td('$doneCount', isEven: isEven, color: _success, size: 9));
      cells.add(_td('$notDoneCount', isEven: isEven, color: _error, size: 9));
      if (hasRec) {
        cells.add(_td(
            recitationAverageLabel(recitationAverage(
                recByStudent[s.id] ?? const [],
                scaleTo: _recitationMaxNow())),
            isEven: isEven,
            size: 9));
      }
      rows.add(pw.TableRow(children: cells));
    }

    return pw.Table(columnWidths: colWidths, children: rows);
  }

  pw.Widget _homeworkSummary(
      List<Student> students, Map<int, Map<DateTime, String>> hwMap,
      {Map<int, List<Attendance>> recByStudent = const {}}) {
    int totalDone = 0;
    int totalNotDone = 0;
    for (final s in students) {
      final sHw = hwMap[s.id] ?? {};
      totalDone += sHw.values.where((v) {
        final n = normalizeHomeworkStatus(v);
        return n == HOMEWORK_DONE || n == HOMEWORK_PARTIAL;
      }).length;
      totalNotDone += sHw.values
          .where((v) => normalizeHomeworkStatus(v) == HOMEWORK_NOT_DONE)
          .length;
    }
    final total = totalDone + totalNotDone;
    final rate = total > 0 ? (totalDone / total * 100) : 0.0;
    final groupRec = recitationAverage(
        students.expand((s) => recByStudent[s.id] ?? const <Attendance>[]),
        scaleTo: _recitationMaxNow());

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: _lightGrey,
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
        children: [
          _statBox('إجمالي عمل الواجب', '$totalDone', _success),
          _statBox('إجمالي لم يعمل', '$totalNotDone', _error),
          if (groupRec != null)
            _statBox(
                'متوسط التسميع',
                '${recitationAverageLabel(groupRec)}/${_recitationMaxNow()}',
                _success),
          _statBox(
              'نسبة الالتزام',
              '${rate.toStringAsFixed(1)}%',
              rate >= 80
                  ? _success
                  : rate >= 60
                      ? _warning
                      : _error),
        ],
      ),
    );
  }

  // ── جدول ملخص المجموعات ──────────────────────────────────────────
  pw.Widget _groupsSummaryTable(
      List<Group> groups,
      List<Student> students,
      Map<int, double> paidMap,
      Map<int, int> presentMap,
      DateTime month,
      List<Attendance> allAttendance,
      {List<Homework> monthHw = const [],
      List<Attendance> monthRec = const []}) {
    final byGroup = <int, List<Student>>{};
    for (final s in students) {
      byGroup.putIfAbsent(s.groupId, () => []).add(s);
    }

    // أعمدة أكاديمية إضافية (بس لو فيه بيانات + السويتش شغّال).
    final showHw = monthHw.isNotEmpty;
    final recEnabled = _recitationReportEnabled() &&
        monthRec.any((a) => recitationGradeOf(a) != null);

    final headers = <String>[
      'المجموعة',
      'الطلاب',
      'معفيون',
      'المتوقع',
      'المحصّل',
      'نسبة التحصيل',
      'جلسات الحضور',
      if (showHw) 'التزام الواجب',
      if (recEnabled) 'متوسط التسميع',
    ];
    final colWidths = <pw.TableColumnWidth>[
      pw.FlexColumnWidth(2.5),
      pw.FixedColumnWidth(45),
      pw.FixedColumnWidth(45),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
      pw.FlexColumnWidth(1.5),
      if (showHw) pw.FlexColumnWidth(1.4),
      if (recEnabled) pw.FlexColumnWidth(1.4),
    ];

    final rows = <pw.TableRow>[];
    rows.add(pw.TableRow(children: headers.map((h) => _th(h)).toList()));

    double grandExpected = 0;
    double grandPaid = 0;
    int grandStudents = 0;

    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final gStudents = byGroup[g.id] ?? [];
      final exempt = gStudents.where((s) => s.isFullyExempt).length;
      final active = gStudents.where((s) => !s.isFullyExempt).toList();
      // بيستخدم PricingHelper بدل effectivePrice مباشرة عشان مجموعات
      // "بالحصة" تُحسَب بعدد الحصص المحضورة فعليًا الشهر ده.
      final expected = active.fold<double>(
          0,
          (s, st) =>
              s +
              PricingHelper.totalDueThrough(
                  student: st,
                  group: g,
                  month: month,
                  allAttendance: allAttendance,
                  siblingGroupMembers: students));
      final paid = active.fold<double>(0, (s, st) => s + (paidMap[st.id] ?? 0));
      final sessions =
          gStudents.fold<int>(0, (s, st) => s + (presentMap[st.id] ?? 0));
      final rate = expected > 0 ? paid / expected * 100 : 0.0;
      final isEven = i % 2 == 0;

      grandExpected += expected;
      grandPaid += paid;
      grandStudents += gStudents.length;

      // الواجب والتسميع للمجموعة دي في الشهر.
      final gIds = gStudents.map((s) => s.id).toSet();
      final gHw = monthHw.where((h) => gIds.contains(h.studentId));
      final gDone = gHw.where((h) {
        final n = normalizeHomeworkStatus(h.status);
        return n == HOMEWORK_DONE || n == HOMEWORK_PARTIAL;
      }).length;
      final gNot = gHw
          .where((h) => normalizeHomeworkStatus(h.status) == HOMEWORK_NOT_DONE)
          .length;
      final hwTotal = gDone + gNot;
      final hwRate = hwTotal > 0 ? gDone / hwTotal * 100 : null;
      final recAvg = recEnabled
          ? recitationAverage(monthRec.where((a) => gIds.contains(a.studentId)),
              scaleTo: _recitationMaxNow())
          : null;

      rows.add(pw.TableRow(children: [
        _td(g.name, isEven: isEven, bold: true),
        _td('${gStudents.length}', isEven: isEven),
        _td('$exempt', isEven: isEven, color: exempt > 0 ? _success : _grey),
        _td(_fmt(expected), isEven: isEven),
        _td(_fmt(paid), isEven: isEven),
        _tdStatus(
          '${rate.toStringAsFixed(0)}%',
          rate >= 80
              ? _success
              : rate >= 50
                  ? _warning
                  : _error,
          isEven: isEven,
        ),
        _td('$sessions', isEven: isEven),
        if (showHw)
          hwRate == null
              ? _td('—', isEven: isEven, color: _grey)
              : _tdStatus(
                  '${hwRate.toStringAsFixed(0)}%',
                  hwRate >= 75
                      ? _success
                      : hwRate >= 50
                          ? _warning
                          : _error,
                  isEven: isEven),
        if (recEnabled)
          _td(
              recAvg == null
                  ? '—'
                  : '${recitationAverageLabel(recAvg)}/${_recitationMaxNow()}',
              isEven: isEven,
              color: recAvg == null ? _grey : null),
      ]));
    }

    // Row الإجمالي
    final grandRate = grandExpected > 0 ? grandPaid / grandExpected * 100 : 0.0;
    rows.add(pw.TableRow(children: [
      _thTotal('الإجمالي'),
      _thTotal('$grandStudents'),
      _thTotal(''),
      _thTotal(_fmt(grandExpected)),
      _thTotal(_fmt(grandPaid)),
      _thTotal('${grandRate.toStringAsFixed(0)}%'),
      _thTotal(''),
      if (showHw) _thTotal(''),
      if (recEnabled) _thTotal(''),
    ]));

    return pw.Table(
      columnWidths: {
        for (var i = 0; i < colWidths.length; i++) i: colWidths[i]
      },
      children: rows,
    );
  }

  // ══════════════════════════════════════════════════════════════════
  //  Cell builders
  // ══════════════════════════════════════════════════════════════════

  pw.Widget _th(String text, {double size = 10}) => pw.Container(
        color: _primary,
        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        alignment: pw.Alignment.center,
        child: pw.Text(fixArabicForPdf(text),
            style: _style(size: size, bold: true, color: _white),
            textAlign: pw.TextAlign.center),
      );

  pw.Widget _thSmall(String text) => pw.Container(
        color: _primary,
        padding: const pw.EdgeInsets.all(2),
        alignment: pw.Alignment.center,
        child: pw.Text(fixArabicForPdf(text),
            style: _style(size: 6.5, bold: true, color: _white),
            textAlign: pw.TextAlign.center),
      );

  pw.Widget _thTotal(String text) => pw.Container(
        color: _accent,
        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        alignment: pw.Alignment.center,
        child: pw.Text(fixArabicForPdf(text),
            style: _style(size: 10, bold: true, color: _white),
            textAlign: pw.TextAlign.center),
      );

  pw.Widget _td(
    String text, {
    bool isEven = true,
    bool bold = false,
    PdfColor? color,
    double size = 10,
  }) =>
      pw.Container(
        color: isEven ? _white : _lightGrey,
        padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        alignment: pw.Alignment.center,
        child: pw.Text(fixArabicForPdf(text),
            style:
                _style(size: size, bold: bold, color: color ?? PdfColors.black),
            textAlign: pw.TextAlign.center),
      );

  pw.Widget _tdStatus(String text, PdfColor color, {bool isEven = true}) =>
      pw.Container(
        color: isEven ? _white : _lightGrey,
        padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
        alignment: pw.Alignment.center,
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 6),
          decoration: pw.BoxDecoration(
            color: PdfColor(color.red, color.green, color.blue, 0.15),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            border: pw.Border.all(color: color, width: 0.5),
          ),
          child: pw.Text(fixArabicForPdf(text),
              style: _style(size: 9, bold: true, color: color),
              textAlign: pw.TextAlign.center),
        ),
      );

  // نرسم علامة الحضور/الغياب كشكل هندسي بدل رموز يونيكود (✓/●) — دي
  // مش مضمونة موجودة في خط Cairo المرفق، وبتطلع مربعات فاضية في الـPDF.
  // spec 040 — [interaction] لو مسجَّل (يوم حاضر/متأخر بس) بيغيّر لون
  // النقطة لواحد من 3 ألوان مميّزة للتفاعل بدل لون الحضور العادي.
  // **ملاحظة تصحيح تنفيذ**: الخطة الأصلية كانت عرض الإيموجي نفسه، لكن
  // الخط المحمَّل في التصدير (Cairo TTF فقط) ومكتبة pdf عمومًا لا يدعمان
  // رسم إيموجي ملوّن — النص كان هيظهر فارغ/رمز مفقود. الحل البديل: نقطة
  // ملوّنة بلون مخصَّص لكل مستوى تفاعل (تفرّق بصريًا زي الحضور بالظبط).
  pw.Widget _attCell(bool? present, bool isEven,
      {bool late = false, String? interaction}) {
    final norm = normalizeInteraction(interaction);
    PdfColor? dotColor;
    if (norm != null) {
      switch (norm) {
        case STUDENT_INTERACTION_ACTIVE:
          dotColor = PdfColor.fromInt(0xFF7C3AED); // بنفسجي
        case STUDENT_INTERACTION_NEUTRAL:
          dotColor = PdfColor.fromInt(0xFF2563EB); // أزرق
        case STUDENT_INTERACTION_DISENGAGED:
          dotColor = PdfColor.fromInt(0xFF6B7280); // رمادي غامق
      }
    }
    return pw.Container(
      color: isEven ? _white : _lightGrey,
      alignment: pw.Alignment.center,
      padding: const pw.EdgeInsets.all(1),
      child: present == null
          ? pw.SizedBox()
          : pw.Container(
              width: 7,
              height: 7,
              decoration: pw.BoxDecoration(
                shape: pw.BoxShape.circle,
                color:
                    dotColor ?? (late ? _warning : (present ? _success : null)),
                border: (present || late)
                    ? null
                    : pw.Border.all(color: _error, width: 1),
              ),
            ),
    );
  }

  // ══════════════════════════════════════════════════════════════════
  //  Helpers
  // ══════════════════════════════════════════════════════════════════

  String _fmt(double v) => NumberFormat('#,##0', 'ar').format(v);

  String _fileMonth(DateTime m) =>
      '${m.year}_${m.month.toString().padLeft(2, '0')}';

  // spec 014 — تسمية/عنوان الفترة المخصصة
  String _fileRange(DateTime from, DateTime to) {
    String d(DateTime x) =>
        '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    return '${d(from)}_الى_${d(to)}';
  }

  String _periodLabel(DateTime from, DateTime to) {
    final f = DateFormat('d MMMM yyyy', 'ar');
    return 'من ${f.format(from)} إلى ${f.format(to)}';
  }

  String _weekdayShort(int wd) {
    const days = ['', 'ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];
    return days[wd];
  }

  Future<ExportResult> _savePdf(pw.Document doc, String name) async {
    final bytes = await doc.save();
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(dir.path, 'exports'));
    if (!folder.existsSync()) folder.createSync(recursive: true);
    final path = p.join(folder.path, '$name.pdf');
    await File(path).writeAsBytes(bytes);
    return ExportResult.ok(path);
  }

  // ══════════════════════════════════════════════════════════════════
  //  spec 023 — تصدير نتائج الامتحان (إلكتروني + ورقي)
  // ══════════════════════════════════════════════════════════════════

  String _sanitizeFileName(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

  // درجات الامتحان ممكن تكون كسور (7.5/10) — مش زي المبالغ.
  String _gradeFmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  String _pctStr(double? earned, double max) =>
      (earned == null || max <= 0) ? '' : '${(earned / max * 100).round()}%';

  /// قايمة الطلاب النشطين في ملف إكسل (الاسم، الكود، المجموعة، الأرقام، السعر…).
  /// الأرقام بتتحفظ كنص عشان الصفر اللي في الأول ما يضيعش.
  Future<ExportResult> exportStudentsXlsx({
    required List<Student> students,
    required List<Group> groups,
  }) async {
    try {
      final names = {for (final g in groups) g.id: g.name};
      final df = DateFormat('yyyy-MM-dd');
      String d(DateTime? v) => v == null ? '' : df.format(v);
      final sorted = [...students]..sort((a, b) {
          final g = (names[a.groupId] ?? '').compareTo(names[b.groupId] ?? '');
          return g != 0 ? g : a.name.compareTo(b.name);
        });
      final rows = <List<String>>[
        [
          'الاسم',
          'الكود',
          'المجموعة',
          'رقم ولي الأمر',
          'رقم الطالب',
          'السعر',
          'نسبة الإعفاء',
          'تاريخ الميلاد',
          'تاريخ التسجيل',
        ],
        for (final s in sorted)
          [
            s.name,
            s.code,
            names[s.groupId] ?? '',
            s.guardianPhone ?? '',
            s.studentPhone ?? '',
            _gradeFmt(s.price),
            s.exemptPercent > 0 ? '${_gradeFmt(s.exemptPercent)}%' : '',
            d(s.birthDate),
            d(s.createdAt),
          ],
      ];
      final stamp = DateFormat('yyyy-MM-dd').format(DateTime.now());
      // لو كل الطلاب من مجموعة واحدة، اسم الملف باسمها.
      final groupIds = sorted.map((s) => s.groupId).toSet();
      final groupName =
          groupIds.length == 1 ? (names[groupIds.first] ?? '') : '';
      final safeGroup = groupName
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')
          .trim();
      final base = safeGroup.isEmpty ? 'الطلاب' : safeGroup;
      return _saveXlsx(rows, '${base}_$stamp', sheetName: 'الطلاب');
    } catch (e) {
      return ExportResult.fail('تعذّر تصدير الطلاب: $e');
    }
  }

  Future<ExportResult> _saveXlsx(List<List<String>> rows, String name,
      {String sheetName = 'النتائج'}) async {
    final wb = xl.Excel.createExcel();
    final def = wb.getDefaultSheet()!;
    wb.rename(def, sheetName);
    final sheet = wb[sheetName];
    for (final r in rows) {
      sheet.appendRow(r.map((c) => xl.TextCellValue(c)).toList());
    }
    final bytes = wb.encode();
    if (bytes == null) return ExportResult.fail('تعذّر إنشاء ملف Excel');
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(dir.path, 'exports'));
    if (!folder.existsSync()) folder.createSync(recursive: true);
    final path = p.join(folder.path, '$name.xlsx');
    await File(path).writeAsBytes(bytes, flush: true);
    return ExportResult.ok(path);
  }

  Future<ExportResult> _resultsToFile({
    required String title,
    required String fileName,
    required List<String> header,
    required List<List<String>> dataRows,
    required List<String> footerRow,
    required ExportFormat format,
  }) async {
    if (format == ExportFormat.xlsx) {
      return _saveXlsx([
        [title],
        header,
        ...dataRows,
        if (footerRow.isNotEmpty) footerRow,
      ], fileName);
    }
    final font =
        pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
    final fontBold =
        pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      theme: pw.ThemeData.withFont(base: font, bold: fontBold),
      build: (ctx) => [
        pw.Text(fixArabicForPdf(title),
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: header,
          data: dataRows,
          headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
              color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: _primary),
          cellStyle: const pw.TextStyle(fontSize: 9),
          cellAlignment: pw.Alignment.centerRight,
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        ),
        if (footerRow.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          pw.Text(footerRow.join('   •   '),
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ],
      ],
    ));
    return _savePdf(doc, fileName);
  }

  /// نتائج امتحان ورقي — كل مجموعات الامتحان (أو مجموعة واحدة).
  Future<ExportResult> exportExamGradesSheet({
    required Exam exam,
    required List<Map<String, dynamic>> rows,
    required ExportFormat format,
    bool showGroupColumn = false,
  }) async {
    final max = exam.maxGrade;
    final header = <String>[
      'الطالب',
      'الكود',
      if (showGroupColumn) 'المجموعة',
      'الدرجة',
      'من',
      'النسبة',
      'الحالة',
    ];
    final data = <List<String>>[];
    var sum = 0.0;
    var entered = 0;
    for (final r in rows) {
      final absent = (r['is_absent'] as int? ?? 0) == 1;
      final grade = (r['grade'] as num?)?.toDouble();
      final status = absent ? 'غائب' : (grade == null ? 'لم يُدخل' : '');
      if (!absent && grade != null) {
        sum += grade;
        entered++;
      }
      data.add([
        (r['student_name'] as String?) ?? '',
        (r['student_code'] as String?) ?? '',
        if (showGroupColumn) (r['group_name'] as String?) ?? '',
        grade == null ? '' : _gradeFmt(grade),
        _gradeFmt(max),
        (absent || grade == null) ? '' : _pctStr(grade, max),
        status,
      ]);
    }
    final footer = entered > 0
        ? ['عدد المُدخل: $entered', 'المتوسط: ${_gradeFmt(sum / entered)}']
        : <String>[];
    final dateStr = DateFormat('yyyy-MM-dd').format(exam.date);
    return _resultsToFile(
      title: 'نتائج امتحان: ${exam.name} — $dateStr',
      fileName: 'نتائج_${_sanitizeFileName(exam.name)}_$dateStr',
      header: header,
      dataRows: data,
      footerRow: footer,
      format: format,
    );
  }

  /// spec 041 — كشف ملزمة/كتاب (جدول جاهز الصفوف من الشاشة).
  Future<ExportResult> exportBookletSheet({
    required String bookletName,
    required List<String> header,
    required List<List<String>> rows,
    required List<String> footer,
    required ExportFormat format,
  }) {
    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return _resultsToFile(
      title: 'كشف ملزمة: $bookletName — $dateStr',
      fileName: 'ملزمة_${_sanitizeFileName(bookletName)}_$dateStr',
      header: header,
      dataRows: rows,
      footerRow: footer,
      format: format,
    );
  }

  /// نتائج امتحان إلكتروني — كل طلاب مجموعات الامتحان.
  Future<ExportResult> exportOnlineExamResults({
    required Exam exam,
    required List<ExamSubmission> submissions,
    required List<Student> students,
    required ExportFormat format,
  }) async {
    final max = exam.maxGrade;
    final byStudent = {for (final s in submissions) s.studentId: s};
    final header = ['الطالب', 'الكود', 'الدرجة', 'من', 'النسبة', 'الحالة'];
    final data = <List<String>>[];
    var sum = 0.0;
    var approved = 0;
    var highest = 0.0;
    for (final st in students) {
      final sub = byStudent[st.id];
      final status = sub == null ? 'لم يسلّم' : sub.status.label;
      final earned = sub == null
          ? null
          : (sub.status == SubmissionStatus.voided
              ? null
              : (sub.finalGrade ?? sub.autoScore));
      if (sub?.status == SubmissionStatus.approved && earned != null) {
        sum += earned;
        approved++;
        if (earned > highest) highest = earned;
      }
      data.add([
        st.name,
        st.code,
        earned == null ? '' : _gradeFmt(earned),
        _gradeFmt(max),
        earned == null ? '' : _pctStr(earned, max),
        status,
      ]);
    }
    final footer = approved > 0
        ? [
            'معتمَد: $approved',
            'المتوسط: ${_gradeFmt(sum / approved)}',
            'الأعلى: ${_gradeFmt(highest)}',
          ]
        : <String>[];
    final dateStr = DateFormat('yyyy-MM-dd').format(exam.date);
    return _resultsToFile(
      title: 'نتائج امتحان إلكتروني: ${exam.name} — $dateStr',
      fileName: 'نتائج_${_sanitizeFileName(exam.name)}_$dateStr',
      header: header,
      dataRows: data,
      footerRow: footer,
      format: format,
    );
  }
}
