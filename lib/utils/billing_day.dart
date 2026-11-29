// lib/utils/billing_day.dart
//
// spec 045 — "يوم نزول المديونية": دوال صرفة (بمعامل now) بتحدد امتى
// اشتراك الشهر الجاري ينزل مديونية على طلاب المجموعات الشهرية. القيمة 1
// (الافتراضي) = السلوك القديم بالظبط.
//
// المقدّم: اشتراك الشهر ينزل يوم N من نفس الشهر.
// المؤخّر (spec 059): اشتراك الشهر ينزل يوم N من **الشهر اللي بعده** (أغسطس
// ينزل يوم N في سبتمبر). عند N=1 ده بالظبط سلوك المؤخّر القديم (أول الشهر).

const int kBillingDayMin = 1;
const int kBillingDayMax = 28;

/// null أو خارج 1..28 → 1.
int clampBillingDay(int? v) {
  if (v == null || v < kBillingDayMin || v > kBillingDayMax) return 1;
  return v;
}

/// spec 059 — اليوم الفعلي اللي بيحكم نزول مديونية مجموعة:
/// - مجموعة بالحصة: 1 (اليوم غير مستخدم).
/// - غير كده: يوم المجموعة الخاص لو موجود (مقصوص 1..28)، وإلا اليوم العام.
/// (يشتغل مع المقدّم والمؤخّر؛ معنى اليوم بيختلف بس — راجع رأس الملف.)
int effectiveBillingDayFor({
  required int? groupBillingDay,
  required bool isPerSession,
  required int globalBillingDay,
}) {
  if (isPerSession) return 1;
  return clampBillingDay(groupBillingDay ?? globalBillingDay);
}

DateTime _firstOfMonth(DateTime d) => DateTime(d.year, d.month, 1);

/// آخر شهر نزل مديونية في وضع المؤخّر: الشهر السابق لو اليوم وصل يوم النزول،
/// وإلا اللي قبله (عند يوم النزول 1 = الشهر السابق دايمًا، زي spec 012).
DateTime lastLandedMonthInArrears({
  required DateTime now,
  required int billingDay,
}) {
  final d = clampBillingDay(billingDay);
  return DateTime(now.year, now.month - (now.day >= d ? 1 : 2), 1);
}

/// آخر شهر مستحق فعليًا لطلب "لحد شهر [requested]".
/// - مؤخّر: بيتقيّد بآخر شهر نزل (الحالي − 1 من يوم النزول، وإلا الحالي − 2).
/// - يوم نزول > 1 واليوم لسه قبله: الشهر الجاري (وأي شهر بعده) مستبعد.
/// - غير كده: الشهر المطلوب نفسه (زي الأول، حتى لو مستقبلي).
DateTime effectiveLastMonthFor({
  required DateTime requested,
  required DateTime now,
  required bool arrears,
  required int billingDay,
}) {
  final req = _firstOfMonth(requested);
  if (arrears) {
    final lastLanded =
        lastLandedMonthInArrears(now: now, billingDay: billingDay);
    return req.isBefore(lastLanded) ? req : lastLanded;
  }
  final day = clampBillingDay(billingDay);
  if (day > 1 && now.day < day) {
    final prev = DateTime(now.year, now.month - 1, 1);
    return req.isBefore(prev) ? req : prev;
  }
  return req;
}

/// هل إحنا لسه جوه مهلة السماح؟ يوم النزول هو أول يوم مهلة (عند 1 =
/// أول يوم في الشهر زي الأول).
bool withinGraceWindow({
  required DateTime now,
  required int graceDays,
  required bool arrears,
  required int billingDay,
}) {
  if (graceDays <= 0) return false;
  final day = clampBillingDay(billingDay);
  // قبل يوم النزول مفيش اشتراك جديد نازل: مهلة الشهر السابق خلصت من زمان.
  if (now.day < day) return false;
  return now.day <= (day - 1) + graceDays;
}

/// هل لسه بدري كفاية إن المدرس بيحصّل الشهر اللي فات (فالشهر الافتراضي
/// للشاشات الشهرية = الشهر السابق)؟
bool isEarlyInMonthForCollection({
  required DateTime now,
  required int graceDays,
  required bool arrears,
  required int billingDay,
}) {
  if (arrears) return true;
  final threshold = graceDays > 5 ? graceDays : 5;
  return now.day <= (clampBillingDay(billingDay) - 1) + threshold;
}

/// هل اشتراك الشهر [month] "نزل" فعليًا دلوقتي؟
/// - مقدّم: شهور قبل الجاري دايمًا، والجاري من يوم النزول، وبعده لأ.
/// - مؤخّر: الشهر السابق للجاري من يوم النزول (قبله لسه)، وأقدم منه دايمًا،
///   والجاري وبعده لأ.
bool monthHasLanded({
  required DateTime month,
  required DateTime now,
  required bool arrears,
  required int billingDay,
}) {
  final m = _firstOfMonth(month);
  final cur = _firstOfMonth(now);
  final day = clampBillingDay(billingDay);
  if (m.isBefore(cur)) {
    if (arrears && m == DateTime(cur.year, cur.month - 1, 1)) {
      return now.day >= day;
    }
    return true;
  }
  if (m.isAfter(cur)) return false;
  if (arrears) return false;
  return now.day >= day;
}
