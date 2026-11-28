-- supabase/migration_group_billing_day.sql
--
-- spec 059 — يوم نزول المديونية الخاص بالمجموعة (groups.billing_day): رقم من 1 لـ28،
-- أو null = «زي الإعدادات العامة». مُزامَن عبر الفريق زي center/whatsapp_link.
--
-- ⚠️ لازم يتطبّق على السيرفر **قبل** إصدار التطبيق اللي فيه الحقل ده: التطبيق
-- بيبعت العمود 'billing_day' مع كل مجموعة، ولو العمود مش موجود هيرفض Supabase الدفع
-- (فريق وضع الفريق بيوقف مزامنة المجموعات لحد ما يتطبّق).
--
-- آمن لإعادة التشغيل (if not exists). التطبيق عبر SSH بدور supabase_admin:
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_group_billing_day.sql

alter table public.groups
  add column if not exists billing_day integer;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'groups_billing_day_range'
      and conrelid = 'public.groups'::regclass
  ) then
    alter table public.groups
      add constraint groups_billing_day_range
      check (billing_day is null or billing_day between 1 and 28);
  end if;
end $$;
