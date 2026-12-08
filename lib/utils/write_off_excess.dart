// lib/utils/write_off_excess.dart
//
// تعديل السعر أو تاريخ البداية (أو الإعفاء/المجموعة) بعد «إسقاط مديونية» بيصغّر
// المستحق، فالمبلغ اللي اتسقط يبقى زيادة عنه ويتحسب رصيد للطالب. الحساب هنا
// علشان ننبّه المدرس قبل الحفظ.
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/pricing_helper.dart';

/// الجزء من المُسقَط اللي زيادة عن المستحق لحد النهارده.
double writeOffExcess({
  required Student student,
  required Group? group,
  required List<Attendance> allAttendance,
  required List<Payment> payments,
}) {
  // المعفى بالكامل مفيش عليه مستحق أصلًا، فالرصيد مالوش أثر.
  if (student.isFullyExempt) return 0;
  final writtenOff = payments
      .where((p) => p.isWriteOff)
      .fold<double>(0, (s, p) => s + p.amount);
  if (writtenOff <= 0) return 0;
  final paid = payments.fold<double>(0, (s, p) => s + p.amount);
  final due = PricingHelper.totalDueThrough(
    student: student,
    group: group,
    allAttendance: allAttendance,
    month: PricingHelper.clock(),
  );
  return (paid - due).clamp(0.0, writtenOff).toDouble();
}

/// الزيادة اللي **التعديل ده** هيضيفها (0 لو مفيش). الزيادة الموجودة قبله مش بتتحسب.
double addedWriteOffExcess({
  required Student before,
  required Group? groupBefore,
  required Student after,
  required Group? groupAfter,
  required List<Attendance> allAttendance,
  required List<Payment> payments,
}) {
  final added = writeOffExcess(
          student: after,
          group: groupAfter,
          allAttendance: allAttendance,
          payments: payments) -
      writeOffExcess(
          student: before,
          group: groupBefore,
          allAttendance: allAttendance,
          payments: payments);
  return added > 0.5 ? added : 0;
}
