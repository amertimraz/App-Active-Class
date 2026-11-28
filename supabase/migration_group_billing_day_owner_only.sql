-- supabase/migration_group_billing_day_owner_only.sql
--
-- spec 059 — يوم نزول المديونية للمدرس (المالك) بس: المساعد ما يغيّرش يوم مجموعة ولا
-- يحدد يوم لمجموعة جديدة، حتى لو نسخة تطبيقه قديمة. بدل ما نرفض الكتابة (وده كان يسمّم
-- طابور رفع المساعد) بنتجاهل القيمة بصمت: تعديل → بيرجع للقيمة القديمة، مجموعة جديدة →
-- بدون يوم. باقي تعديل المجموعة بيعدّي عادي، وجهاز المساعد بيسحب اليوم الصح من السيرفر.
--
-- نفس نمط migration_group_center_owner_only.sql. الأدوار اللي بتجي من التطبيق
-- (authenticated/anon) بس بتتفحص؛ الأدمن مش متأثر. idempotent.
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_group_billing_day_owner_only.sql

begin;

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

commit;
