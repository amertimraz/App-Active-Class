# عقد الدوال النقية: يوم نزول المديونية لكل مجموعة

كل الدوال دي بلا Flutter ولا حالة (`now` معامل) عشان تتختبر مباشرة. الدوال الموجودة في `lib/utils/billing_day.dart` (spec 045) **ما بتتغيّرش**؛ بنضيف عليها.

## جديد: `effectiveBillingDayFor`

```dart
/// اليوم الفعلي اللي بيحكم نزول مديونية مجموعة.
/// - مجموعة بالحصة أو وضع مؤخّر: 1 (اليوم غير مستخدم).
/// - غير كده: يوم المجموعة الخاص لو موجود (مقصوص 1..28)، وإلا اليوم العام.
int effectiveBillingDayFor({
  required int? groupBillingDay,
  required bool isPerSession,
  required bool arrears,
  required int globalBillingDay,
});
```

**الضمانات**
- `groupBillingDay == null` ⟹ النتيجة = `clampBillingDay(globalBillingDay)` (توافق كامل مع 045).
- النتيجة دايمًا في 1..28.
- `isPerSession` أو `arrears` ⟹ 1.

## جديد: `defaultCollectionMonthFor`

```dart
/// شهر التحصيل الافتراضي لمجموعة معيّنة (نفس منطق defaultCollectionMonth
/// لكن بيوم نزول المجموعة الفعلي). group == null ⟹ مطابق تمامًا
/// لـdefaultCollectionMonth() الحالية.
DateTime defaultCollectionMonthFor(Group? group);
```

**الضمانات**
- كل المجموعات على اليوم العام ⟹ نفس نتيجة `defaultCollectionMonth()` بالظبط.
- الحصة/المؤخّر ⟹ نفس قواعد الحاضر.

## معدّل: `PricingHelper` (تواقيع عامة بلا تغيير)

الدوال العامة (`accumulatedDebt`, `accumulatedDebtThrough`, `totalDueThrough`, `isOverdue`, `showsAttendanceOverdueWarning`, `monthlyDue`) تواقيعها كما هي. داخليًا:
- `_effectiveLastMonth(requested)` ← `_effectiveLastMonth(requested, group)`.
- `isOverdue` بتمرّر `effectiveBillingDayFor(group…)` لـ`withinGraceWindow`.
- `PricingHelper.billingDay` (العام) بيفضل زي ما هو كقيمة افتراضية.

## معدّل: `computeMonthlyBreakdown`

```dart
MonthlyPaymentBreakdown computeMonthlyBreakdown({
  ...,
  // كان: required bool monthLanded
  required bool Function(Group? group) monthLandedFor,
});
```

**الضمانات**
- لو `monthLandedFor` ترجع نفس القيمة لكل المجموعات ⟹ النتيجة مطابقة للنسخة الحالية بالظبط.
- لكل طالب: بتتنادى بمجموعته، فمجموعة لسه شهرها ما نزلش بتتستبعد من «المتوقع» و«غير المسددين».

## جديد (واجهة التقارير/الرئيسية): وضع الشهر التلقائي

حالة منطقية في المتحكمات الشاملة: `monthMode = auto | manual(month)`.
- `auto`: كل مجموعة بشهرها `defaultCollectionMonthFor(group)`.
- `manual(month)`: كل المجموعات بنفس `month` (مع `monthLandedFor` لكل مجموعة).
- بيرجع لـ`auto` عند فتح الشاشة من جديد. لو كل المجموعات نفس الشهر الافتراضي، السلوك والأرقام مطابقة للحالي.
