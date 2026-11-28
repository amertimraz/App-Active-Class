---

description: "Task list for يوم نزول المديونية لكل مجموعة"
---

# Tasks: يوم نزول المديونية لكل مجموعة

**Input**: Design documents from `/specs/059-group-billing-day/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: مطلوبة (المشروع بيختبر الحساب والمزامنة والمساعدة، وSC-003 بيعتمد على اختبارات التوافق).

**Organization**: المهام مجمّعة حسب القصة. أي مهمة بملف جديد بتستخدم `test/` أو `supabase/` بنفس تسميات الخطة.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: ممكن تتنفذ بالتوازي (ملفات مختلفة ومفيش اعتماد على مهمة ناقصة)
- **[Story]**: القصة اللي المهمة بتخدمها (US1..US5)

---

## Phase 1: Setup

- [x] T001 تأكد من نقطة البداية: `flutter test test/billing_day_test.dart test/group_center_test.dart` تعدّي قبل أي تعديل، وسجّل رقم `DATABASE_VERSION` الحالي (45) من `lib/config/constants.dart`

---

## Phase 2: Foundational (بيحجب كل القصص)

**⚠️ لازم يخلص قبل أي قصة**

- [x] T002 في `lib/config/constants.dart`: ضيف `const String COL_GROUP_BILLING_DAY = 'billing_day';` جنب `COL_GROUP_CENTER` وارفع `DATABASE_VERSION` من 45 إلى 46
- [x] T003 في `lib/models/group_model.dart`: ضيف `final int? billingDay;` (مع الكونستركتور و`toMap` بمفتاح `'billing_day'` و`fromMap` مع قراءة آمنة: قيمة خارج 1..28 ⟹ `null`) و`copyWith(int? billingDay, bool clearBillingDay = false)` بنمط `clearCenter`
- [x] T004 في `lib/services/database_service.dart`: ضيف `$COL_GROUP_BILLING_DAY INTEGER` لجدول المجموعات في `onCreate` (جنب `$COL_GROUP_CENTER` عند السطر ~333) وضيف كتلة `if (oldVersion < 46) { try { ALTER TABLE ... ADD COLUMN ... } catch (_) {} }` في `onUpgrade` بنمط كتلة `oldVersion < 44`
- [x] T005 في `lib/utils/billing_day.dart`: ضيف `effectiveBillingDayFor({int? groupBillingDay, required bool isPerSession, required bool arrears, required int globalBillingDay})` حسب [contracts/billing-day-api.md](contracts/billing-day-api.md): بلا مجموعة/بالحصة/مؤخّر ⟹ 1 أو العام، وإلا `clampBillingDay(groupBillingDay ?? globalBillingDay)`
- [x] T006 [P] في `test/billing_day_test.dart`: ضيف حالات `effectiveBillingDayFor` (بلا يوم خاص = العام، يوم خاص يتقدم على العام، بالحصة = 1، مؤخّر = 1، قيمة خارج النطاق تتقص)
- [x] T007 [P] في `test/group_billing_day_model_test.dart` (جديد) على نمط `test/group_center_test.dart`: `toMap/fromMap/copyWith(clearBillingDay)`، وقيمة 0 و29 في `fromMap` ⟹ `null`

**Checkpoint**: الموديل والتخزين المحلي والدالة النقية جاهزين.

---

## Phase 3: User Story 1 - يوم نزول خاص بكل مجموعة (Priority: P1) 🎯 MVP

**Goal**: المدرس يحدد يوم لمجموعة من تعديل المجموعة، وحساب مديونية طلابها يلتزم بيه.

**Independent Test**: مجموعتان شهريتان (يوم خاص = 15 والتانية افتراضية والعام = 1) وطالب بلا دفعات في كل منهما. يوم 10: طالب الأولى مديونيته بدون الشهر الجاري، وطالب التانية معاه. يوم 15: الاتنين معاهم.

### Tests for User Story 1

- [x] T008 [P] [US1] في `test/group_billing_day_pricing_test.dart` (جديد): `PricingHelper.accumulatedDebt/totalDueThrough/isOverdue` بمجموعة يومها 15 (قبل اليوم وبعده)، ومجموعة بلا يوم خاص مع العام = 10 (مطابقة 045)، وحالة «لا يوم خاص ولا عام» مطابقة تمامًا للقديم (توافق SC-003)، وإعادة اليوم الخاص لـ`null` ⟹ العام، والمهلة بتبدأ من يوم المجموعة (يوم 15 + مهلة 5 ⟹ متأخر يوم 20)، والمؤخّر والحصة يتجاهلوا اليوم

### Implementation for User Story 1

- [x] T009 [US1] في `lib/utils/pricing_helper.dart`: غيّر `_effectiveLastMonth(requested)` لـ`_effectiveLastMonth(requested, group)` واستبدل `billingDay` بـ`effectiveBillingDayFor(groupBillingDay: group?.billingDay, isPerSession: group?.isPerSession ?? false, arrears: billingArrears, globalBillingDay: billingDay)`، ومرّر `group` من `totalDueThrough`. وفي `isOverdue` مرّر اليوم الفعلي للمجموعة لـ`withinGraceWindow`. التواقيع العامة بلا تغيير (بيعدّي T008)
- [x] T010 [US1] راجع كل مستدعي `PricingHelper.accumulatedDebt/accumulatedDebtThrough/totalDueThrough/isOverdue/showsAttendanceOverdueWarning` وتأكد إنهم بيمرروا **مجموعة الطالب الحقيقية** (مش `null`): `lib/controllers/payment_controller.dart` و`lib/controllers/qr_controller.dart` و`lib/services/at_risk_service.dart` و`lib/services/export_service.dart` و`lib/services/notification_service.dart` و`lib/services/parent_portal_service.dart` و`lib/utils/siblings_overview.dart` و`lib/utils/student_sort_helper.dart` و`lib/utils/student_statement.dart` و`lib/views/groups/group_details_page.dart` و`lib/views/payments/payments_page.dart` و`lib/views/qr_scanner/qr_scanner_payment_page.dart` و`lib/views/reports/payments_report_page.dart` و`lib/views/students/student_details_page.dart` و`lib/widgets/overdue_warning_badge.dart`؛ أي نداء بـ`group: null` لطالب عنده مجموعة ⟹ اصلحه
- [x] T011 [US1] في `lib/views/groups/group_form/group_form_sheet.dart`: ضيف خانة **يوم نزول المديونية** حسب [contracts/group-form-ui.md](contracts/group-form-ui.md): حالة `_billingDay` (`int?`) تتهيّأ من `g?.billingDay`، شريحتين `زي الإعدادات العامة (اليوم X)` و`يوم محدد` + منتقي 1..28، تتخبّى لمجموعة بالحصة، تتعطّل مع التحصيل المؤخّر وتحتها «مش بيشتغل مع التحصيل المؤخّر»، وتتحفظ في الـ`Group` عند سطر البناء (~304) كـ`billingDay: _billingDay`. التسمية **يوم نزول المديونية** بالحرف
- [x] T012 [US1] في `lib/views/groups/group_form/group_form_sheet.dart`: ضيف سطر الأثر تحت الخانة («مديونية الشهر الجاري هتظهر من يوم N» أو «ظهرت بالفعل») محسوب من `monthHasLanded(...)` بيوم الخانة
- [x] T013 [US1] في `lib/controllers/group_controller.dart` و`lib/services/database_service.dart` (`insertGroup/updateGroup`): تأكد إن `billingDay` بيتكتب ويتقرا (لو الـmap بيتبني يدويًا ضيف `COL_GROUP_BILLING_DAY`)
- [x] T014 [P] [US1] في `test/group_billing_day_form_test.dart` (جديد) على نمط `test/group_screens_test.dart`: الخانة ظاهرة لمجموعة شهرية جديدة والافتراضي «زي الإعدادات العامة»، اختيار 15 ثم حفظ ⟹ `billingDay == 15`، الرجوع للعام ⟹ `null`، مجموعة بالحصة ⟹ الخانة غير موجودة، مؤخّر ⟹ الخانة معطّلة بالملاحظة

**Checkpoint**: يوم المجموعة بيتحفظ وبيحكم حساب المديونية في كل الشاشات الفردية (الطالب، الحضور، الـQR، المدفوعات، التقارير الفردية).

---

## Phase 4: User Story 2 - اتساق الشاشات المجمّعة والتنبيهات (Priority: P1)

**Goal**: الرئيسية والتقارير والتذكير والواتساب التلقائي يستخدموا يوم مجموعة كل طالب.

**Independent Test**: نفس سيناريو US1 (يوم 10): طالب المجموعة الخاصة مش في «لم يدفعوا» ولا قائمة طباعة المديونيات ولا رسائل الواتساب التلقائية، وطالب المجموعة التانية موجود فيهم.

### Tests for User Story 2

- [x] T015 [P] [US2] في `test/group_billing_day_breakdown_test.dart` (جديد) على نمط `test/dashboard_group_payment_breakdown_test.dart`: `computeMonthlyBreakdown` بمجموعتين مختلفتين اليوم: المتوقع و`unpaidEntries` يستبعدوا المجموعة اللي ما نزلتش ويشملوا التانية، وحالة كل المجموعات متطابقة ⟹ نتيجة مطابقة للسابق بالظبط

### Implementation for User Story 2

- [x] T016 [US2] في `lib/controllers/dashboard_controller.dart`: غيّر بارامتر `monthLanded` (bool) في `computeMonthlyBreakdown` (السطر ~101) لـ`bool Function(Group?) monthLandedFor`، وحوّل استخدامه الداخلي لينده الدالة بمجموعة كل طالب (يعدّي T015)
- [x] T017 [US2] في `lib/controllers/dashboard_controller.dart` (~615-630): مرّر `monthLandedFor: (g) => PricingHelper.billingArrears || monthHasLanded(month: month, now: DateTime.now(), arrears: false, billingDay: effectiveBillingDayFor(groupBillingDay: g?.billingDay, isPerSession: g?.isPerSession ?? false, arrears: false, globalBillingDay: PricingHelper.billingDay))`
- [x] T018 [P] [US2] في `lib/controllers/report_controller.dart` (~227-240): نفس تمرير الدالة لكل مجموعة بدل القيمة الواحدة
- [x] T019 [P] [US2] في `lib/services/whatsapp_auto_service.dart` (~375 و444-470): نفس تمرير الدالة، وتأكد إن حساب `remaining` للطالب بيمرر مجموعته
- [x] T020 [US2] راجع باقي المستدعين لـ`monthHasLanded` و`PricingHelper.billingDay` (ابحث: `grep -rn "billingDay\|monthHasLanded" lib`) وتأكد إن مفيش مكان لسه بيستخدم يوم عام لقرار بيخص طالب بعينه؛ أي مكان لقيته ضيفه هنا واصلحه
- [ ] T021 [US2] مراجعة يدوية لتجميعات الأعداد: عدّاد «متأخرين» في الرئيسية وتقرير المتأخرين وطباعة المديونيات وتنبيه التذكير اليومي (`lib/services/notification_service.dart`) وملخص بوابة ولي الأمر (`lib/services/parent_portal_service.dart`) بيعرضوا نفس الأرقام لنفس الطالب (SC-002)

**Checkpoint**: لا تناقض بين أي شاشتين لنفس الطالب (US1 + US2 = MVP الكامل للحساب).

---

## Phase 5: User Story 4 - المساعد والمزامنة (Priority: P2)

**Goal**: يوم المجموعة يوصل جهاز المساعد، والمساعد ما يعدّله، والنسخ القديمة ما تتعطلش.

**Independent Test**: المدرس يحدد يوم لمجموعة، المساعد يزامن فيظهر عنده نفس المديونية، وخانة اليوم عنده مقفولة، ومحاولته للتعديل بترجع للقيمة القديمة على السيرفر.

> **⚠️ ترتيب النشر:** T022 و T023 على السيرفر **قبل** أي إصدار للتطبيق (درس spec 058).

### Tests for User Story 4

- [x] T022 [P] [US4] في `supabase/tests/group_billing_day_owner_only_test.sql` (جديد) على نمط `supabase/tests/group_center_owner_only_test.sql`: مالك يعدّل ✓، مساعد تعديل يرجع القديم ✓، مساعد مجموعة جديدة ⟹ `null` ✓، `check` يرفض 0 و29 ✓
- [x] T023 [P] [US4] في `test/group_billing_day_sync_test.dart` (جديد) على نمط `test/group_center_test.dart`: دالة `billingDayDiffers` (null مقابل null، رقم مقابل null، رقمين مختلفين) وحمولة الـpush/pull بتحمل `billing_day` بما فيه `null`

### Implementation for User Story 4

- [x] T024 [US4] في `supabase/migration_group_billing_day.sql` (جديد): `alter table public.groups add column if not exists billing_day integer check (billing_day is null or billing_day between 1 and 28);` مع الرأس التحذيري بنمط `migration_group_center.sql`
- [x] T025 [US4] في `supabase/migration_group_billing_day_owner_only.sql` (جديد): دالة `guard_group_billing_day` والـtrigger حسب [contracts/sync-payload.md](contracts/sync-payload.md) بنمط `migration_group_center_owner_only.sql`
- [x] T026 [US4] طبّق T024 ثم T025 على السيرفر عبر SSH (بدور `supabase_admin`) وشغّل T022 عليه وتأكد إنه عدّى؛ سجّل النتيجة. **قبل أي إصدار**
- [x] T027 [US4] في `lib/services/sync_visibility.dart`: ضيف `billingDayDiffers(Object? remote, Object? local)` (null/قيمة، بتطبيع الأرقام)
- [x] T028 [US4] في `lib/services/sync_engine.dart`: ضيف `'billing_day': payload[COL_GROUP_BILLING_DAY]` في push المجموعة (~724) و`COL_GROUP_BILLING_DAY: remote['billing_day']` في pull (~2157)، وضيف شرط فجوة `billingDayGap` جنب `centerGap` (~1753) بنفس المنطق
- [x] T029 [US4] في `lib/views/groups/group_form/group_form_sheet.dart`: خانة اليوم تظهر للمساعد لكن مقفولة (بنفس نمط قفل السنتر للمساعد عبر `TeamModeService().isAssistant`)

**Checkpoint**: مدرس ومساعد بيشوفوا نفس الأرقام، والنسخ القديمة بتتجاهل العمود.

---

## Phase 6: User Story 3 - الشهر الافتراضي لكل مجموعة (Priority: P2)

**Goal**: الشاشات الشاملة تعرض لكل مجموعة شهرها الافتراضي الصح لما المدرس ما يختارش شهر.

**Independent Test**: يوم 12 ومجموعتان (يوم 10 ويوم 15): الكارت الشامل يعرض الأولى بالشهر الجاري والتانية بالشهر الماضي بدون تدخل، ولما يختار شهر بإيده يتطبّق على الاتنين بقاعدة كل واحدة.

### Tests for User Story 3

- [ ] T030 [P] [US3] في `test/billing_period_group_test.dart` (جديد): `defaultCollectionMonthFor(group)` بيوم 10 ويوم 15 ومع مهلة وبـ`null` (مطابقة `defaultCollectionMonth()` بالظبط) وحصة ومؤخّر

### Implementation for User Story 3

- [ ] T031 [US3] في `lib/utils/billing_period.dart`: ضيف `defaultCollectionMonthFor(Group? group)` بنفس منطق `defaultCollectionMonth()` لكن بيوم `effectiveBillingDayFor(...)`، وخلّي `defaultCollectionMonth()` كما هي
- [ ] T032 [US3] في `lib/controllers/dashboard_controller.dart` (كارت «دفعات»): ضيف وضع «تلقائي/يدوي» للشهر (حسب [contracts/billing-day-api.md](contracts/billing-day-api.md)): في التلقائي كل مجموعة بشهرها `defaultCollectionMonthFor(group)`، واختيار المدرس لشهر بيحوّل ليدوي بنفس الشهر لكل المجموعات؛ ولو كل المجموعات نفس الشهر ⟹ الواجهة والأرقام مطابقة للحالي، وسطر «حسب كل مجموعة» يظهر بس لما المجموعات مختلفة
- [ ] T033 [P] [US3] في `lib/controllers/report_controller.dart` و`lib/views/reports/reports_page.dart` و`lib/views/reports/payments_report_page.dart`: نفس وضع تلقائي/يدوي
- [ ] T034 [P] [US3] في `lib/services/whatsapp_auto_service.dart` و`lib/views/settings/actions/whatsapp_batch_send.dart` و`lib/views/messages/bulk_send_page.dart`: استبدل `defaultCollectionMonth()` بـ`defaultCollectionMonthFor(group)` لكل مجموعة
- [ ] T035 [P] [US3] في `lib/views/groups/group_details_page.dart` (~425, 730, 1277, 1628, 1727) و`lib/views/students/student_details_page.dart` (~198): استبدل `defaultCollectionMonth()` بـ`defaultCollectionMonthFor(مجموعة الشاشة/الطالب)`
- [ ] T036 [US3] في `test/group_billing_day_breakdown_test.dart`: ضيف حالة الوضع التلقائي (يوم 12، مجموعتان 10 و15) والمجموع الكلي = مجموع المجموعتين

**Checkpoint**: الشاشات الشاملة بتعرض الصح بدون تدخل يدوي.

---

## Phase 7: User Story 5 - الشرح داخل التطبيق (Priority: P3)

**Goal**: مركز المساعدة يشرح الميزة بأسماء حقيقية.

**Independent Test**: اختبارات المساعدة الثلاثة تعدّي.

- [ ] T037 [US5] في `lib/help/help_content.dart` (موضوع `billing_settings`، ~534-550): ضيف خطوة «من **تعديل المجموعة** اختار **يوم نزول المديونية** للمجموعة دي لو ليها يوم تحصيل مختلف عن الإعداد العام» وتلميحة «اليوم الخاص بالمجموعة بيتقدّم على اليوم العام»، وحدّث تلميحة المساعد (السطر ~840) لو لازم
- [ ] T038 [US5] في `lib/help/help_coverage.dart`: تأكد إن مفيش مسار جديد محتاج تسجيل (الخانة جوه شاشة موجودة)، وإلا سجّل المسار
- [ ] T039 [US5] شغّل `flutter test test/help_sync_test.dart test/help_content_test.dart test/help_pages_test.dart` وأصلح أي اسم مش مطابق للحرف مع كود الخانة

---

## Phase 8: Polish & Cross-Cutting

- [ ] T040 [P] `flutter analyze` على `lib/` و`test/` بدون أخطاء جديدة
- [ ] T041 شغّل كل الاختبارات المتأثرة: `flutter test test/billing_day_test.dart test/group_billing_day_*_test.dart test/billing_period_group_test.dart test/dashboard_group_payment_breakdown_test.dart test/group_center_test.dart test/siblings_from_test.dart test/sibling_payment_share_test.dart` ثم الحزمة الكاملة `flutter test`
- [ ] T042 نفّذ سيناريوهات [quickstart.md](quickstart.md) 4 و5 على جهاز (مدرس + مساعد + نسخة قديمة) وسجّل النتيجة
- [ ] T043 مراجعة SC-003: قارن أرقام الرئيسية والتقارير لمدرس بدون أي يوم خاص قبل وبعد (لازم تتطابق)
- [ ] T044 [P] حدّث ذاكرة المشروع بملف `spec-059-group-billing-day.md` وأضف سطر في `MEMORY.md`، وشيل ملف `per-group-billing-day-deferred.md` لما الميزة تنزل
- [ ] T045 جهّز الإصدار (بعد موافقة صريحة): `pubspec.yaml` فوق 4116 وملاحظة في `lib/utils/whats_new.dart` وملف `release_out/notes.md`، ومعاه تعديل `uses-feature` المؤجّل (commit `361a3c6`)، وبعد ما T026 يكون اتنفذ على السيرفر

---

## Dependencies & Execution Order

- **Phase 1** ← **Phase 2 (Foundational)** ← كل القصص.
- **US1 (P1)** و **US2 (P1)**: US2 بتعتمد على T009 (اليوم الفعلي) لكنها ممكن تتوازى مع باقي US1 بعد T005.
- **US4 (P2)**: T024-T026 (السيرفر) مستقلة عن الكود وتتوازى مع US1/US2، ولازم تخلص **قبل الإصدار**. T027-T029 بعد T003.
- **US3 (P2)**: بتعتمد على US2 (T016 `monthLandedFor`) وT031.
- **US5 (P3)**: بعد T011 (عشان اسم الخانة يتثبت).
- **Polish**: بعد كل القصص المطلوبة للإصدار.

### Parallel Opportunities

- بعد Foundational: T008 ∥ T014 ∥ T022 ∥ T023 (اختبارات في ملفات مختلفة).
- T018 ∥ T019 (متحكمين/خدمة مختلفين).
- T024 ∥ T025 ∥ T027 (ملفات مستقلة).
- T033 ∥ T034 ∥ T035 (شاشات مختلفة).

## Implementation Strategy

### MVP (US1 + US2)
1. Phase 1 + 2.
2. US1: اختبار T008 ثم T009-T014. تحقّق: يوم المجموعة بيحكم الحساب في الشاشات الفردية.
3. US2: T015-T021. تحقّق: لا تناقض في الشاشات المجمّعة.
4. **وقّف وجرّب على جهاز** قبل ما تكمل.

### Incremental Delivery
- بعد MVP: US4 (السيرفر والمزامنة) **مطلوبة قبل الإصدار** لأي مدرس عنده مساعد.
- بعدين US3 (الشهر الافتراضي)، ثم US5 (المساعدة)، ثم Polish.
- ممكن الإصدار الأول يخرج بدون US3 لو عدّى الاختبار اليدوي (الشاشات الشاملة هتستخدم الشهر العام مع حساب كل طالب صح بمجموعته)، وتتأجل US3 لإصدار تالي.

## Notes

- أي تعديل في اسم زر/خانة بيتطابق بالحرف مع المساعدة (`help_sync_test`).
- ما بنعدّلش نداء `db` جوه transaction (درس sqflite deadlock): الـALTER في `onUpgrade` زي v44.
- كل مجموعة بلا يوم خاص لازم تفضل بنفس الأرقام (اختبار T008 وT043).
