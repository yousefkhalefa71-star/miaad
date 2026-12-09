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

-- a code instead of a screenshot is refused
do $$ begin
  perform public.submit_payment((select id from t_order), 'instapay', 'TX-12345');
  raise exception 'BUG: payment without a screenshot';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: proof required (%)', sqlerrm;
end $$;
-- the screenshot can't go in someone else's folder
do $$ begin
  insert into storage.objects (bucket_id, name) values ('payment-proofs', '22222222-2222-2222-2222-222222222222/x/a.jpg');
  raise exception 'BUG: uploaded into another folder';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: foreign folder refused (%)', sqlerrm;
end $$;
insert into storage.objects (bucket_id, name)
select 'payment-proofs', '11111111-1111-1111-1111-111111111111/' || id || '/1.jpg' from t_order;
create temp table t_pay as
select p.* from t_order o,
  public.submit_payment(o.id, 'instapay', '11111111-1111-1111-1111-111111111111/' || o.id || '/1.jpg') p;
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
insert into storage.objects (bucket_id, name)
select 'payment-proofs', '11111111-1111-1111-1111-111111111111/' || id || '/1.jpg' from t_xfer;
select status from public.submit_payment((select id from t_xfer), 'wallet',
  '11111111-1111-1111-1111-111111111111/' || (select id from t_xfer) || '/1.jpg');
insert into storage.objects (bucket_id, name)
select 'payment-proofs', '11111111-1111-1111-1111-111111111111/' || id || '/1.jpg' from t_cash;
select status from public.submit_payment((select id from t_cash), 'instapay',
  '11111111-1111-1111-1111-111111111111/' || (select id from t_cash) || '/1.jpg');

select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);
-- What the app's staffOrdersAwaitingPayment select sees through RLS.
select o.status, pr.full_name, p.method, p.proof_path is not null as has_proof
  from public.orders o
  join public.profiles pr on pr.id = o.student_id
  left join public.payments p on p.order_id = o.id and p.status = 'submitted'
 where o.status in ('pending_payment', 'payment_submitted')
 order by o.created_at;

do $$ begin
  if to_regprocedure('public.record_cash_payment(uuid, numeric)') is not null then raise exception 'BUG: cash still possible'; end if;
  raise notice 'ok: no cash payments';
end $$;
select status from public.confirm_payment((select id from public.payments where order_id = (select id from t_cash) and status = 'submitted'));
select status, rejection_reason from public.reject_payment(
  (select id from public.payments where order_id = (select id from t_xfer) and status = 'submitted'),
  'المبلغ ناقص');
select (select status from public.orders where id = (select id from t_cash)) as cash_order,
       (select status from public.orders where id = (select id from t_xfer)) as rejected_order;
reset role;
do $$ begin
  if not exists (select 1 from public.notifications where student_id = '11111111-1111-1111-1111-111111111111' and kind = 'paid')
    then raise exception 'BUG: no paid notification'; end if;
  if not exists (select 1 from public.notifications where kind = 'payment_rejected' and body like '%المبلغ ناقص%')
    then raise exception 'BUG: no rejection notification'; end if;
  if private.arabic_clock('23:30') <> '١١:٣٠ م' or private.arabic_clock('08:05') <> '٨:٠٥ ص' then raise exception 'BUG: clock'; end if;
  if private.weekly_reminder((date '2027-02-04' + time '20:00') at time zone 'Africa/Cairo') <> 0 then raise exception 'BUG: reminder at 20:00'; end if;
  if private.weekly_reminder((date '2027-02-05' + time '21:00') at time zone 'Africa/Cairo') <> 0 then raise exception 'BUG: reminder on Friday'; end if;
  -- Wednesday 21:00: only students who booked and haven't paid hear about it.
  if private.weekly_reminder(((select week_start from t_xfer) - 3 + time '21:00') at time zone 'Africa/Cairo') = 0
    then raise exception 'BUG: no Wednesday reminder'; end if;
  if exists (select 1 from public.notifications where kind = 'reminder' and title not like 'ادفع%')
    then raise exception 'BUG: Wednesday reminder to students without a booking'; end if;
  -- 21:00 on the Thursday before a week with an unpaid order: reminders go out, once.
  if private.weekly_reminder(((select week_start from t_xfer) - 2 + time '21:00') at time zone 'Africa/Cairo') = 0
    then raise exception 'BUG: no reminder'; end if;
  if not exists (select 1 from public.notifications where kind = 'reminder' and title like 'ادفع%')
    then raise exception 'BUG: unpaid student not reminded'; end if;
  if private.weekly_reminder(((select week_start from t_xfer) - 2 + time '21:00') at time zone 'Africa/Cairo') <> 0
    then raise exception 'BUG: reminder sent twice'; end if;
  raise notice 'ok: notifications';
end $$;
-- A transfer rejected after the deadline leaves two hours to send a new one.
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
create temp table t_grace as
select o.* from t_ctx c, public.create_order(c.route, c.week_start + 28, jsonb_build_array(
  jsonb_build_object('date', c.week_start + 28, 'stop_id', c.stop, 'return_slot_id', c.slot))) o;
insert into storage.objects (bucket_id, name)
select 'payment-proofs', '11111111-1111-1111-1111-111111111111/' || id || '/1.jpg' from t_grace;
select status from public.submit_payment((select id from t_grace), 'wallet',
  '11111111-1111-1111-1111-111111111111/' || (select id from t_grace) || '/1.jpg');
reset role;
update public.orders set pay_by = now() - interval '1 minute' where id = (select id from t_grace);
set role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);
select status from public.reject_payment(
  (select id from public.payments where order_id = (select id from t_grace) and status = 'submitted'), 'الصورة مش واضحة');
reset role;
do $$ begin
  if (select status from public.orders where id = (select id from t_grace)) <> 'pending_payment'
     or (select pay_by from public.orders where id = (select id from t_grace)) not between now() + interval '119 minutes' and now() + interval '2 hours'
    then raise exception 'BUG: no grace after a late rejection'; end if;
  if private.cancel_unpaid_orders() <> 0 and (select status from public.orders where id = (select id from t_grace)) = 'cancelled'
    then raise exception 'BUG: cancelled during the grace'; end if;
  if not exists (select 1 from public.notifications where kind = 'payment_rejected' and body like '%مش واضحة%' and body not like '%القفل%')
    then raise exception 'BUG: rejection message without the new time'; end if;
  raise notice 'ok: grace after a late rejection';
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
select public.mark_notifications_read();
do $$ begin
  if exists (select 1 from public.notifications where read_at is null) then raise exception 'BUG: still unread'; end if;
  raise notice 'ok: notifications read';
end $$;
-- Phone notifications: a student saves this browser's token; another student signing in on it takes it over.
select public.save_push_token('fcm-token-for-tests-0000000001');
do $$ begin
  perform public.save_push_token('short');
  raise exception 'BUG: bad token accepted';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: bad token refused (%)', sqlerrm;
end $$;
reset role;
do $$ begin
  if (select student_id from public.push_tokens where token = 'fcm-token-for-tests-0000000001') <> '11111111-1111-1111-1111-111111111111'
    then raise exception 'BUG: token not saved'; end if;
  perform private.notify('11111111-1111-1111-1111-111111111111', 'test', 'تجربة', 'تجربة');  -- trigger must not fail without pg_net
  raise notice 'ok: push token';
end $$;
set role authenticated;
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

-- ===== student signed up with mobile + password (internal email, no phone on the account) =====
insert into auth.users (id, email) values
  ('55555555-5555-5555-5555-555555555555', '201155550000@phone.miaad.app'),
  ('66666666-6666-6666-6666-666666666666', 'someone@gmail.com'),
  ('77777777-7777-7777-7777-777777777777', '201000000001@phone.miaad.app');  -- number already used
set role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', false);
select full_name, phone from public.register_profile('طالب بالباسورد', 'الشروق');
select set_config('request.jwt.claim.sub', '66666666-6666-6666-6666-666666666666', false);
do $$ begin
  perform public.register_profile('حد تاني', 'الشروق');
  raise exception 'BUG: profile without a phone';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: phone required (%)', sqlerrm;
end $$;
select set_config('request.jwt.claim.sub', '77777777-7777-7777-7777-777777777777', false);
do $$ begin
  perform public.register_profile('حد تاني', 'الشروق');
  raise exception 'BUG: same phone twice';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: taken phone refused (%)', sqlerrm;
end $$;
reset role;

-- ===== students delete their own account =====
insert into auth.users (id, email) values ('88888888-8888-8888-8888-888888888888', '201288880000@phone.miaad.app');
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);  -- has upcoming bookings
do $$ begin
  perform public.delete_my_account();
  raise exception 'BUG: deleted with upcoming bookings';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: delete refused (%)', sqlerrm;
end $$;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', false);  -- has a complaint
insert into public.complaints (body) values ('العربية اتأخرت نص ساعة');
insert into public.route_requests (destination, area) values ('جامعة عين شمس', 'مدينة نصر');
select public.save_push_token('fcm-token-for-tests-0000000055');
select public.delete_my_account();
select set_config('request.jwt.claim.sub', '88888888-8888-8888-8888-888888888888', false);  -- nothing on record
select public.register_profile('طالب هيمشي', 'الشروق');
select public.delete_my_account();
reset role;
do $$ begin
  if exists (select 1 from auth.users where id = '88888888-8888-8888-8888-888888888888') then
    raise exception 'BUG: clean account not deleted'; end if;
  if (select full_name || phone from public.profiles where id = '55555555-5555-5555-5555-555555555555')
     <> 'حساب محذوفdeleted-55555555-5555-5555-5555-555555555555' then raise exception 'BUG: not anonymized'; end if;
  if exists (select 1 from auth.users where email = '201155550000@phone.miaad.app') then
    raise exception 'BUG: number not freed'; end if;
  if exists (select 1 from public.push_tokens where student_id = '55555555-5555-5555-5555-555555555555')
     or (select university from public.profiles where id = '55555555-5555-5555-5555-555555555555') <> 'محذوف' then
    raise exception 'BUG: device or university kept'; end if;
  if exists (select 1 from public.route_requests where student_id = '55555555-5555-5555-5555-555555555555') then
    raise exception 'BUG: route request kept'; end if;
  raise notice 'ok: account deletion';
end $$;

-- ===== managers edit pickup points =====
insert into auth.users (id, email) values ('99999999-9999-9999-9999-999999999999', '201299990000@phone.miaad.app');
insert into public.staff (user_id, role, display_name) values ('99999999-9999-9999-9999-999999999999', 'assistant', 'مساعد');
create temp table t_points as
select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'departure', to_char(z.departure_time, 'HH24:MI'), 'is_start', z.is_start)
                 order by z.sort_order) as pts
  from public.stops s join public.zones z on z.id = s.zone_id where s.is_active and z.is_active;
grant select on t_points to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);  -- assistant
do $$ begin
  perform public.save_pickup_points((select pts from t_points));
  raise exception 'BUG: assistant edited stops';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: assistant refused (%)', sqlerrm;
end $$;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);  -- owner
do $$ begin  -- dropping every point the student booked on is refused
  perform public.save_pickup_points('[{"id": null, "name": "نقطة جديدة", "departure": "07:30", "is_start": true}]');
  raise exception 'BUG: removed a booked stop';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: booked stop kept (%)', sqlerrm;
end $$;
do $$ begin
  perform public.save_pickup_points(jsonb_set((select pts from t_points), '{0,departure}', '"25:00"'));
  raise exception 'BUG: bad time accepted';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: bad time refused (%)', sqlerrm;
end $$;
-- move the first point to the end at 08:30 and add one in front
select public.save_pickup_points(
  jsonb_build_array(jsonb_build_object('id', null, 'name', 'قليوب', 'departure', '07:50'))
  || ((select pts from t_points) - 0)
  || jsonb_set((select pts from t_points) -> 0, '{departure}', '"08:30"'));
reset role;
do $$ begin
  if (select string_agg(z.name || ' ' || to_char(z.departure_time, 'HH24:MI') || ' ' || s.name, ' | ' order by z.sort_order)
        from public.zones z join public.stops s on s.zone_id = z.id where z.is_active and s.is_active)
     <> 'المحطة ١ 07:50 قليوب | المحطة ٢ 08:05 المرور | المحطة ٣ 08:10 الطبالين | المحطة ٤ 08:20 كفر الشوبك | المحطة ٥ 08:30 شبين القناطر — بجوار المحكمة'
  then raise exception 'BUG: points not saved in order'; end if;
  if not exists (select 1 from public.audit_log where table_name = 'zones') then raise exception 'BUG: no audit'; end if;
  raise notice 'ok: pickup points saved';
end $$;
-- A booked stop that was already hidden (left from an older list) doesn't block saving.
update public.stops set is_active = false where id = (select stop from t_ctx);
set role authenticated;
select public.save_pickup_points((
  select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'departure', to_char(z.departure_time, 'HH24:MI'),
                   'is_start', z.sort_order = 1) order by z.sort_order)
    from public.stops s join public.zones z on z.id = s.zone_id where s.is_active and z.is_active));
reset role;
do $$ begin raise notice 'ok: hidden booked stop ignored'; end $$;

-- ===== real values, no placeholders =====
do $$ begin
  if (select price_per_day from public.price_rules order by effective_from desc limit 1) <> 110 then raise exception 'BUG: price'; end if;
  if exists (select 1 from public.operators where name like '%تجريبي%' or notes like '%تجريبي%') then raise exception 'BUG: demo operator'; end if;
  if exists (select 1 from public.price_rules where note like '%مبدئي%') then raise exception 'BUG: placeholder price note'; end if;
  if (select cutoff_time from public.routes limit 1) <> '23:30' then raise exception 'BUG: cutoff'; end if;
  if (select string_agg(vt.kind || ' ' || r.daily_rate, ',') from public.vehicle_type_rates r join public.vehicle_types vt on vt.id = r.vehicle_type_id) <> 'microbus 1300.00'
    then raise exception 'BUG: rates'; end if;
  raise notice 'ok: real values';
end $$;

-- ===== fleet options: owner sees the rate, assistant only the seats, students nothing =====
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
do $$ begin
  if (select string_agg(kind || ' ' || seats || ' ' || daily_rate, ',') from public.fleet_vehicle_options()) <> 'microbus 14 1300.00'
    then raise exception 'BUG: owner fleet options'; end if;
end $$;
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);
do $$ begin
  if (select count(*) from public.fleet_vehicle_options() where daily_rate is null) <> 1 then raise exception 'BUG: assistant saw a rate'; end if;
end $$;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
do $$ begin
  if exists (select 1 from public.fleet_vehicle_options()) then raise exception 'BUG: student saw fleet options'; end if;
  raise notice 'ok: fleet options';
end $$;
reset role;

-- ===== management sets the day's vehicles; a late booking needs a free seat =====
create temp table t_fleet as
select c.week_start + 2 as day,
       (select id from public.zones where is_start and is_active limit 1) as start_zone,
       (select id from public.zones where not is_start and is_active limit 1) as middle_zone,
       c.slot, (select id from public.return_slots where not is_main) as early
  from t_ctx c;
grant select on t_fleet to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);  -- assistant
do $$ begin
  perform public.save_day_fleet((select day from t_fleet), '[]');
  raise exception 'BUG: assistant saved a plan';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: assistant can''t plan (%)', sqlerrm;
end $$;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);  -- owner
do $$ begin
  perform public.save_day_fleet((select day from t_fleet), jsonb_build_array(
    jsonb_build_object('start_zone_id', (select middle_zone from t_fleet), 'kind', 'microbus', 'vehicles', 1)));
  raise exception 'BUG: vehicles from a middle point';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: start points only (%)', sqlerrm;
end $$;
select public.save_day_fleet((select day from t_fleet), jsonb_build_array(
  jsonb_build_object('start_zone_id', (select start_zone from t_fleet), 'kind', 'microbus', 'vehicles', 1),
  jsonb_build_object('return_slot_id', (select slot from t_fleet), 'kind', 'microbus', 'vehicles', 1)));
-- saving again replaces the day's plan
select public.save_day_fleet((select day from t_fleet), jsonb_build_array(
  jsonb_build_object('start_zone_id', (select start_zone from t_fleet), 'kind', 'microbus', 'vehicles', 1),
  jsonb_build_object('return_slot_id', (select slot from t_fleet), 'kind', 'microbus', 'vehicles', 1)));
reset role;
do $$ declare d date := (select day from t_fleet); begin
  if (select count(*) from public.day_fleet) <> 2 then raise exception 'BUG: plan not replaced'; end if;
  perform private.assert_seat_available((select route from t_ctx), d, (select slot from t_fleet));  -- 1 booked of 14
  perform private.assert_seat_available((select route from t_ctx), d + 1, (select slot from t_fleet));  -- no plan: open
  update public.vehicle_types set default_seats = 1 where kind = 'microbus';  -- now the one booking fills it
  begin
    perform private.assert_seat_available((select route from t_ctx), d, (select early from t_fleet));
    raise exception 'BUG: full morning accepted';
  exception when others then
    if sqlerrm <> 'no_seats_left' then raise; end if;
  end;
  update public.vehicle_types set default_seats = 14 where kind = 'microbus';
  raise notice 'ok: seats come from the plan';
end $$;

-- ===== only management moves a student between return times =====
set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);  -- assistant
do $$ begin
  perform public.staff_set_return_slot((select id from public.bookings where service_date = (select day from t_fleet)),
                                       (select early from t_fleet));
  raise exception 'BUG: assistant moved a student';
exception when others then
  if sqlerrm like 'BUG%' then raise; end if;
  raise notice 'ok: assistant can''t move (%)', sqlerrm;
end $$;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
select public.staff_set_return_slot((select id from public.bookings where service_date = (select day from t_fleet)),
                                    (select early from t_fleet));
reset role;
do $$ begin
  if (select return_slot_id from public.bookings where service_date = (select day from t_fleet)) <> (select early from t_fleet)
    then raise exception 'BUG: slot not changed'; end if;
  if not exists (select 1 from public.audit_log where table_name = 'bookings') then raise exception 'BUG: move not audited'; end if;
  raise notice 'ok: return time moved';
end $$;

-- ===== old screenshots are forgotten once their file is removed =====
update public.orders set week_start = week_start - 70 where id = (select id from t_order);  -- pretend that week is over
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
do $$ begin
  if exists (select 1 from public.old_payment_proofs()) then raise exception 'BUG: student listed proofs'; end if;
end $$;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);
do $$ declare paths text[] := array(select public.old_payment_proofs()); begin
  if cardinality(paths) <> 1 then raise exception 'BUG: expected one old proof, got %', paths; end if;
  delete from storage.objects where name = any (paths);  -- the app does this through the Storage API
  if public.clear_purged_proofs() <> 1 then raise exception 'BUG: path not cleared'; end if;
  raise notice 'ok: old proofs purged';
end $$;
reset role;
