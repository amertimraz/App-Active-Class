// lib/utils/group_pricing_preview.dart
// معاينة تغيير نظام تسعير مجموعة (شهري ⇄ باقة حصص ⇄ بالحصة، أو تغيير عدد الحصص/تاريخ
// البداية): كام طالب هتتغيّر مديونيته، وإجمالي المديونية قبل وبعد. دالة صرفة من غير DB
// عشان تتجرّب مباشرة؛ الحساب نفسه من PricingHelper (مصدر الحقيقة الوحيد).
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';

class GroupPricingPreview {
  final int total; // طلاب المجموعة اللي اتحسبوا
  final int increase; // مديونيتهم هتزيد
  final int decrease; // مديونيتهم هتقل
  final double debtBefore;
  final double debtAfter;
  const GroupPricingPreview({
    required this.total,
    required this.increase,
    required this.decrease,
    required this.debtBefore,
    required this.debtAfter,
  });

  int get changed => increase + decrease;

  /// جملة عربي جاهزة لرسالة التأكيد.
  String summary(String Function(double) money) {
    if (total == 0) return 'مفيش طلاب في المجموعة دلوقتي.';
    if (changed == 0) return 'مفيش طالب مديونيته هتتغيّر.';
    final parts = [
      if (increase > 0) '$increase هتزيد',
      if (decrease > 0) '$decrease هتقل',
    ].join(' و');
    return 'هتتغيّر مديونية $changed من $total طالب ($parts). '
        'إجمالي المديونية من ${money(debtBefore)} إلى ${money(debtAfter)}.';
  }
}

/// [before] و[after] نفس المجموعة بإعدادين مختلفين (نفس الـid).
GroupPricingPreview previewGroupPricingChange({
  required Group before,
  required Group after,
  required List<Student> students,
  required Map<int, List<Payment>> paymentsByStudent,
  required List<Attendance> attendance,
  List<Student>? allStudents,
  int graceDays = 0,
}) {
  var inc = 0, dec = 0, n = 0;
  var sumBefore = 0.0, sumAfter = 0.0;
  for (final s in students) {
    if (s.id == null || s.isFullyExempt) continue;
    n++;
    final pays = paymentsByStudent[s.id] ?? const <Payment>[];
    double debt(Group g) => PricingHelper.graceAwareDebt(
          student: s,
          group: g,
          allAttendance: attendance,
          payments: pays,
          graceDays: graceDays,
          siblingGroupMembers: allStudents,
        );
    final b = debt(before);
    final a = debt(after);
    sumBefore += b;
    sumAfter += a;
    if (a > b + 0.5) {
      inc++;
    } else if (a < b - 0.5) {
      dec++;
    }
  }
  return GroupPricingPreview(
    total: n,
    increase: inc,
    decrease: dec,
    debtBefore: sumBefore,
    debtAfter: sumAfter,
  );
}
