// lib/widgets/write_off_warning.dart
import 'package:flutter/material.dart';

import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/write_off_excess.dart';
import 'package:active_class/widgets/chalk_dialog.dart';

/// الزيادة اللي هيعملها تحويل [before] إلى [after] من إسقاط مديونية سابق.
Future<double> loadAddedWriteOffExcess(Student before, Student after) async {
  final id = before.id;
  if (id == null) return 0;
  final db = DatabaseService();
  final payments = await db.getPaymentsByStudent(id);
  if (!payments.any((p) => p.isWriteOff)) return 0;
  final Group? groupBefore = await db.getGroup(before.groupId);
  final Group? groupAfter = after.groupId == before.groupId
      ? groupBefore
      : await db.getGroup(after.groupId);
  return addedWriteOffExcess(
    before: before,
    groupBefore: groupBefore,
    after: after,
    groupAfter: groupAfter,
    allAttendance: await db.getAttendanceByStudent(id),
    payments: payments,
  );
}

/// true = كمّل الحفظ (مفيش زيادة، أو المدرس وافق).
Future<bool> confirmWriteOffExcess(
    BuildContext context, Student before, Student after) async {
  final added = await loadAddedWriteOffExcess(before, after);
  if (added <= 0) return true;
  if (!context.mounted) return false;
  return showChalkConfirm(
    context,
    icon: Icons.warning_amber_rounded,
    tone: ChalkTone.caution,
    title: 'التعديل هيعمل رصيد زيادة',
    message: 'الطالب ده اتعمل له «إسقاط مديونية» قبل كده. بعد التعديل، '
        '${FormatHelper.formatCurrency(added)} من اللي اتسقط هيبقى زيادة عن '
        'المطلوب ويتحسب رصيد للطالب.\n\n'
        'لو مش ده قصدك: بعد الحفظ احذف «إسقاط مديونية» من سجل المدفوعات '
        'واعمله تاني بالمبلغ الصح.',
    confirmLabel: 'احفظ التعديل',
    cancelLabel: 'رجوع',
  );
}
