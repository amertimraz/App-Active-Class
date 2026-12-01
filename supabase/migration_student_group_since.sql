-- supabase/migration_student_group_since.sql
--
-- spec 060 — students.group_since: تاريخ انضمام الطالب لمجموعته الحالية (بيتحدد عند النقل).
-- حضوره قبل التاريخ ده ما بيتعدّش من أيام حصص المجموعة الجديدة (باقة الحصص). null = من البداية.
--
-- ⚠️ لازم يتطبّق **قبل** إصدار التطبيق اللي فيه الحقل (التطبيق بيبعت 'group_since' لما يتحدد).
-- آمن لإعادة التشغيل. التطبيق عبر SSH:
--   ssh -i ~/.ssh/ovh_key root@active-class.online \
--     'docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1' \
--     < supabase/migration_student_group_since.sql

alter table public.students
  add column if not exists group_since date;
