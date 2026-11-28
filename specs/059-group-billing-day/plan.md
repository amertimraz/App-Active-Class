# Implementation Plan: يوم نزول المديونية لكل مجموعة

**Branch**: `059-group-billing-day` | **Date**: 2026-11-28 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/059-group-billing-day/spec.md`

## Summary

نضيف خاصية اختيارية «يوم نزول المديونية» (1..28 أو فاضي = زي العام) على المجموعة الشهرية، وبنخلي كل حساب بيعتمد على اليوم العام الحالي (`PricingHelper.billingDay`) يقرا بدلها «اليوم الفعلي لمجموعة الطالب». التغيير مرتّب على 4 طبقات:

1. **تخزين ومزامنة**: عمود جديد على جدول المجموعات محليًا (DB v46) وعلى Supabase، بنفس مسار عمود `center` (v44) بما فيه حارس «المالك بس» عشان المساعد ما يعدّلش.
2. **حساب نقي**: دوال `billing_day.dart` بتقبل اليوم كمعامل أصلًا، فنضيف `effectiveBillingDay(group)` ونمرره في `PricingHelper` (آخر شهر مستحق، المتأخر، مهلة السماح) بدل المتغير العام.
3. **الشاشات المجمّعة**: `computeMonthlyBreakdown` بياخد `monthLanded` كقيمة واحدة (bool) — بنحوّلها لدالة لكل مجموعة، وكل المستدعين (الرئيسية، التقارير، الواتساب التلقائي) بيمرروا دالة بدل قيمة.
4. **الشهر الافتراضي لكل مجموعة** (الجزء الصعب): `defaultCollectionMonthFor(group)` + وضع «تلقائي» في الشاشات اللي فيها منتقي شهر، يحسب لكل مجموعة شهرها لحد ما المدرس يختار شهر بإيده.

التحصيل المؤخّر والمجموعات بالحصة بيتجاهلوا اليوم زي ما هو معمول في العام. مفيش حساب بيتغير لمجموعة ملهاش يوم خاص (قيمة null).

## Technical Context

**Language/Version**: Dart 3 / Flutter (stable الحالي في المشروع)

**Primary Dependencies**: GetX (حالة وروتات)، sqflite (قاعدة محلية)، supabase_flutter (مزامنة الفريق)، مفيش تبعيات جديدة

**Storage**: SQLite محلي (DATABASE_VERSION 45 → 46، عمود nullable على groups) + Supabase Postgres (عمود nullable + حارس RLS/trigger)

**Testing**: `flutter test` — اختبارات وحدة نقية للحساب (`billing_day_test.dart`, `pricing_helper_*`)، واختبار مزامنة على نمط `group_center_test.dart`، واختبار SQL للحارس على نمط `supabase/tests/group_center_owner_only_test.sql`، واختبارات المساعدة الثلاثة (`help_sync_test`, `help_content_test`, `help_pages_test`)

**Target Platform**: Android (APK مباشر + Play AAB)، الويب (spec 055) بيستخدم نفس الحساب

**Project Type**: mobile-app (Flutter) + backend مُدار (Supabase على VPS)

**Performance Goals**: الحساب لكل طالب بنفس تكلفته الحالية؛ حساب `effectiveBillingDay` O(1) (بحث في خريطة المجموعات اللي أصلًا مبنية في كل المستدعين)

**Constraints**: توافق تام للخلف (مجموعة بلا يوم خاص = سلوك اليوم بالظبط)، النسخ القديمة ما تتعطلش مع عمود جديد، المساعد قراءة فقط، المجموعات بالحصة والمؤخّر مستثنين

**Scale/Scope**: مدرس بعشرات المجموعات وعشرات/مئات الطلاب لكل مجموعة؛ 8 شاشات/خدمات بتقرا اليوم العام

## Constitution Check

ملف `.specify/memory/constitution.md` لسه قالب غير معبّأ (placeholders)، فمفيش بوابات رسمية. بنلتزم بدل كده بقواعد المشروع الفعلية:

| القاعدة (CLAUDE.md / الممارسة) | الحالة |
|---|---|
| المساعدة داخل التطبيق تتحدث في نفس التغيير (`help_content` + `help_coverage`) | مخطط له (T للمساعدة) |
| الواجهة عربي RTL بخط Cairo وتصميم السبورة (`AppTokens`) | الخانة الجديدة جوه `group_form_sheet` بنفس عناصره |
| ما نكتبش خطوات مساعدة من الكود بس — نراجع الشاشة الفعلية | مخطط (مراجعة يدوية) |
| أي عمود جديد يتزامن لازم migration على Supabase **قبل** إصدار التطبيق (درس spec 058) | بند ترتيب إلزامي في الـquickstart |
| **ما نبقاش نعدّل نداء db جوه txn** (حادثة sqflite deadlock) | العمود بيتضاف بـALTER عادي في `onUpgrade` زي v44 |

**النتيجة:** مفيش مخالفات. نعيد الفحص بعد التصميم (تم، راجع data-model.md).

## Project Structure

### Documentation (this feature)

```text
specs/059-group-billing-day/
├── plan.md              # هذا الملف
├── research.md          # قرارات التصميم
├── data-model.md        # الخاصية الجديدة + الدوال المشتقة
├── quickstart.md        # سيناريوهات تحقق
├── contracts/
│   ├── group-form-ui.md     # عقد الخانة في تعديل المجموعة
│   ├── sync-payload.md      # عقد المزامنة + الـmigration + الحارس
│   └── billing-day-api.md   # عقد الدوال النقية الجديدة
└── tasks.md             # (مرحلة /speckit-tasks)
```

### Source Code (repository root)

```text
lib/
├── config/constants.dart                 # COL_GROUP_BILLING_DAY، DATABASE_VERSION=46
├── models/group_model.dart               # billingDay (int?) + copyWith(clearBillingDay) + toMap/fromMap
├── services/
│   ├── database_service.dart             # onCreate + onUpgrade(<46) ALTER ADD COLUMN
│   ├── sync_engine.dart                  # push/pull mapping + فجوة التزامن (نمط centerGap)
│   └── whatsapp_auto_service.dart        # دوال بدل bool في computeMonthlyBreakdown + شهر افتراضي لكل مجموعة
├── utils/
│   ├── billing_day.dart                  # effectiveBillingDayFor(group, global)
│   ├── billing_period.dart               # defaultCollectionMonthFor(group)
│   └── pricing_helper.dart               # تمرير يوم المجموعة في آخر شهر مستحق والمتأخر والمهلة
├── controllers/
│   ├── dashboard_controller.dart         # computeMonthlyBreakdown(monthLanded: دالة) + وضع الشهر التلقائي
│   ├── report_controller.dart            # نفس الشيء
│   └── group_controller.dart             # حفظ الخاصية الجديدة
├── views/
│   ├── groups/group_form/group_form_sheet.dart   # خانة «يوم نزول المديونية» + قفل المساعد + تنبيه التأثير
│   ├── groups/group_details_page.dart            # شهر المجموعة الافتراضي
│   ├── reports/*  ، messages/bulk_send_page.dart ، students/student_details_page.dart
└── help/
    ├── help_content.dart                 # موضوع billing_settings (+ خطوة المجموعة)
    └── help_coverage.dart                # لا شاشة جديدة (الخانة جوه شاشة موجودة) — تحقق بس

supabase/
├── migration_group_billing_day.sql       # العمود + check 1..28
├── migration_group_billing_day_owner_only.sql   # حارس المالك بس (نمط center_owner_only)
└── tests/group_billing_day_owner_only_test.sql

test/
├── billing_day_test.dart                 # توسعة: يوم لكل مجموعة
├── group_billing_day_pricing_test.dart   # PricingHelper بيوم المجموعة
├── group_billing_day_breakdown_test.dart # computeMonthlyBreakdown بمجموعات مختلطة
└── group_billing_day_sync_test.dart      # نمط group_center_test
```

**Structure Decision**: تطبيق Flutter واحد (مفيش مشروع جديد). الحساب كله بيفضل في طبقة `utils` النقية (قابلة للاختبار بدون Flutter)، والمستدعين بيتغيروا بالحد الأدنى: بنستبدل «قيمة عامة» بـ«دالة لكل مجموعة».

## Complexity Tracking

مفيش مخالفات تستدعي تبرير. أكبر مخاطرة: **الشهر الافتراضي لكل مجموعة** في الشاشات المجمّعة (القصة 3) — قرار التصميم في research.md (القرار D4) وبتتنفذ كمرحلة منفصلة بعد ما الحساب الأساسي (القصتين 1 و2) يخلص ويتجرّب.
