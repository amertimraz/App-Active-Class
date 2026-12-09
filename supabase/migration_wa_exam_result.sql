-- supabase/migration_wa_exam_result.sql
--
-- spec 061 — نوع رسالة جديد «درجة الامتحان» (exam_result) في الإرسال التلقائي.
-- بيوسّع check على wa_outbox.kind، وبيضيف المفتاح للافتراضي في wa_teacher_settings.kinds
-- (الـ worker بيعتبر المفتاح الناقص = شغّال، فالصفوف القديمة مش محتاجة تحديث).
-- idempotent — شغّله على الـ VPS قبل ما تحديث التطبيق يوصل للمدرسين:
--   docker exec -i active-class-auth-db-1 psql -U supabase_admin -d postgres \
--     -v ON_ERROR_STOP=1 < supabase/migration_wa_exam_result.sql

do $$
declare _con text;
begin
  for _con in
    select conname from pg_constraint
     where conrelid = 'public.wa_outbox'::regclass and contype = 'c'
       and pg_get_constraintdef(oid) like '%kind%'
  loop
    execute format('alter table public.wa_outbox drop constraint %I', _con);
  end loop;
  alter table public.wa_outbox
    add constraint wa_outbox_kind_check
    check (kind in ('absence','late_payment','receipt','exam_result','test'));
end $$;

alter table public.wa_teacher_settings
  alter column kinds set default
  '{"absence":true,"late_payment":true,"receipt":true,"exam_result":true}';
