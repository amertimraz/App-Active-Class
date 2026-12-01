-- supabase/migration_group_session_package_owner_only.sql
--
-- spec 060 — إعدادات باقة الحصص (عدد الحصص + تاريخ البداية) للمدرس (المالك) بس: المساعد ما يغيّرهمش
-- ولا يحدد لمجموعة جديدة، حتى لو نسخة تطبيقه قديمة. بدل ما نرفض الكتابة (وده كان يسمّم طابور رفع
-- المساعد) بنتجاهل القيمة بصمت: تعديل → بيرجع للقيمة القديمة، مجموعة جديدة → بدون. باقي تعديل
-- المجموعة بيعدّي عادي، وجهاز المساعد بيسحب القيم الصح من السيرفر.
--
-- نفس نمط migration_group_billing_day_owner_only.sql. الأدوار اللي بتجي من التطبيق
-- (authenticated/anon) بس بتتفحص؛ الأدمن مش متأثر. idempotent.
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_group_session_package_owner_only.sql

begin;

create or replace function public.guard_group_session_package() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if current_setting('role', true) in ('authenticated', 'anon')
     and not public.is_team_owner(new.team_id) then
    if tg_op = 'INSERT' then
      new.package_sessions := null;
      new.package_start_date := null;
    else
      if new.package_sessions is distinct from old.package_sessions then
        new.package_sessions := old.package_sessions;
      end if;
      if new.package_start_date is distinct from old.package_start_date then
        new.package_start_date := old.package_start_date;
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_group_session_package on public.groups;
create trigger trg_guard_group_session_package
  before insert or update of package_sessions, package_start_date on public.groups
  for each row execute function public.guard_group_session_package();

commit;
