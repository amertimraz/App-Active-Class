-- supabase/tests/group_session_package_owner_only_test.sql
-- spec 060 — اختبار: المساعد ما يغيّرش عدد حصص الباقة ولا تاريخ بدايتها (تعديل/إنشاء)، والمالك يقدر،
-- والـcheck بيرفض خارج 1..60. بيتراجع (ROLLBACK).
-- شغّله بعد migration_group_session_package.sql و migration_group_session_package_owner_only.sql.
begin;
create temp table _ids (k text primary key, v uuid);
grant select on _ids to authenticated;

do $$
declare u_owner uuid := gen_random_uuid(); u_a uuid := gen_random_uuid(); t uuid; g uuid;
begin
  insert into auth.users (id, raw_user_meta_data) values (u_owner,'{"phone":"p-o"}'),(u_a,'{"phone":"p-a"}');
  insert into public.teams (owner_id) values (u_owner) returning id into t;
  insert into public.team_members (team_id,user_id,is_owner) values (t,u_owner,true);
  insert into public.team_members (team_id,user_id) values (t,u_a);
  insert into public.groups (team_id,origin_device_id,local_id,name,pricing_type,package_sessions,package_start_date)
    values (t,'d',1,'G','package',8,'2026-08-14') returning id into g;
  insert into _ids values ('t',t),('owner',u_owner),('a',u_a),('g',g);
end $$;

create or replace function pg_temp.as_user(_k text) returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', (select v::text from _ids where k = _k), true);
  execute 'set local role authenticated';
end $$;

do $$
declare t uuid; g uuid; ok boolean;
begin
  select v into t from _ids where k='t'; select v into g from _ids where k='g';

  -- المساعد يغيّر العدد والتاريخ → يتجاهل (والاسم يتغيّر عادي)
  perform pg_temp.as_user('a');
  update public.groups set package_sessions = 12, package_start_date = '2026-12-01', name = 'G2' where id = g;
  reset role;
  assert (select package_sessions from public.groups where id = g) = 8, 'assistant cannot change package_sessions';
  assert (select package_start_date from public.groups where id = g) = date '2026-08-14', 'assistant cannot change package_start_date';
  assert (select name from public.groups where id = g) = 'G2', 'other fields still update';

  -- المساعد يمسحهم → يفضلوا
  perform pg_temp.as_user('a');
  update public.groups set package_sessions = null, package_start_date = null where id = g;
  reset role;
  assert (select package_sessions from public.groups where id = g) = 8, 'assistant cannot clear package_sessions';
  assert (select package_start_date from public.groups where id = g) is not null, 'assistant cannot clear package_start_date';

  -- مجموعة جديدة من المساعد: بدون إعدادات باقة
  perform pg_temp.as_user('a');
  insert into public.groups (team_id,origin_device_id,local_id,name,package_sessions,package_start_date) values (t,'d',2,'NEW',8,'2026-09-01');
  reset role;
  assert (select package_sessions from public.groups where team_id = t and local_id = 2) is null, 'new group by assistant has no package_sessions';
  assert (select package_start_date from public.groups where team_id = t and local_id = 2) is null, 'new group by assistant has no package_start_date';

  -- المالك يغيّر عادي
  perform pg_temp.as_user('owner');
  update public.groups set package_sessions = 12, package_start_date = '2026-12-01' where id = g;
  reset role;
  assert (select package_sessions from public.groups where id = g) = 12, 'owner can change package_sessions';
  assert (select package_start_date from public.groups where id = g) = date '2026-12-01', 'owner can change package_start_date';

  -- الـcheck بيرفض 0 و61
  ok := false;
  begin update public.groups set package_sessions = 0 where id = g; exception when check_violation then ok := true; end;
  assert ok, 'check rejects 0';
  ok := false;
  begin update public.groups set package_sessions = 61 where id = g; exception when check_violation then ok := true; end;
  assert ok, 'check rejects 61';
end $$;

rollback;
select 'package guard tests passed' as result;
