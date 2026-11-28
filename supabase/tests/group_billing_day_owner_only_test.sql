-- supabase/tests/group_billing_day_owner_only_test.sql
-- spec 059 — اختبار: المساعد ما يغيّرش يوم نزول المديونية (تعديل/إنشاء/upsert)، والمالك يقدر،
-- والـcheck بيرفض خارج 1..28. بيتراجع (ROLLBACK).
-- شغّله بعد migration_group_billing_day.sql و migration_group_billing_day_owner_only.sql.
begin;
create temp table _ids (k text primary key, v uuid);
grant select on _ids to authenticated;

do $$
declare u_owner uuid := gen_random_uuid(); u_a uuid := gen_random_uuid(); t uuid; g uuid;
begin
  insert into auth.users (id, raw_user_meta_data) values (u_owner,'{"phone":"b-o"}'),(u_a,'{"phone":"b-a"}');
  insert into public.teams (owner_id) values (u_owner) returning id into t;
  insert into public.team_members (team_id,user_id,is_owner) values (t,u_owner,true);
  insert into public.team_members (team_id,user_id) values (t,u_a);
  insert into public.groups (team_id,origin_device_id,local_id,name,billing_day) values (t,'d',1,'G',10) returning id into g;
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

  -- المساعد يغيّر اليوم → يتجاهل ويفضل 10 (والاسم يتغيّر عادي)
  perform pg_temp.as_user('a');
  update public.groups set billing_day = 20, name = 'G2' where id = g;
  reset role;
  assert (select billing_day from public.groups where id = g) = 10, 'assistant cannot change billing_day';
  assert (select name from public.groups where id = g) = 'G2', 'other fields still update';

  -- المساعد يمسح اليوم → يفضل
  perform pg_temp.as_user('a');
  update public.groups set billing_day = null where id = g;
  reset role;
  assert (select billing_day from public.groups where id = g) = 10, 'assistant cannot clear billing_day';

  -- مجموعة جديدة من المساعد: بدون يوم
  perform pg_temp.as_user('a');
  insert into public.groups (team_id,origin_device_id,local_id,name,billing_day) values (t,'d',2,'NEW',15);
  reset role;
  assert (select billing_day from public.groups where team_id = t and local_id = 2) is null, 'new group by assistant has no billing_day';

  -- upsert (ON CONFLICT) من المساعد: اليوم ما يتمسحش
  perform pg_temp.as_user('a');
  insert into public.groups (team_id,origin_device_id,local_id,name,billing_day) values (t,'d',1,'G3',null)
    on conflict (team_id, origin_device_id, local_id) do update set name = excluded.name, billing_day = excluded.billing_day;
  reset role;
  assert (select billing_day from public.groups where id = g) = 10, 'upsert cannot wipe billing_day';
  assert (select name from public.groups where id = g) = 'G3', 'upsert still updates name';

  -- المالك يغيّر اليوم عادي
  perform pg_temp.as_user('owner');
  update public.groups set billing_day = 25 where id = g;
  reset role;
  assert (select billing_day from public.groups where id = g) = 25, 'owner can change billing_day';

  -- المالك يرجّعه «زي العام» (null)
  perform pg_temp.as_user('owner');
  update public.groups set billing_day = null where id = g;
  reset role;
  assert (select billing_day from public.groups where id = g) is null, 'owner can clear billing_day';

  -- الـcheck بيرفض 0 و29
  ok := false;
  begin update public.groups set billing_day = 0 where id = g; exception when check_violation then ok := true; end;
  assert ok, 'check rejects 0';
  ok := false;
  begin update public.groups set billing_day = 29 where id = g; exception when check_violation then ok := true; end;
  assert ok, 'check rejects 29';
end $$;

rollback;
select 'billing_day guard tests passed' as result;
