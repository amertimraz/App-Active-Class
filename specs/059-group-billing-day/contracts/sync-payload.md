# عقد المزامنة والـmigration

## حمولة المجموعة (push/pull)

يتضاف حقل `billing_day` لصف المجموعة في `sync_engine.dart` (مكان `'center'` بالظبط):

```text
push:  'billing_day': payload[COL_GROUP_BILLING_DAY]      // int? ، null مسموح
pull:  COL_GROUP_BILLING_DAY: remote['billing_day']
```

- القيمة `null` معناها «زي الإعدادات العامة»، وبتتزامن زي أي قيمة فاضية.
- فجوة التزامن (نفس الطابع + يوم مختلف + مفيش تعديل محلي معلّق) ⟹ تُطبَّق قيمة السيرفر (نمط `centerGap`، مع دالة `billingDayDiffers` بتتعامل مع null/القيمة).

## Supabase: `supabase/migration_group_billing_day.sql`

```sql
alter table public.groups
  add column if not exists billing_day integer
  check (billing_day is null or billing_day between 1 and 28);
```

- آمن لإعادة التشغيل. **بيتطبّق قبل إصدار التطبيق** (الدفع بيرفض لو العمود ناقص وفريق الفريق بيوقف مزامنة المجموعات).
- التطبيق عبر SSH بدور `supabase_admin` (نمط الـmigrations السابقة).

## Supabase: `supabase/migration_group_billing_day_owner_only.sql`

نمط `guard_group_center` بالظبط:

```sql
create or replace function public.guard_group_billing_day() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if current_setting('role', true) in ('authenticated', 'anon')
     and not public.is_team_owner(new.team_id) then
    if tg_op = 'INSERT' then
      new.billing_day := null;
    elsif new.billing_day is distinct from old.billing_day then
      new.billing_day := old.billing_day;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_group_billing_day on public.groups;
create trigger trg_guard_group_billing_day
  before insert or update of billing_day on public.groups
  for each row execute function public.guard_group_billing_day();
```

- المساعد تعديله بيتجاهل بصمت (مش خطأ)، فطابور رفعه ما يتسمّمش.
- اختبار SQL في `supabase/tests/group_billing_day_owner_only_test.sql`: (1) مالك يعدّل ✓، (2) مساعد تعديل يرجّع القديم ✓، (3) مساعد مجموعة جديدة ⟹ null ✓، (4) check يرفض 0 و29 ✓.

## التوافق مع النسخ القديمة

- نسخة قديمة بتسحب الصف: بتتجاهل العمود الزيادة.
- نسخة قديمة بتدفع الصف: ما بتبعتش `billing_day`، فمفيش تأثير على قيمته على السيرفر (upsert بالأعمدة المرسلة بس).
- جهاز مساعد بنسخة قديمة هيحسب بالعام (FR-012) لحد ما يحدّث.
