-- supabase/migration_group_session_package.sql
--
-- spec 060 — باقة الحصص للمجموعة: عدد حصص الباقة (groups.package_sessions، 1..60) وتاريخ بدايتها
-- (groups.package_start_date). نوع التسعير نفسه بيتخزّن في العمود الموجود pricing_type
-- (القيمة الجديدة 'package' — العمود text من غير check). null = مجموعة مش باقة.
--
-- ⚠️ لازم يتطبّق على السيرفر **قبل** إصدار التطبيق اللي فيه الحقول دي: التطبيق بيبعت
-- 'package_sessions' و'package_start_date' مع كل مجموعة، ولو العمودين مش موجودين هيرفض
-- Supabase الدفع (وضع الفريق بيوقف مزامنة المجموعات لحد ما يتطبّق).
--
-- آمن لإعادة التشغيل (if not exists). التطبيق عبر SSH بدور supabase_admin:
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_group_session_package.sql

alter table public.groups
  add column if not exists package_sessions integer,
  add column if not exists package_start_date date;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'groups_package_sessions_range'
      and conrelid = 'public.groups'::regclass
  ) then
    alter table public.groups
      add constraint groups_package_sessions_range
      check (package_sessions is null or package_sessions between 1 and 60);
  end if;
end $$;
