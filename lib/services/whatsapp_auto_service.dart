// lib/services/whatsapp_auto_service.dart
//
// spec 056 — الإرسال التلقائي لواتساب. التطبيق بيكتب "طلبات" في wa_outbox على
// Supabase بس؛ خدمة wa-worker على السيرفر هي اللي بتتحقق من الموافقة والحصة
// وبتبعت فعليًا. كل نداء هنا best-effort: أي فشل ما يعطّلش تسجيل الغياب.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:active_class/config/constants.dart';
import 'package:active_class/controllers/dashboard_controller.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:active_class/models/exam_grade_model.dart';
import 'package:active_class/models/exam_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/utils/billing_day.dart';
import 'package:active_class/utils/billing_period.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/services/auth_service.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/team_mode_service.dart';
import 'package:active_class/utils/whatsapp_auto_rules.dart';
import 'package:active_class/utils/support_contact.dart';

/// حالة موافقة ولي أمر طالب كما هي على السيرفر.
enum WaConsent { none, granted, stopped }

/// حالة الإرسال التلقائي لدرجات الامتحان بالنسبة لزر الشاشة (spec 061).
enum WaExamSendState { ready, autoOff, examTypeOff, locked, paused }

/// خطأ بسيط برسالة عربي تتعرض للمدرس.
/// حالة تفعيل الخدمة (قفل افتراضي: الأدمن هو اللي يفتحها).
class WaActivation {
  final bool activated;
  final bool paused;
  final DateTime? requestedAt;
  const WaActivation(
      {required this.activated, required this.paused, this.requestedAt});

  /// الإرسال فعليًا مسموح من ناحية الإدارة.
  bool get allowed => activated && !paused;
}

class WaAutoException implements Exception {
  final String message;
  const WaAutoException(this.message);
  @override
  String toString() => message;
}

class WhatsAppAutoService {
  WhatsAppAutoService._();
  static final WhatsAppAutoService instance = WhatsAppAutoService._();

  Future<SupabaseClient?> _client() async {
    try {
      final c = await AuthService().ensureClient();
      if (c == null) return null;
      var session = c.auth.currentSession;
      // توكن منتهي (التطبيق ساب فترة): نجدّده قبل النداء بدل ما الطلب يفشل.
      if (session != null && session.isExpired) {
        try {
          session = (await c.auth.refreshSession()).session;
        } catch (e) {
          debugPrint('wa refreshSession: $e');
        }
      }
      return c.auth.currentUser == null ? null : c;
    } catch (_) {
      return null;
    }
  }

  bool get _featureOn {
    if (!Get.isRegistered<SettingsController>()) return false;
    final s = Get.find<SettingsController>();
    return s.waAutoEnabled.value;
  }

  /// بيرفع حالة التفعيل والأنواع للسيرفر (الـ worker بيقرا من هناك).
  Future<bool> syncSettings() async {
    final c = await _client();
    if (c == null || !Get.isRegistered<SettingsController>()) return false;
    final s = Get.find<SettingsController>();
    try {
      await c.from('wa_teacher_settings').upsert({
        'owner_id': c.auth.currentUser!.id,
        'enabled': s.waAutoEnabled.value,
        'kinds': {
          'absence': s.waAutoAbsence.value,
          'late_payment': s.waAutoLate.value,
          'receipt': s.waAutoReceipt.value,
          'exam_result': s.waAutoExam.value,
        },
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'owner_id');
      return true;
    } catch (e) {
      debugPrint('wa syncSettings: $e');
      return false;
    }
  }

  /// حالة تفعيل الخدمة عند الإدارة: مفتوحة؟ موقوفة؟ ومتى اتطلب التفعيل.
  /// null لو مفيش اتصال/تسجيل دخول. مفيش صف = لسه ما اتفعّلتش.
  Future<WaActivation?> loadActivation() async {
    // المساعد: التفعيل والرصيد عند المدرس (صاحب الحساب) مش عنده.
    if (TeamModeService().isAssistant) return null;
    final c = await _client();
    if (c == null) return null;
    try {
      final row = await c
          .from('wa_teacher_settings')
          .select('admin_activated,paused_by_admin,activation_requested_at')
          .eq('owner_id', c.auth.currentUser!.id)
          .maybeSingle();
      final act = WaActivation(
        activated: row?['admin_activated'] == true,
        paused: row?['paused_by_admin'] == true,
        requestedAt: row?['activation_requested_at'] == null
            ? null
            : DateTime.tryParse('${row!['activation_requested_at']}'),
      );
      unawaited(_saveActivationCache(act));
      return act;
    } catch (e) {
      debugPrint('wa loadActivation: $e');
      return null;
    }
  }

  // آخر حالة معروفة (ok/locked/paused) عشان الشاشات تعرضها فورًا من غير وميض
  // لحد ما الرد من السيرفر يوصل، وتفضل صح لو مفيش نت.
  static const _kActCache = 'wa_activation_cache';

  Future<void> _saveActivationCache(WaActivation a) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          _kActCache, a.paused ? 'paused' : (a.activated ? 'ok' : 'locked'));
    } catch (_) {}
  }

  Future<WaActivation?> cachedActivation() async {
    try {
      final p = await SharedPreferences.getInstance();
      return switch (p.getString(_kActCache)) {
        'ok' => const WaActivation(activated: true, paused: false),
        'locked' => const WaActivation(activated: false, paused: false),
        'paused' => const WaActivation(activated: true, paused: true),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  /// بيسجّل إن المدرس طلب التفعيل (الأدمن يشوفه في اللوحة) ويفتح واتساب
  /// برسالة جاهزة على رقم الإدارة. بيرجع true لو اتفتح واتساب.
  Future<bool> requestActivation() async {
    if (TeamModeService().isAssistant) return false;
    final c = await _client();
    final s =
        Get.isRegistered<SettingsController>() ? Get.find<SettingsController>() : null;
    final user = c?.auth.currentUser;
    if (c != null && user != null) {
      try {
        await c.from('wa_teacher_settings').upsert({
          'owner_id': user.id,
          'activation_requested_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'owner_id');
      } catch (e) {
        debugPrint('wa requestActivation mark: $e');
      }
    }
    final account = (user?.phone?.isNotEmpty ?? false) ? user!.phone : user?.email;
    return openWaActivationRequest(
      teacherName: s?.teacherFullName.value,
      teacherPhone: s == null
          ? null
          : waTeacherPhoneText(s.teacherPhone.value, s.countryDial.value),
      account: account,
    );
  }

  /// يحط طلب تنبيه غياب. بيرجع true لو اتبعت الطلب للسيرفر.
  /// جهاز المالك بس (المساعد ما يبعتش — منع الازدواج في وضع الفريق).
  Future<bool> enqueueAbsence(int studentId, DateTime day,
      {bool auto = false}) async {
    try {
      if (!_featureOn) return false;
      final s = Get.find<SettingsController>();
      if (!s.waAutoAbsence.value) return false;
      if (TeamModeService().isAssistant) return false;
      final c = await _client();
      if (c == null) return false;

      final db = DatabaseService();
      final student =
          (await db.getAllStudents()).firstWhereOrNull((x) => x.id == studentId);
      if (student == null || student.isArchived) return false;
      final phone =
          waRecipientPhone(student.guardianPhone, s.countryDial.value);
      if (phone == null) return false;

      final groups = await db.getAllGroups();
      final group = groups.firstWhereOrNull((g) => g.id == student.groupId);
      final ownerId = c.auth.currentUser!.id;

      await c.from('wa_outbox').upsert({
        'owner_id': ownerId,
        'student_local_id': studentId,
        'student_name': student.name,
        'to_phone': phone,
        'kind': 'absence',
        'vars': waAbsenceVars(
          studentName: student.name,
          groupName: group?.name ?? '',
          day: day,
          teacherName: s.teacherFullName.value,
          teacherPhone:
              waTeacherPhoneText(s.teacherPhone.value, s.countryDial.value),
        ),
        'dedupe_key': waAbsenceDedupeKey(ownerId, studentId, day),
        // مهلة قبل الإرسال (يدوي 3 دقايق، تلقائي ساعة) — لحد ما المدرس يصلّح أي غلطة.
        'not_before': waAbsenceNotBefore(DateTime.now(), auto: auto),
      }, onConflict: 'dedupe_key', ignoreDuplicates: true);
      return true;
    } catch (e) {
      debugPrint('wa enqueueAbsence: $e');
      return false;
    }
  }

  /// يلغي طلب غياب لسه pending (لو الغياب اتحوّل لحضور/اتمسح قبل الإرسال).
  Future<void> cancelAbsence(int studentId, DateTime day) async {
    try {
      // الميزة مقفولة = مفيش طلبات أصلًا، ومفيش داعي نفتح اتصال.
      if (!_featureOn) return;
      final c = await _client();
      if (c == null) return;
      final ownerId = c.auth.currentUser!.id;
      await c
          .from('wa_outbox')
          .update({'status': 'blocked', 'fail_reason': 'cancelled'})
          .eq('dedupe_key', waAbsenceDedupeKey(ownerId, studentId, day))
          .eq('status', 'pending');
    } catch (e) {
      debugPrint('wa cancelAbsence: $e');
    }
  }

  /// موافقات المدرس: studentLocalId → الحالة.
  Future<Map<int, WaConsent>> loadConsents() async {
    final c = await _client();
    if (c == null) return {};
    final rows = await c.from('wa_consents').select('student_local_id,status');
    return {
      for (final r in rows)
        (r['student_local_id'] as int):
            r['status'] == 'stopped' ? WaConsent.stopped : WaConsent.granted,
    };
  }

  /// يسجّل موافقة لمجموعة طلاب (الغير صالح رقمهم بيتتخطّى). بيرجع عدد اللي اتسجّل.
  Future<int> grantConsent(List<({int studentId, String phone})> items,
      {String grantedBy = 'teacher'}) async {
    final c = await _client();
    if (c == null || items.isEmpty) return 0;
    final ownerId = c.auth.currentUser!.id;
    await c.from('wa_consents').upsert([
      for (final i in items)
        {
          'owner_id': ownerId,
          'student_local_id': i.studentId,
          'phone': i.phone,
          'status': 'granted',
          'granted_by': grantedBy,
        }
    ], onConflict: 'owner_id,student_local_id,phone', ignoreDuplicates: true);
    return items.length;
  }

  /// رصيد الرسايل (عام، مالوش علاقة بالشهور): المتبقي (مجاني + إضافي)، الحد المجاني،
  /// المستهلك، الرصيد الإضافي. لو مفيش أي صف لسه بنقرا الحد الفعلي (إعداد المدرس أو
  /// الافتراضي) عشان العرض يبقى صح من أول مرة.
  Future<({int remaining, int limit, int used, int extra})?> loadQuota() async {
    final c = await _client();
    if (c == null) {
      throw const WaAutoException(
          'الجهاز ده مش مسجّل دخول بحساب. ادخل من «الحساب والفريق» بنفس رقم الترخيص وبعدين اضغط إعادة المحاولة');
    }
    // الرصيد عام لكل مدرس (صف واحد في wa_balance) ومالوش علاقة بالشهور؛ wa_quota view فوقه.
    final row = await c
        .from('wa_quota')
        .select('free_limit,used,extra_balance')
        .order('month', ascending: false)
        .limit(1)
        .maybeSingle();
    int limit;
    var used = 0;
    var extra = 0;
    if (row != null) {
      limit = row['free_limit'] as int;
      used = row['used'] as int;
      extra = row['extra_balance'] as int;
    } else {
      final ov = await c
          .from('wa_teacher_settings')
          .select('free_limit_override')
          .eq('owner_id', c.auth.currentUser!.id)
          .maybeSingle();
      final def = await c
          .from('wa_config')
          .select('value')
          .eq('key', 'default_free_limit')
          .maybeSingle();
      limit = (ov?['free_limit_override'] as int?) ??
          int.tryParse('${def?['value']}') ??
          100;
    }
    return (
      remaining: (limit - used).clamp(0, limit) + extra,
      limit: limit,
      used: used,
      extra: extra,
    );
  }

  /// آخر الرسايل (للعرض فقط): النوع، اسم الطالب، الحالة، سبب الفشل، الوقت.
  Future<List<Map<String, dynamic>>> loadRecent({int limit = 20}) async {
    final c = await _client();
    if (c == null) return [];
    final rows = await c
        .from('wa_outbox')
        .select('kind,student_name,status,fail_reason,created_at')
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  // ───────────────── إيصال الدفعة ─────────────────
  /// يحط طلب «إيصال دفعة» بعد تسجيل تحصيل فعلي (مش إسقاط مديونية).
  /// المتبقي = المديونية المتراكمة لحد شهر التحصيل الحالي بعد الدفعة دي.
  Future<bool> enqueueReceipt(Payment p) async {
    try {
      if (!_featureOn) return false;
      final s = Get.find<SettingsController>();
      if (!s.waAutoReceipt.value || !p.isCollection || p.amount <= 0) {
        return false;
      }
      if (TeamModeService().isAssistant) return false;
      final c = await _client();
      if (c == null) return false;

      final db = DatabaseService();
      final students = await db.getAllStudents();
      final student = students.firstWhereOrNull((x) => x.id == p.studentId);
      if (student == null || student.isArchived) return false;
      final phone = waRecipientPhone(student.guardianPhone, s.countryDial.value);
      if (phone == null) return false;

      final groups = await db.getAllGroups();
      final group = groups.firstWhereOrNull((g) => g.id == student.groupId);
      final payments = (await db.getAllPayments())
          .where((x) => x.studentId == p.studentId)
          .toList();
      final attendance = (await db.getAllAttendance())
          .where((a) => a.studentId == p.studentId)
          .toList();
      final remaining = PricingHelper.accumulatedDebtThrough(
        student: student,
        group: group,
        allAttendance: attendance,
        payments: payments,
        month: defaultCollectionMonth(),
        siblingGroupMembers: students,
      );

      final ownerId = c.auth.currentUser!.id;
      await c.from('wa_outbox').upsert({
        'owner_id': ownerId,
        'student_local_id': p.studentId,
        'student_name': student.name,
        'to_phone': phone,
        'kind': 'receipt',
        'vars': waReceiptVars(
          amount: p.amount,
          studentName: student.name,
          monthLabel: DateFormat('MMMM yyyy', 'ar').format(p.date),
          remaining: remaining,
          teacherName: s.teacherFullName.value,
          teacherPhone:
              waTeacherPhoneText(s.teacherPhone.value, s.countryDial.value),
        ),
        'dedupe_key': waReceiptDedupeKey(ownerId, p.studentId, p.date, p.amount),
      }, onConflict: 'dedupe_key', ignoreDuplicates: true);
      return true;
    } catch (e) {
      debugPrint('wa enqueueReceipt: $e');
      return false;
    }
  }

  // ───────────────── تذكير تأخر الدفع (أسبوعي) ─────────────────
  Timer? _timer;

  /// يبدأ الفحص الدوري (كل 6 ساعات) — آمن لو اتنادى أكتر من مرة، ومابيعملش
  /// حاجة لو الميزة مقفولة (بيتنادى تاني لما المدرس يفعّلها).
  void start() {
    if (!_featureOn) return;
    _timer ??= Timer.periodic(
        const Duration(hours: 6), (_) => unawaited(enqueueLatePaymentsIfDue()));
    Future<void>.delayed(const Duration(seconds: 25),
        () => unawaited(enqueueLatePaymentsIfDue()));
  }

  /// مرة في اليوم بالكتير: يحط تذكير لكل طالب متأخر عن شهر التحصيل الحالي
  /// (نفس قايمة كارت «دفعات» في الرئيسية). منع التكرار بالأسبوع (ISO) فالطالب
  /// ما بيستلمش أكتر من تذكير في الأسبوع. جهاز المالك بس.
  Future<int> enqueueLatePaymentsIfDue({bool force = false}) async {
    try {
      if (!_featureOn) return 0;
      final s = Get.find<SettingsController>();
      if (!s.waAutoLate.value || TeamModeService().isAssistant) return 0;
      final db = DatabaseService();
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      if (!force &&
          await db.getSetting(SETTING_WA_AUTO_LATE_LAST_RUN) == today) {
        return 0;
      }
      final c = await _client();
      if (c == null) return 0; // مفيش اتصال/تسجيل دخول: نحاول تاني بعدين
      final ownerId = c.auth.currentUser!.id;

      final students =
          (await db.getAllStudents()).where((x) => !x.isArchived).toList();
      final groups = await db.getAllGroups();
      final payments = await db.getAllPayments();
      final attendance = await db.getAllAttendance();
      final paymentsByStudent = <int, List<Payment>>{};
      for (final p in payments) {
        paymentsByStudent.putIfAbsent(p.studentId, () => []).add(p);
      }
      final month = defaultCollectionMonth();
      final breakdown = computeMonthlyBreakdown(
        students: students,
        paymentsByStudent: paymentsByStudent,
        groupById: <int?, Group>{for (final g in groups) g.id: g},
        allAttendance: attendance,
        month: month,
        prevMonth: DateTime(month.year, month.month - 1, 1),
        // spec 059 — كل مجموعة بيوم نزولها الفعلي.
        monthLandedFor: PricingHelper.monthLandedPredicate(month),
      );

      final teacherPhone =
          waTeacherPhoneText(s.teacherPhone.value, s.countryDial.value);
      final rows = <Map<String, dynamic>>[];
      for (final e in breakdown.unpaidEntries) {
        final phone =
            waRecipientPhone(e.student.guardianPhone, s.countryDial.value);
        if (phone == null || e.student.id == null) continue;
        rows.add({
          'owner_id': ownerId,
          'student_local_id': e.student.id,
          'student_name': e.student.name,
          'to_phone': phone,
          'kind': 'late_payment',
          'vars': waLateVars(
            studentName: e.student.name,
            amount: e.amountDue,
            teacherName: s.teacherFullName.value,
            teacherPhone: teacherPhone,
          ),
          'dedupe_key': waLateDedupeKey(ownerId, e.student.id!, DateTime.now()),
        });
      }
      if (rows.isNotEmpty) {
        await c.from('wa_outbox').upsert(rows,
            onConflict: 'dedupe_key', ignoreDuplicates: true);
      }
      await db.setSetting(SETTING_WA_AUTO_LATE_LAST_RUN, today);
      return rows.length;
    } catch (e) {
      debugPrint('wa enqueueLatePayments: $e');
      return 0;
    }
  }

  // ───────────────── درجة الامتحان (spec 061) ─────────────────

  /// الزر بيظهر لصاحب الحساب دايمًا (المساعد لأ). الحالة دي بتحدد هل الضغطة
  /// تبعت فعلًا ولا تشرح للمدرس إيه الناقص عشان يفعّل الخدمة.
  bool get examSendVisible => !TeamModeService().isAssistant;

  Future<WaExamSendState> examSendState() async {
    if (!_featureOn) return WaExamSendState.autoOff;
    if (!Get.find<SettingsController>().waAutoExam.value) {
      return WaExamSendState.examTypeOff;
    }
    // حالة مجهولة (مفيش نت ولا كاش): نكمّل، والتجهيز هيقول لو مفيش اتصال.
    final a = await loadActivation() ?? await cachedActivation();
    if (a == null) return WaExamSendState.ready;
    if (a.paused) return WaExamSendState.paused;
    if (!a.activated) return WaExamSendState.locked;
    return WaExamSendState.ready;
  }

  /// يجهّز خطة إرسال درجات امتحان لقايمة درجات (من شاشة الرصد أو الإلكتروني).
  /// بيقرا الموافقات والطلبات السابقة من السيرفر. يرمي WaAutoException لو مفيش اتصال.
  Future<WaExamPlan> planExam(Exam exam, List<ExamGrade> grades) async {
    final c = await _client();
    if (c == null) {
      throw const WaAutoException(
          'مفيش اتصال أو تسجيل دخول. ما اتبعتش حاجة، حاول تاني');
    }
    final s = Get.find<SettingsController>();
    final ownerId = c.auth.currentUser!.id;
    final students = {
      for (final st in await DatabaseService().getAllStudents())
        if (st.id != null) st.id!: st
    };
    final consents = await loadConsents();
    final rows = await c
        .from('wa_outbox')
        .select('dedupe_key,status')
        .eq('kind', 'exam_result')
        .like('dedupe_key', '%|exam_result|${exam.id}|%');
    final priors = <WaExamPrior>[
      for (final r in rows)
        if (WaExamPrior.parse('${r['dedupe_key']}', '${r['status']}') != null)
          WaExamPrior.parse('${r['dedupe_key']}', '${r['status']}')!
    ];
    final cands = <WaExamCandidate>[];
    for (final g in grades) {
      final st = students[g.studentId];
      if (st == null || st.isArchived) continue;
      cands.add(WaExamCandidate(
        studentId: g.studentId,
        name: st.name,
        grade: g.grade,
        absent: g.isAbsent,
        phone: waRecipientPhone(st.guardianPhone, s.countryDial.value),
        consentGranted: consents[g.studentId] == WaConsent.granted,
        consentStopped: consents[g.studentId] == WaConsent.stopped,
      ));
    }
    return planExamGradeSends(
        ownerId: ownerId,
        examId: exam.id!,
        maxGrade: exam.maxGrade,
        candidates: cands,
        priors: priors);
  }

  /// ينفّذ الخطة بعد تأكيد المدرس. بيرجع عدد الرسايل اللي اتحطت.
  /// أي فشل بيرمي WaAutoException (مفيش «تم» كاذبة).
  Future<int> sendExamPlan(Exam exam, WaExamPlan plan) async {
    final c = await _client();
    if (c == null) {
      throw const WaAutoException(
          'مفيش اتصال أو تسجيل دخول. ما اتبعتش حاجة، حاول تاني');
    }
    final s = Get.find<SettingsController>();
    final ownerId = c.auth.currentUser!.id;
    final teacherPhone =
        waTeacherPhoneText(s.teacherPhone.value, s.countryDial.value);
    try {
      if (plan.cancelKeys.isNotEmpty) {
        await c
            .from('wa_outbox')
            .update({'status': 'blocked', 'fail_reason': 'cancelled'})
            .inFilter('dedupe_key', plan.cancelKeys)
            .eq('status', 'pending');
      }
      if (plan.sends.isEmpty) return 0;
      await c.from('wa_outbox').upsert([
        for (final x in plan.sends)
          {
            'owner_id': ownerId,
            'student_local_id': x.candidate.studentId,
            'student_name': x.candidate.name,
            'to_phone': x.candidate.phone,
            'kind': 'exam_result',
            'vars': waExamResultVars(
              studentName: x.candidate.name,
              examName: exam.name,
              grade: x.candidate.grade!,
              maxGrade: exam.maxGrade,
              teacherName: s.teacherFullName.value,
              teacherPhone: teacherPhone,
            ),
            'dedupe_key': x.dedupeKey,
          }
      ], onConflict: 'dedupe_key', ignoreDuplicates: true);
      return plan.sends.length;
    } catch (e) {
      debugPrint('wa sendExamPlan: $e');
      throw const WaAutoException('تعذّر الإرسال، ما اتبعتش حاجة. حاول تاني');
    }
  }

  /// درجة اتغيّرت/اتمسحت/بقت غياب: يلغي أي رسالة pending بدرجة تانية. best-effort.
  Future<void> cancelStaleExamGrade(int examId, int studentId,
      {double? newGrade}) async {
    try {
      if (!_featureOn || !Get.find<SettingsController>().waAutoExam.value) {
        return;
      }
      final c = await _client();
      if (c == null) return;
      final ownerId = c.auth.currentUser!.id;
      final rows = await c
          .from('wa_outbox')
          .select('dedupe_key')
          .eq('kind', 'exam_result')
          .eq('status', 'pending')
          .like('dedupe_key', '$ownerId|$studentId|exam_result|$examId|%');
      final stale = <String>[
        for (final r in rows)
          if (newGrade == null ||
              '${r['dedupe_key']}'.split('|')[4] != waGradeText(newGrade))
            '${r['dedupe_key']}'
      ];
      if (stale.isEmpty) return;
      await c
          .from('wa_outbox')
          .update({'status': 'blocked', 'fail_reason': 'cancelled'})
          .inFilter('dedupe_key', stale)
          .eq('status', 'pending');
    } catch (e) {
      debugPrint('wa cancelStaleExamGrade: $e');
    }
  }
}
