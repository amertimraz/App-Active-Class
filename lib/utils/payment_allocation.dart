// lib/utils/payment_allocation.dart
//
// توزيع دفعات الطالب على مديونيته بالأقدم أولًا، بترتيب تاريخها: كل دفعة
// (أو إسقاط) بتغطّي أقدم جزء لسه مكشوف. كده الإسقاط اللي اتعمل على القديم
// بيفضل على القديم، والفلوس اللي اتدفعت بعده تتحسب على شهرها.
// (قبل كده كانت الفلوس الحقيقية بتتحسب لوحدها قدام المستحق القديم كله، فتظهر
// دفعات الشهر «مُسقَط» بعد أي إسقاط مديونية.)
import 'package:active_class/models/payment_model.dart';

/// نصيب الشريحة [from, from + length] من المديونية المتراكمة: كام منها اتغطّى
/// بفلوس حقيقية، وكام بإسقاط.
({double cash, double writtenOff}) allocateToSlice(
  Iterable<Payment> payments, {
  required double from,
  required double length,
}) {
  final ordered = payments.toList()
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      // نفس اللحظة: الإسقاط الأول (بيخص القديم).
      return (a.isCollection ? 1 : 0) - (b.isCollection ? 1 : 0);
    });

  final to = from + length;
  var covered = 0.0, cash = 0.0, writtenOff = 0.0;
  for (final p in ordered) {
    final start = covered > from ? covered : from;
    covered += p.amount;
    final end = covered < to ? covered : to;
    if (end <= start) continue;
    if (p.isCollection) {
      cash += end - start;
    } else {
      writtenOff += end - start;
    }
  }
  return (cash: cash, writtenOff: writtenOff);
}
