// lib/utils/whatsapp_auto_rules.dart
//
// spec 056 — قواعد صرفة للإرسال التلقائي (بلا I/O): مفتاح منع التكرار،
// رقم ولي الأمر بالصيغة الدولية، ومتغيرات قالب الغياب. الأسماء والمتغيرات
// لازم تطابق supabase/wa-worker/src/templates.js.
import 'package:intl/intl.dart';

import 'package:active_class/utils/phone_helper.dart';

/// مفتاح منع التكرار لطلب غياب: رسالة واحدة لكل (مدرس + طالب + يوم).
/// بيطابق unique(dedupe_key) في wa_outbox، فتسجيل الغياب أكتر من مرة
/// (أو من جهازين) ما يبعتش أكتر من رسالة.
String waAbsenceDedupeKey(String ownerId, int studentId, DateTime day) {
  final d = DateFormat('yyyy-MM-dd').format(day);
  return '$ownerId|$studentId|absence|$d';
}

/// مهلة قبل ما رسالة الغياب تتبعت فعلًا، عشان المدرس يصلّح غلطة تسجيل قبل ما ولي الأمر
/// يستلم «ابنك غايب». حادثة 2026-11-19: الغياب التلقائي سجّل 14 طالب غايبين وبعت لهم رسايل
/// في أقل من ثانيتين، والمدرس صلّحهم «حاضر» بعدها (الرسايل كانت اتبعتت بالفعل).
/// تلقائي (الغياب التلقائي بعد نهاية الحصة): ساعة. يدوي (ضغطة غياب): 3 دقايق.
const Duration kWaAbsenceDelayAuto = Duration(minutes: 60);
const Duration kWaAbsenceDelayManual = Duration(minutes: 3);

/// وقت أقرب إرسال لطلب غياب (wa_outbox.not_before) — بصيغة UTC ISO.
String waAbsenceNotBefore(DateTime now, {required bool auto}) => now
    .add(auto ? kWaAbsenceDelayAuto : kWaAbsenceDelayManual)
    .toUtc()
    .toIso8601String();

/// رقم ولي الأمر بصيغة digits دولية بلا '+' (نفس صيغة wa_outbox.to_phone)،
/// أو null لو فاضي/غير صالح (أقل من 8 أو أكتر من 15 خانة).
String? waRecipientPhone(String? raw, String dialCode) {
  if (raw == null || raw.trim().isEmpty) return null;
  final digits = PhoneHelper.waMe(raw, dialCode).replaceAll(RegExp(r'\D'), '');
  if (digits.length < 8 || digits.length > 15) return null;
  return digits;
}

/// رقم المدرس للتواصل كنص دولي (+20…) — بيتبعت جوه نص القالب وواتساب بيخلّيه
/// قابل للضغط (Meta بترفض روابط واتساب المباشرة في أزرار القوالب). فاضي لو
/// الرقم غير موجود أو غير صالح.
String waTeacherPhoneText(String? raw, String dialCode) {
  final d = waRecipientPhone(raw, dialCode);
  return d == null ? '' : '+$d';
}

/// متغيرات قالب ac_absence_ar: student, group, date, teacher, teacher_phone.
Map<String, String> waAbsenceVars({
  required String studentName,
  required String groupName,
  required DateTime day,
  required String teacherName,
  String teacherPhone = '',
}) =>
    {
      'student': studentName.trim(),
      'group': groupName.trim().isEmpty ? '-' : groupName.trim(),
      'date': DateFormat('yyyy-MM-dd').format(day),
      'teacher': teacherName.trim().isEmpty ? 'Active Class' : teacherName.trim(),
      // القالب بيحتاج قيمة دايمًا؛ لو المدرس ما سجّلش رقمه بنكتب «غير متاح».
      'teacher_phone': teacherPhone.trim().isEmpty ? 'غير متاح' : teacherPhone.trim(),
    };

/// مبلغ للعرض في الرسالة: بدون كسور لو صحيح، وإلا رقمين عشريين.
String waAmountText(double v) {
  final r = (v * 100).round() / 100;
  return r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(2);
}

/// أسبوع ISO ("2026-W46") — مفتاح منع تكرار تذكير التأخر (واحد/أسبوع/طالب).
String waIsoWeekKey(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  final thursday = day.add(Duration(days: 4 - (day.weekday == 7 ? 7 : day.weekday)));
  final jan1 = DateTime(thursday.year, 1, 1);
  final week = ((thursday.difference(jan1).inDays) / 7).floor() + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

String waReceiptDedupeKey(String ownerId, int studentId, DateTime at, double amount) =>
    '$ownerId|$studentId|receipt|${at.millisecondsSinceEpoch}|${amount.round()}';

String waLateDedupeKey(String ownerId, int studentId, DateTime now) =>
    '$ownerId|$studentId|late_payment|${waIsoWeekKey(now)}';

/// متغيرات قالب ac_receipt_ar: amount, student, month, remaining, teacher, teacher_phone.
Map<String, String> waReceiptVars({
  required double amount,
  required String studentName,
  required String monthLabel,
  required double remaining,
  required String teacherName,
  String teacherPhone = '',
}) =>
    {
      'amount': waAmountText(amount),
      'student': studentName.trim(),
      'month': monthLabel.trim(),
      'remaining': waAmountText(remaining < 0 ? 0 : remaining),
      'teacher': teacherName.trim().isEmpty ? 'Active Class' : teacherName.trim(),
      'teacher_phone': teacherPhone.trim().isEmpty ? 'غير متاح' : teacherPhone.trim(),
    };

/// متغيرات قالب ac_late_payment_ar: student, amount, teacher, teacher_phone.
Map<String, String> waLateVars({
  required String studentName,
  required double amount,
  required String teacherName,
  String teacherPhone = '',
}) =>
    {
      'student': studentName.trim(),
      'amount': waAmountText(amount),
      'teacher': teacherName.trim().isEmpty ? 'Active Class' : teacherName.trim(),
      'teacher_phone': teacherPhone.trim().isEmpty ? 'غير متاح' : teacherPhone.trim(),
    };

/// «رصيدك قرب يخلص»: المتبقي ≤ 10% من الحد الشهري (وبحد أدنى 10 رسايل).
/// نفس القاعدة في لوحة الأدمن علشان التنبيه يظهر للطرفين مع بعض.
bool waLowBalance(int remaining, int limit) {
  final threshold = (limit * 0.1).ceil();
  return remaining <= (threshold < 10 ? 10 : threshold);
}

// ───────────────── درجة الامتحان (spec 061) ─────────────────

/// درجة للعرض والمفتاح: نفس تنسيق التطبيق (بدون كسور لو صحيحة، وإلا خانة).
String waGradeText(double v) =>
    v == v.toInt() ? v.toInt().toString() : v.toStringAsFixed(1);

/// حالات الرسالة اللي تعتبر «خلاص اتبعتت أو في طريقها» (بتمنع التكرار).
const Set<String> kWaActiveStatuses = {
  'pending',
  'sending',
  'sent',
  'delivered',
  'read',
};

/// المفتاح الأساسي لرسالة درجة: (طالب + امتحان + الدرجة + الدرجة العظمى).
/// تغيير الدرجة أو العظمى بيدّي مفتاح جديد، فالتصحيح يتبعت بضغطة المدرس.
String waExamBaseKey(
        String ownerId, int studentId, int examId, double grade, double max) =>
    '$ownerId|$studentId|exam_result|$examId|${waGradeText(grade)}|${waGradeText(max)}';

/// صف سابق في wa_outbox لنوع exam_result (من dedupe_key + status).
class WaExamPrior {
  final int studentId;
  final String baseKey;
  final String dedupeKey;
  final String status;
  const WaExamPrior(this.studentId, this.baseKey, this.dedupeKey, this.status);

  /// بيحلّل مفتاح بالشكل owner|student|exam_result|exam|grade|max[|rN].
  static WaExamPrior? parse(String dedupeKey, String status) {
    final p = dedupeKey.split('|');
    if (p.length < 6 || p[2] != 'exam_result') return null;
    final sid = int.tryParse(p[1]);
    if (sid == null) return null;
    return WaExamPrior(sid, p.take(6).join('|'), dedupeKey, status);
  }

  bool get isActive => kWaActiveStatuses.contains(status);
}

/// سبب تخطي طالب في إرسال الدرجات.
enum WaExamSkip { absent, noGrade, noPhone, noConsent, stopped, alreadySent }

/// مدخل التخطيط: بيانات طالب واحد عن الامتحان.
class WaExamCandidate {
  final int studentId;
  final String name;
  final double? grade; // null = من غير درجة
  final bool absent;
  final String? phone; // بصيغة دولية، أو null لو غير صالح
  final bool consentGranted;
  final bool consentStopped;
  const WaExamCandidate({
    required this.studentId,
    required this.name,
    required this.grade,
    required this.absent,
    required this.phone,
    required this.consentGranted,
    this.consentStopped = false,
  });
}

class WaExamSend {
  final WaExamCandidate candidate;
  final String dedupeKey;
  final bool isCorrection; // درجة معدّلة بعد رسالة اتبعتت
  const WaExamSend(this.candidate, this.dedupeKey, this.isCorrection);
}

class WaExamPlan {
  final List<WaExamSend> sends;
  final Map<WaExamSkip, List<String>> skipped;

  /// مفاتيح رسائل لسه pending بدرجة قديمة، لازم تتلغي قبل الإرسال.
  final List<String> cancelKeys;
  const WaExamPlan(this.sends, this.skipped, this.cancelKeys);

  int get corrections => sends.where((s) => s.isCorrection).length;
  int get skippedCount => skipped.values.fold(0, (a, b) => a + b.length);
}

/// تخطيط صرف لإرسال درجات امتحان: مين يتبعتله، مين يتخطى وليه، وإيه اللي يتلغي.
WaExamPlan planExamGradeSends({
  required String ownerId,
  required int examId,
  required double maxGrade,
  required List<WaExamCandidate> candidates,
  required List<WaExamPrior> priors,
}) {
  final byStudent = <int, List<WaExamPrior>>{};
  for (final p in priors) {
    byStudent.putIfAbsent(p.studentId, () => []).add(p);
  }
  final sends = <WaExamSend>[];
  final skipped = <WaExamSkip, List<String>>{};
  final cancel = <String>[];
  void skip(WaExamSkip r, String n) =>
      skipped.putIfAbsent(r, () => []).add(n);

  for (final c in candidates) {
    final mine = byStudent[c.studentId] ?? const <WaExamPrior>[];
    final hasGrade = !c.absent && c.grade != null;
    final base = hasGrade
        ? waExamBaseKey(ownerId, c.studentId, examId, c.grade!, maxGrade)
        : null;
    // رسائل لسه pending بدرجة غير الحالية: تتلغي (FR-015).
    for (final p in mine) {
      if (p.status == 'pending' && p.baseKey != base) cancel.add(p.dedupeKey);
    }
    if (c.absent) {
      skip(WaExamSkip.absent, c.name);
      continue;
    }
    if (!hasGrade) {
      skip(WaExamSkip.noGrade, c.name);
      continue;
    }
    if (mine.any((p) => p.baseKey == base && p.isActive)) {
      skip(WaExamSkip.alreadySent, c.name);
      continue;
    }
    if (c.phone == null) {
      skip(WaExamSkip.noPhone, c.name);
      continue;
    }
    if (c.consentStopped) {
      skip(WaExamSkip.stopped, c.name);
      continue;
    }
    if (!c.consentGranted) {
      skip(WaExamSkip.noConsent, c.name);
      continue;
    }
    // محاولة تانية لنفس الدرجة بعد منع/فشل: لاحقة r1, r2… عشان unique(dedupe_key).
    final tries = mine.where((p) => p.baseKey == base).length;
    final key = tries == 0 ? base! : '$base|r$tries';
    final correction =
        mine.any((p) => p.isActive && p.baseKey != base && p.status != 'pending');
    sends.add(WaExamSend(c, key, correction));
  }
  return WaExamPlan(sends, skipped, cancel);
}

/// متغيرات قالب ac_exam_result_ar: student, exam, grade, max, teacher, teacher_phone.
Map<String, String> waExamResultVars({
  required String studentName,
  required String examName,
  required double grade,
  required double maxGrade,
  required String teacherName,
  String teacherPhone = '',
}) =>
    {
      'student': studentName.trim(),
      'exam': examName.trim().isEmpty ? '-' : examName.trim(),
      'grade': waGradeText(grade),
      'max': waGradeText(maxGrade),
      'teacher': teacherName.trim().isEmpty ? 'Active Class' : teacherName.trim(),
      'teacher_phone': teacherPhone.trim().isEmpty ? 'غير متاح' : teacherPhone.trim(),
    };
