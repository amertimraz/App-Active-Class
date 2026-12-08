// lib/utils/group_price_helper.dart
import 'package:flutter/material.dart';
import 'package:active_class/widgets/chalk_dialog.dart';
import 'package:active_class/widgets/write_off_warning.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/utils/helpers.dart';

/// سعر المجموعة العام لا يلمس سعر أي طالب تلقائيًا (كل طالب سعره
/// مستقل من وقت إضافته). بعد تعديل السعر العام، بنعرض على المدرس
/// فرصة يحدّث بيه بس الطلاب اللي سعرهم لسه مطابق للسعر القديم —
/// أي طالب اتخصّص سعره (خصم، اتفاق خاص) بيفضل من غير أي تغيير.
///
/// "السعر القديم" بيتحدد من أكتر سعر متكرر فعليًا بين طلاب المجموعة
/// (مش من سعر المجموعة نفسه) — عشان لو المدرس رفض التحديث مرة، أو
/// عدّل السعر أكتر من مرة من غير ما يأكّد، سعر المجموعة يبقى اتغيّر
/// لكن سعر الطلاب الفعلي يفضل زي ما هو، فلازم نقارن بالسعر الفعلي
/// مش بمرجع قديم ممكن يبقى بعيد عن الواقع.
///
/// مشترك بين شاشة تفاصيل المجموعة وشاشة قائمة المجموعات عشان تعديل
/// السعر من أي الاتنين يعرض نفس الفرصة لتحديث أسعار الطلاب.
Future<void> offerBulkStudentPriceUpdate(
  BuildContext context,
  StudentController studentController,
  int groupId,
  double newPrice, {
  VoidCallback? onUpdated,
}) async {
  final oldPrice = studentController.mostCommonPriceForGroup(groupId,
      excludePrice: newPrice);
  if (oldPrice == null) return;
  final count = studentController.countStudentsAtGroupPrice(
      groupId: groupId, price: oldPrice);
  if (count == 0) return;
  if (!context.mounted) return;
  final confirmed = await showChalkConfirm(
    context,
    icon: Icons.price_change_rounded,
    title: 'تحديث سعر الطلاب؟',
    message: 'فيه $count طالب سعرهم لسه ${FormatHelper.formatCurrency(oldPrice)} '
        '(السعر القديم للمجموعة). عايز تحدّث سعرهم للسعر الجديد '
        '${FormatHelper.formatCurrency(newPrice)}؟\n\n'
        'أي طالب سعره مختلف عن ده (خصم أو اتفاق خاص) مش هيتأثر.',
    confirmLabel: 'تحديث السعر',
    cancelLabel: 'لا، سيبهم زي ما هما',
  );
  if (confirmed != true) return;

  // تخفيض السعر ممكن يحوّل إسقاط مديونية سابق لرصيد زيادة — ننبّه قبل التنفيذ.
  var affected = 0;
  final targets = studentController.students
      .where((s) => s.groupId == groupId && s.price == oldPrice)
      .toList();
  for (final s in targets) {
    if (await loadAddedWriteOffExcess(s, s.copyWith(price: newPrice)) > 0) {
      affected++;
    }
  }
  if (affected > 0) {
    if (!context.mounted) return;
    final go = await showChalkConfirm(
      context,
      icon: Icons.warning_amber_rounded,
      tone: ChalkTone.caution,
      title: 'التعديل هيعمل رصيد زيادة',
      message: 'عدد $affected من الطلاب دول اتعمل لهم «إسقاط مديونية» قبل كده، '
          'وبالسعر الجديد جزء من اللي اتسقط هيتحسب رصيد ليهم.',
      confirmLabel: 'حدّث السعر برضه',
      cancelLabel: 'إلغاء',
    );
    if (!go) return;
  }

  final updatedCount = await studentController.bulkUpdatePriceForGroupDefault(
      groupId: groupId, oldPrice: oldPrice, newPrice: newPrice);
  if (updatedCount > 0) {
    ToastHelper.success('تم تحديث سعر $updatedCount طالب');
    onUpdated?.call();
  }
}
