-- supabase/migration_wa_lifetime_balance.sql
--
-- رصيد واتساب التلقائي بقى «رصيد» مش «حصة شهرية»: اللي استُهلك والرصيد الإضافي بيفضلوا معاك من شهر
-- للتاني، من غير ما يتصفّروا أول الشهر (كان كل شهر صف جديد بـused = 0 و extra_balance = 0).
--
-- الفكرة: صف الشهر الجاري في wa_quota بيتولّد دايمًا كنسخة من آخر صف قبله (used و extra_balance
-- بيتنقلوا زي ما هم)، والحد (free_limit) بيتحدّث من الإعداد الفعلي للمدرس. فالصف ده بقى هو الرصيد
-- التراكمي. التطبيق ولوحة الأدمن بيقروا نفس الجدول/الدوال زي ما هم من غير أي تعديل.
--
-- wa_rollover_month(): بتنقل الرصيد لأي مدرس ماله صف في الشهر الجاري (بتتنده كل ساعة من cron على
-- السيرفر، وكمان بتتنده لحظيًا من الدوال لو الصف ناقص، فالرصيد صح حتى لو الـcron وقف).
-- idempotent. التطبيق:
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_wa_lifetime_balance.sql

begin;

-- صف الشهر ده للمدرس، منقول من آخر صف قبله (لو موجود).
create or replace function public.wa_ensure_quota_row(_owner uuid, _month date)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.wa_quota (owner_id, month, free_limit, used, extra_balance)
  select _owner, _month, public.wa_effective_limit(_owner),
         coalesce(p.used, 0), coalesce(p.extra_balance, 0)
    from (select 1) d
    left join lateral (
      select q.used, q.extra_balance from public.wa_quota q
       where q.owner_id = _owner and q.month < _month
       order by q.month desc limit 1
    ) p on true
  on conflict (owner_id, month) do nothing;
end;
$$;

-- نقل الرصيد لكل مدرس ماله صف في الشهر الجاري (يتنده من cron كل ساعة).
create or replace function public.wa_rollover_month()
returns integer language plpgsql security definer set search_path = public as $$
declare
  _month date := date_trunc('month', now() at time zone 'Africa/Cairo')::date;
  _o uuid;
  _n integer := 0;
begin
  for _o in
    select distinct q.owner_id from public.wa_quota q
     where q.month < _month
       and not exists (select 1 from public.wa_quota c where c.owner_id = q.owner_id and c.month = _month)
  loop
    perform public.wa_ensure_quota_row(_o, _month);
    _n := _n + 1;
  end loop;
  return _n;
end;
$$;

-- حجز رسالة: نفس المنطق، لكن الصف بيتولّد من الشهر اللي قبله (الرصيد تراكمي).
create or replace function public.wa_reserve_quota(_owner uuid)
returns text language plpgsql security definer set search_path = public as $$
declare
  _month date := date_trunc('month', now() at time zone 'Africa/Cairo')::date;
  _limit integer := public.wa_effective_limit(_owner);
begin
  perform public.wa_ensure_quota_row(_owner, _month);
  update public.wa_quota set free_limit = _limit
   where owner_id = _owner and month = _month and free_limit is distinct from _limit;

  update public.wa_quota set used = used + 1
   where owner_id = _owner and month = _month and used < free_limit;
  if found then return 'free'; end if;

  update public.wa_quota set extra_balance = extra_balance - 1
   where owner_id = _owner and month = _month and extra_balance > 0;
  if found then return 'extra'; end if;

  return null;
end;
$$;

-- حالة المدرس (للوحة الأدمن) + التفعيل وطلبه: الرصيد التراكمي.
drop function if exists public.wa_admin_status(uuid);
create or replace function public.wa_admin_status(_owner uuid)
returns table (free_limit integer, used integer, extra_balance integer,
               override_limit integer, paused boolean, enabled boolean,
               activated boolean, requested_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare _month date := date_trunc('month', now() at time zone 'Africa/Cairo')::date;
begin
  -- مدرس ليه تاريخ في الجدول بس بيتنقل له الرصيد؛ اللي ماله تاريخ بيفضل صفر من غير صف.
  if exists (select 1 from public.wa_quota q where q.owner_id = _owner) then
    perform public.wa_ensure_quota_row(_owner, _month);
  end if;
  return query
    select public.wa_effective_limit(_owner),
           coalesce((select q.used from public.wa_quota q where q.owner_id = _owner and q.month = _month), 0),
           coalesce((select q.extra_balance from public.wa_quota q where q.owner_id = _owner and q.month = _month), 0),
           (select s.free_limit_override from public.wa_teacher_settings s where s.owner_id = _owner),
           coalesce((select s.paused_by_admin from public.wa_teacher_settings s where s.owner_id = _owner), false),
           coalesce((select s.enabled from public.wa_teacher_settings s where s.owner_id = _owner), false),
           coalesce((select s.admin_activated from public.wa_teacher_settings s where s.owner_id = _owner), false),
           (select s.activation_requested_at from public.wa_teacher_settings s where s.owner_id = _owner);
end;
$$;

-- قايمة كل المدرسين (صفحة «واتساب» في لوحة الأدمن): بتنقل الرصيد الأول عشان الأرقام تراكمية.
create or replace function public.wa_admin_list()
returns table (owner_id uuid, enabled boolean, activated boolean, paused boolean,
               requested_at timestamptz, free_limit integer, used integer,
               extra_balance integer, override_limit integer)
language plpgsql security definer set search_path = public as $$
declare _month date := date_trunc('month', now() at time zone 'Africa/Cairo')::date;
begin
  perform public.wa_rollover_month();
  return query
    select s.owner_id, s.enabled, s.admin_activated, s.paused_by_admin,
           s.activation_requested_at, public.wa_effective_limit(s.owner_id),
           coalesce(q.used, 0), coalesce(q.extra_balance, 0), s.free_limit_override
      from public.wa_teacher_settings s
      left join public.wa_quota q on q.owner_id = s.owner_id and q.month = _month
     order by s.activation_requested_at desc nulls last, s.updated_at desc;
end;
$$;

-- إضافة (أو خصم) رصيد إضافي: بيفضل معاك من شهر للتاني. الناتج ما يقلش عن صفر.
create or replace function public.wa_admin_add_balance(_owner uuid, _n integer)
returns integer language plpgsql security definer set search_path = public as $$
declare
  _month date := date_trunc('month', now() at time zone 'Africa/Cairo')::date;
  _res integer;
begin
  perform public.wa_ensure_quota_row(_owner, _month);
  update public.wa_quota set extra_balance = greatest(extra_balance + _n, 0)
   where owner_id = _owner and month = _month
  returning extra_balance into _res;
  return _res;
end;
$$;

revoke all on function public.wa_ensure_quota_row(uuid, date) from public, anon, authenticated;
revoke all on function public.wa_rollover_month() from public, anon, authenticated;
revoke all on function public.wa_admin_status(uuid) from public, anon, authenticated;
revoke all on function public.wa_admin_list() from public, anon, authenticated;
grant execute on function public.wa_admin_status(uuid) to service_role;
grant execute on function public.wa_admin_list() to service_role;
grant execute on function public.wa_rollover_month() to service_role;
grant execute on function public.wa_ensure_quota_row(uuid, date) to service_role;

commit;
