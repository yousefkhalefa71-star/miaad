-- End-to-end check of the main student + staff flow.
-- Run on plain Postgres after 00_supabase_stub.sql, the migration and seed.sql.
\set ON_ERROR_STOP 1
insert into auth.users (id, phone) values
  ('11111111-1111-1111-1111-111111111111', '201000000001'),  -- student
  ('22222222-2222-2222-2222-222222222222', '201000000002');  -- owner
insert into public.staff (user_id, role, display_name)
values ('22222222-2222-2222-2222-222222222222', 'owner', 'المالك');

-- ===== as the student =====
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);

select full_name, phone from public.register_profile('طالب تجريبي', 'أكاديمية الشروق');

-- Book Saturday + Monday of the week after next, first stop, 4 PM return.
create temp table t_ctx as
select r.id as route,
       (current_date + ((6 - extract(dow from current_date)::int + 7) % 7) + 14) as week_start,
       (select s.id from public.stops s join public.zones z on z.id = s.zone_id
         order by z.sort_order, s.sort_order limit 1) as stop,
       (select id from public.return_slots where is_main) as slot
  from public.routes r;

create temp table t_order as
select o.* from t_ctx c,
  public.create_order(c.route, c.week_start, jsonb_build_array(
    jsonb_build_object('date', c.week_start,     'stop_id', c.stop, 'return_slot_id', c.slot),
    jsonb_build_object('date', c.week_start + 2, 'stop_id', c.stop, 'return_slot_id', c.slot))) o;
select status, total_amount, reference_code is not null as has_code from t_order;

create temp table t_pay as
select p.* from t_order o, public.submit_payment(o.id, 'instapay', 'TX-12345') p;
select o.status from public.orders o join t_order t using (id);

-- student must NOT be able to confirm their own payment
do $$ begin
  perform public.confirm_payment((select id from t_pay));
  raise exception 'SECURITY: student confirmed own payment';
exception when others then
  if sqlerrm like 'SECURITY%' then raise; end if;
  raise notice 'ok: student blocked from confirm_payment (%)', sqlerrm;
end $$;
-- student must not see other tables' admin data
select count(*) as staff_rows_visible_to_student from public.staff;

-- ===== as the owner =====
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
select status from public.confirm_payment((select id from t_pay));
select o.status from public.orders o join t_order t using (id);

-- ===== student cancels one day (before cutoff) =====
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
select status from public.cancel_booking(
  (select b.id from public.bookings b join t_order t on t.id = b.order_id order by service_date limit 1));
reset role;
select r.amount, r.status from public.refunds r join t_order t on t.id = r.order_id;
select action, table_name from public.audit_log order by 1, 2;

-- ===== assistant: the payments screen (cash + transfer review) =====
insert into auth.users (id, phone) values ('33333333-3333-3333-3333-333333333333', '201000000003');
insert into public.staff (user_id, role, display_name)
values ('33333333-3333-3333-3333-333333333333', 'assistant', 'مساعد');

set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
create temp table t_cash as
select o.* from t_ctx c, public.create_order(c.route, c.week_start + 7, jsonb_build_array(
  jsonb_build_object('date', c.week_start + 7, 'stop_id', c.stop, 'return_slot_id', c.slot))) o;
create temp table t_xfer as
select o.* from t_ctx c, public.create_order(c.route, c.week_start + 21, jsonb_build_array(
  jsonb_build_object('date', c.week_start + 21, 'stop_id', c.stop, 'return_slot_id', c.slot))) o;
select status from public.submit_payment((select id from t_xfer), 'wallet', 'W-777');

select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);
-- What the app's staffOrdersAwaitingPayment select sees through RLS.
select o.status, pr.full_name, p.method, p.transaction_ref
  from public.orders o
  join public.profiles pr on pr.id = o.student_id
  left join public.payments p on p.order_id = o.id and p.status = 'submitted'
 where o.status in ('pending_payment', 'payment_submitted')
 order by o.created_at;

do $$ begin
  perform public.record_cash_payment((select id from t_cash), 1);
  raise exception 'BUG: wrong cash amount accepted';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: wrong amount refused (%)', sqlerrm;
end $$;
select status from public.record_cash_payment((select id from t_cash), (select total_amount from t_cash));
select status, rejection_reason from public.reject_payment(
  (select id from public.payments where order_id = (select id from t_xfer) and status = 'submitted'),
  'المبلغ ناقص');
select (select status from public.orders where id = (select id from t_cash)) as cash_order,
       (select status from public.orders where id = (select id from t_xfer)) as rejected_order;
reset role;

-- ===== exception refunds are capped at what was paid =====
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);  -- owner
do $$ begin
  perform public.request_exception_refund((select id from t_cash), null, 100000, 'too much');
  raise exception 'BUG: refund above paid accepted';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: refund above paid refused (%)', sqlerrm;
end $$;
select status, amount from public.request_exception_refund((select id from t_cash), null, 10, 'goodwill');
reset role;

-- ===== student signed in by email: gives a phone at registration =====
insert into auth.users (id, email) values ('55555555-5555-5555-5555-555555555555', 'student@example.com');
set role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', false);
do $$ begin
  perform public.register_profile('طالب بالإيميل', 'الشروق');
  raise exception 'BUG: email student registered without a phone';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: phone required (%)', sqlerrm;
end $$;
do $$ begin
  perform public.register_profile('طالب بالإيميل', 'الشروق', '12345');
  raise exception 'BUG: bad phone accepted';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: bad phone refused (%)', sqlerrm;
end $$;
do $$ begin
  perform public.register_profile('طالب بالإيميل', 'الشروق', '201000000001');  -- another student's number
  raise exception 'BUG: someone else''s phone accepted';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: taken phone refused (%)', sqlerrm;
end $$;
select full_name, phone from public.register_profile('طالب بالإيميل', 'الشروق', '201155550000');
reset role;
