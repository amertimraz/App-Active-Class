-- supabase/migration_wa_balance_global.sql
--
-- رصيد رسايل واتساب التلقائي بقى رصيد واحد لكل مدرس مالوش أي علاقة بالشهور: جدول wa_balance
-- (صف واحد للمدرس: الحد المجاني + المستهلك + الرصيد الإضافي). بيحلّ محل wa_quota الشهري
-- (اللي اتنقلت بياناته لـwa_balance واتسمّى wa_quota_monthly_old كنسخة احتياطية).
--
-- wa_quota دلوقتي VIEW فوق wa_balance (security_invoker، المدرس يشوف صفه بس) عشان نسخ التطبيق
-- القديمة اللي بتقرا wa_quota بـ month = الشهر الجاري تفضل تشتغل؛ والنسخة الجديدة بتقرا الصف نفسه.
-- كل الدوال بقت بتشتغل على wa_balance، وwa_ensure_quota_row / wa_rollover_month اتشالوا (مفيش نقل
-- شهري). idempotent. التطبيق:
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_wa_balance_global.sql

begin;

create table if not exists public.wa_balance (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  free_limit integer not null,
  used integer not null default 0,
  extra_balance integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.wa_balance enable row level security;
drop policy if exists wa_balance_select on public.wa_balance;
create policy wa_balance_select on public.wa_balance for select using (owner_id = auth.uid());

revoke all on public.wa_balance from anon, authenticated;
grant select on public.wa_balance to authenticated;
grant all on public.wa_balance to service_role;

-- نقل أحدث رصيد لكل مدرس من الجدول الشهري (لو لسه موجود كجدول).
do $$
begin
  if exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
              where n.nspname = 'public' and c.relname = 'wa_quota' and c.relkind = 'r') then
    insert into public.wa_balance (owner_id, free_limit, used, extra_balance)
    select distinct on (owner_id) owner_id, free_limit, used, extra_balance
      from public.wa_quota order by owner_id, month desc
    on conflict (owner_id) do nothing;
    alter table public.wa_quota rename to wa_quota_monthly_old;
  end if;
end $$;

-- توافق مع نسخ التطبيق القديمة: wa_quota بقت view (month = الشهر الجاري، شكلي بس).
create or replace view public.wa_quota with (security_invoker = true) as
  select owner_id,
         date_trunc('month', now() at time zone 'Africa/Cairo')::date as month,
         free_limit, used, extra_balance
    from public.wa_balance;
revoke all on public.wa_quota from anon, authenticated;
grant select on public.wa_quota to authenticated;
grant select on public.wa_quota to service_role;

drop function if exists public.wa_ensure_quota_row(uuid, date);
drop function if exists public.wa_rollover_month();

-- حجز رسالة: 'free' أو 'extra' أو null (الرصيد خلص).
create or replace function public.wa_reserve_quota(_owner uuid)
returns text language plpgsql security definer set search_path = public as $$
declare _limit integer := public.wa_effective_limit(_owner);
begin
  insert into public.wa_balance (owner_id, free_limit) values (_owner, _limit)
  on conflict (owner_id) do update set free_limit = excluded.free_limit, updated_at = now()
   where public.wa_balance.free_limit is distinct from excluded.free_limit;

  update public.wa_balance set used = used + 1, updated_at = now()
   where owner_id = _owner and used < free_limit;
  if found then return 'free'; end if;

  update public.wa_balance set extra_balance = extra_balance - 1, updated_at = now()
   where owner_id = _owner and extra_balance > 0;
  if found then return 'extra'; end if;

  return null;
end;
$$;

-- رد الحجز لو الرسالة فشلت ولم تُحاسَب.
create or replace function public.wa_release_quota(_owner uuid, _kind text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if _kind = 'free' then
    update public.wa_balance set used = greatest(used - 1, 0), updated_at = now() where owner_id = _owner;
  elsif _kind = 'extra' then
    update public.wa_balance set extra_balance = extra_balance + 1, updated_at = now() where owner_id = _owner;
  end if;
end;
$$;

-- حالة المدرس (للوحة الأدمن) + التفعيل وطلبه.
drop function if exists public.wa_admin_status(uuid);
create or replace function public.wa_admin_status(_owner uuid)
returns table (free_limit integer, used integer, extra_balance integer,
               override_limit integer, paused boolean, enabled boolean,
               activated boolean, requested_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  return query
    select public.wa_effective_limit(_owner),
           coalesce((select b.used from public.wa_balance b where b.owner_id = _owner), 0),
           coalesce((select b.extra_balance from public.wa_balance b where b.owner_id = _owner), 0),
           (select s.free_limit_override from public.wa_teacher_settings s where s.owner_id = _owner),
           coalesce((select s.paused_by_admin from public.wa_teacher_settings s where s.owner_id = _owner), false),
           coalesce((select s.enabled from public.wa_teacher_settings s where s.owner_id = _owner), false),
           coalesce((select s.admin_activated from public.wa_teacher_settings s where s.owner_id = _owner), false),
           (select s.activation_requested_at from public.wa_teacher_settings s where s.owner_id = _owner);
end;
$$;

-- ضبط الحد المجاني (null = الافتراضي) — بيسري فورًا.
create or replace function public.wa_admin_set_limit(_owner uuid, _limit integer)
returns void language plpgsql security definer set search_path = public as $$
begin
  if _limit is not null and _limit < 0 then raise exception 'limit must be >= 0'; end if;
  insert into public.wa_teacher_settings (owner_id, free_limit_override, updated_at)
  values (_owner, _limit, now())
  on conflict (owner_id) do update set free_limit_override = excluded.free_limit_override, updated_at = now();
  update public.wa_balance set free_limit = public.wa_effective_limit(_owner), updated_at = now()
   where owner_id = _owner;
end;
$$;

-- إضافة (أو خصم) رصيد إضافي. الناتج ما يقلش عن صفر.
create or replace function public.wa_admin_add_balance(_owner uuid, _n integer)
returns integer language plpgsql security definer set search_path = public as $$
declare _res integer;
begin
  insert into public.wa_balance (owner_id, free_limit)
  values (_owner, public.wa_effective_limit(_owner))
  on conflict (owner_id) do nothing;
  update public.wa_balance set extra_balance = greatest(extra_balance + _n, 0), updated_at = now()
   where owner_id = _owner
  returning extra_balance into _res;
  return _res;
end;
$$;

-- قايمة كل المدرسين (صفحة «واتساب» في لوحة الأدمن).
create or replace function public.wa_admin_list()
returns table (owner_id uuid, enabled boolean, activated boolean, paused boolean,
               requested_at timestamptz, free_limit integer, used integer,
               extra_balance integer, override_limit integer)
language plpgsql security definer set search_path = public as $$
begin
  return query
    select s.owner_id, s.enabled, s.admin_activated, s.paused_by_admin,
           s.activation_requested_at, public.wa_effective_limit(s.owner_id),
           coalesce(b.used, 0), coalesce(b.extra_balance, 0), s.free_limit_override
      from public.wa_teacher_settings s
      left join public.wa_balance b on b.owner_id = s.owner_id
     order by s.activation_requested_at desc nulls last, s.updated_at desc;
end;
$$;

revoke all on function public.wa_reserve_quota(uuid) from public, anon, authenticated;
revoke all on function public.wa_release_quota(uuid, text) from public, anon, authenticated;
revoke all on function public.wa_admin_status(uuid) from public, anon, authenticated;
revoke all on function public.wa_admin_set_limit(uuid, integer) from public, anon, authenticated;
revoke all on function public.wa_admin_add_balance(uuid, integer) from public, anon, authenticated;
revoke all on function public.wa_admin_list() from public, anon, authenticated;
grant execute on function public.wa_reserve_quota(uuid) to service_role;
grant execute on function public.wa_release_quota(uuid, text) to service_role;
grant execute on function public.wa_admin_status(uuid) to service_role;
grant execute on function public.wa_admin_set_limit(uuid, integer) to service_role;
grant execute on function public.wa_admin_add_balance(uuid, integer) to service_role;
grant execute on function public.wa_admin_list() to service_role;

commit;
