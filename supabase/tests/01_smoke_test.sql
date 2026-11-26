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
