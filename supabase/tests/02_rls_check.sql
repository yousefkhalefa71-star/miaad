-- Security check for the REAL Supabase project: paste into SQL Editor and Run.
-- Acts as a plain student and tries what a student must never do.
-- Everything runs in one transaction that is rolled back: nothing is changed.
--
-- Before running: make a plain student account in the app and put its number
-- below as <number>@phone.miaad.app (e.g. 201000000002@phone.miaad.app). It must NOT be in public.staff.
-- Pass: the last result shows 'كله تمام'. Fail: an error that starts with 'ثغرة'.
begin;

create temp table t_me on commit drop as
select id from auth.users where '201000000002@phone.miaad.app' in (phone, email);  -- the student account

do $$
declare
  v_me uuid := (select id from t_me);
  n int;
begin
  if v_me is null then raise exception 'سجّل دخول برقم الطالب التجريبي من التطبيق الأول'; end if;
  if exists (select 1 from public.staff where user_id = v_me) then
    raise exception 'الرقم ده موظف، استخدم رقم طالب عادي';
  end if;

  perform set_config('request.jwt.claim.sub', v_me::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_me, 'role', 'authenticated')::text, true);
  set local role authenticated;

  select count(*) into n from public.orders where student_id <> v_me;
  if n > 0 then raise exception 'ثغرة: الطالب شايف % حجز لطلاب تانيين', n; end if;
  select count(*) into n from public.profiles where id <> v_me;
  if n > 0 then raise exception 'ثغرة: الطالب شايف بيانات % طالب تاني', n; end if;
  select count(*) into n from public.staff;
  if n > 0 then raise exception 'ثغرة: الطالب شايف جدول الموظفين'; end if;
  select count(*) into n from public.complaints where student_id <> v_me;
  if n > 0 then raise exception 'ثغرة: الطالب شايف % شكوى لطلاب تانيين', n; end if;
  select count(*) into n from public.route_requests where student_id <> v_me;
  if n > 0 then raise exception 'ثغرة: الطالب شايف طلبات خطوط لطلاب تانيين'; end if;
  select count(*) into n from storage.objects
   where bucket_id = 'payment-proofs' and (storage.foldername(name))[1] <> v_me::text;
  if n > 0 then raise exception 'ثغرة: الطالب شايف % صورة تحويل لطلاب تانيين', n; end if;
  select count(*) into n from public.day_fleet;
  if n > 0 then raise exception 'ثغرة: الطالب شايف خطة العربيات'; end if;
  select count(*) into n from public.audit_log;
  if n > 0 then raise exception 'ثغرة: الطالب شايف سجل العمليات'; end if;
  begin
    select count(*) into n from public.push_tokens;
    raise exception 'ثغرة: الطالب شايف أجهزة الطلاب';
  exception when insufficient_privilege then null;
  end;
  select count(*) into n from public.notifications where student_id <> v_me;
  if n > 0 then raise exception 'ثغرة: الطالب شايف إشعارات طلاب تانيين'; end if;
  begin
    insert into public.notifications (student_id, kind, title, body) values (v_me, 'x', 'x', 'x');
    raise exception 'ثغرة: الطالب كتب إشعار';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.price_rules (route_id, price_per_day, effective_from)
    select id, 1, current_date from public.routes limit 1;
    raise exception 'ثغرة: الطالب غيّر السعر';
  exception when insufficient_privilege then null;  -- refused, as it should be
  end;

  begin
    insert into public.staff (user_id, role, display_name) values (v_me, 'owner', 'x');
    raise exception 'ثغرة: الطالب خلّى نفسه مالك';
  exception when insufficient_privilege then null;
  end;

  begin
    update public.orders set status = 'paid' where student_id = v_me;
    get diagnostics n = row_count;
    if n > 0 then raise exception 'ثغرة: الطالب علّم حجزه إنه مدفوع'; end if;
  exception when insufficient_privilege then null;
  end;

  begin
    perform public.confirm_payment(gen_random_uuid());
    raise exception 'ثغرة: الطالب أكّد دفع';
  exception when others then
    if sqlerrm like 'ثغرة%' then raise; end if;
  end;
end $$;

select 'كله تمام: الطالب ممنوع من بيانات غيره ومن شغل الإدارة' as result;
rollback;
