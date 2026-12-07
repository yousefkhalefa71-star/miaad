-- Management sets how many vehicles run each day, and that is what "full" means.
-- Morning: vehicles leave from start points (zones.is_start, e.g. Shibin); their
-- free seats take the students of the points after them. Return: vehicles per
-- return time (2:30, 4:00). A day without a plan accepts every booking; once it has
-- one, a late booking needs a free seat both ways. Weekly bookings before the
-- Thursday cutoff are never refused.

alter table public.zones add column is_start boolean not null default false;
-- Shibin El Qanater (first point) has always been a start point.
update public.zones z set is_start = true
 where z.is_active and z.sort_order = (select min(sort_order) from public.zones x where x.route_id = z.route_id and x.is_active);

create table public.day_fleet (
  id               uuid primary key default gen_random_uuid(),
  route_id         uuid not null references public.routes (id),
  service_date     date not null,
  start_zone_id    uuid references public.zones (id),
  return_slot_id   uuid references public.return_slots (id),
  vehicle_type_id  uuid not null references public.vehicle_types (id),
  vehicles         smallint not null check (vehicles > 0),
  -- A morning row names its start point; a return row its return time.
  check ((start_zone_id is null) <> (return_slot_id is null)),
  unique nulls not distinct (route_id, service_date, start_zone_id, return_slot_id, vehicle_type_id)
);
create index day_fleet_by_day on public.day_fleet (route_id, service_date);
alter table public.day_fleet enable row level security;
create policy day_fleet_read on public.day_fleet for select to authenticated using (private.is_staff());
create trigger audit_day_fleet after insert or update or delete on public.day_fleet for each row execute function private.audit();

-- p_rows: [{"start_zone_id": uuid|null, "return_slot_id": uuid|null, "kind": "microbus", "vehicles": 2}, ...]
-- Replaces the whole plan of that day.
create function public.save_day_fleet(p_date date, p_rows jsonb)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_route uuid := (select id from public.routes where is_active order by created_at limit 1);
  r jsonb;
begin
  if not private.is_manager() then raise exception 'forbidden'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'invalid_plan'; end if;
  delete from public.day_fleet where route_id = v_route and service_date = p_date;
  for r in select * from jsonb_array_elements(p_rows) loop
    if coalesce((r ->> 'vehicles')::int, 0) <= 0 then continue; end if;
    if r ->> 'start_zone_id' is not null and not exists (
         select 1 from public.zones where id = (r ->> 'start_zone_id')::uuid and route_id = v_route and is_start) then
      raise exception 'not_a_start_point';
    end if;
    insert into public.day_fleet (route_id, service_date, start_zone_id, return_slot_id, vehicle_type_id, vehicles)
    select v_route, p_date, (r ->> 'start_zone_id')::uuid, (r ->> 'return_slot_id')::uuid, vt.id, (r ->> 'vehicles')::int
      from public.vehicle_types vt where vt.kind::text = r ->> 'kind';
    if not found then raise exception 'invalid_vehicle_type'; end if;
  end loop;
end $$;

-- Late booking: a free seat in the morning (whole line) and on the chosen return time.
drop function private.assert_seat_available(uuid, date, uuid);
create function private.assert_seat_available(p_route uuid, p_date date, p_slot uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_seats int;
begin
  -- One late booking at a time per day, so two can't take the last seat.
  perform pg_advisory_xact_lock(hashtext(p_route::text || p_date::text));

  select sum(f.vehicles * vt.default_seats) into v_seats
    from public.day_fleet f join public.vehicle_types vt on vt.id = f.vehicle_type_id
   where f.route_id = p_route and f.service_date = p_date and f.start_zone_id is not null;
  if v_seats is not null and v_seats <= (select count(*) from public.bookings
       where route_id = p_route and service_date = p_date and status = 'active') then
    raise exception 'no_seats_left';
  end if;

  select sum(f.vehicles * vt.default_seats) into v_seats
    from public.day_fleet f join public.vehicle_types vt on vt.id = f.vehicle_type_id
   where f.route_id = p_route and f.service_date = p_date and f.return_slot_id = p_slot;
  if v_seats is not null and v_seats <= (select count(*) from public.bookings
       where route_id = p_route and service_date = p_date and status = 'active' and return_slot_id = p_slot) then
    raise exception 'no_seats_left';
  end if;
end $$;

-- Management moves a student between return times (2:30 <-> 4:00).
create function public.staff_set_return_slot(p_booking uuid, p_slot uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_booking public.bookings;
begin
  if not private.is_manager() then raise exception 'forbidden'; end if;
  select * into v_booking from public.bookings where id = p_booking and status = 'active' for update;
  if not found then raise exception 'booking_not_active'; end if;
  if not exists (select 1 from public.return_slots where id = p_slot and route_id = v_booking.route_id and is_active) then
    raise exception 'invalid_return_slot';
  end if;
  update public.bookings set return_slot_id = p_slot where id = p_booking;
end $$;
create trigger audit_bookings_slot after update of return_slot_id on public.bookings
  for each row execute function private.audit();

create or replace function public.create_order(p_route uuid, p_week_start date, p_items jsonb)
returns public.orders
language plpgsql security definer set search_path = '' as $$
declare
  v_uid      uuid := auth.uid();
  v_now      timestamptz := now();
  v_route    public.routes;
  v_cutoff   timestamptz;
  v_is_late  boolean;
  v_price    numeric;
  v_extra    numeric;
  v_unit     numeric;
  v_pay_by   timestamptz;
  v_order    public.orders;
  v_item     jsonb;
  v_date     date;
  v_stop     uuid;
  v_slot     uuid;
  v_zone     uuid;
  v_count    int := 0;
begin
  if v_uid is null then raise exception 'not_authenticated'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'active') then
    raise exception 'account_not_active';
  end if;

  select * into v_route from public.routes where id = p_route and is_active;
  if not found then raise exception 'route_not_found'; end if;
  if extract(dow from p_week_start) <> 6 then raise exception 'week_must_start_saturday'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'no_days_selected';
  end if;

  v_cutoff  := public.week_cutoff(p_route, p_week_start);
  v_is_late := v_now >= v_cutoff;

  select cp.price_per_day, cp.late_surcharge into v_price, v_extra
    from public.current_price(p_route, v_now) cp;
  if v_price is null then raise exception 'no_price_configured'; end if;
  v_unit   := v_price + case when v_is_late then v_extra else 0 end;
  v_pay_by := case when v_is_late then null else v_cutoff end;

  -- Pass 1: validate every day and work out the payment deadline.
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_date := (v_item ->> 'date')::date;
    v_stop := (v_item ->> 'stop_id')::uuid;
    v_slot := (v_item ->> 'return_slot_id')::uuid;

    if v_date < p_week_start or v_date > p_week_start + 6 then raise exception 'date_outside_week'; end if;
    if not (extract(dow from v_date)::smallint = any (v_route.operating_dows)) then
      raise exception 'not_an_operating_day';
    end if;

    select z.id into v_zone
      from public.stops s join public.zones z on z.id = s.zone_id
     where s.id = v_stop and s.is_active and z.is_active and z.route_id = p_route;
    if v_zone is null then raise exception 'invalid_stop'; end if;

    if not exists (select 1 from public.return_slots rs
                    where rs.id = v_slot and rs.route_id = p_route and rs.is_active) then
      raise exception 'invalid_return_slot';
    end if;

    if v_is_late then
      if v_now >= public.late_cutoff(p_route, v_date) then raise exception 'late_booking_closed'; end if;
      perform private.assert_seat_available(p_route, v_date, v_slot);
      v_pay_by := least(v_pay_by, public.late_cutoff(p_route, v_date));
    end if;
  end loop;

  insert into public.orders (student_id, route_id, week_start, reference_code, status, is_late, pay_by)
  values (v_uid, p_route, p_week_start, private.new_reference_code(), 'pending_payment', v_is_late, v_pay_by)
  returning * into v_order;

  -- Pass 2: create the day bookings with the price snapshot.
  begin
    for v_item in select value from jsonb_array_elements(p_items) loop
      insert into public.bookings (order_id, student_id, route_id, service_date, stop_id, return_slot_id, price)
      values (v_order.id, v_uid, p_route, (v_item ->> 'date')::date,
              (v_item ->> 'stop_id')::uuid, (v_item ->> 'return_slot_id')::uuid, v_unit);
      v_count := v_count + 1;
    end loop;
  exception when unique_violation then
    raise exception 'day_already_booked';
  end;

  update public.orders set total_amount = v_unit * v_count
   where id = v_order.id
  returning * into v_order;
  return v_order;
end $$;

-- p_points items also carry "is_start": true for points vehicles leave from.
create or replace function public.save_pickup_points(p_points jsonb)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_route uuid := (select id from public.routes where is_active order by created_at limit 1);
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  p       jsonb;
  i       int := 0;
  v_zone  uuid;
  v_label text;
begin
  if not private.is_manager() then raise exception 'forbidden'; end if;
  if jsonb_typeof(p_points) <> 'array' or jsonb_array_length(p_points) = 0 then
    raise exception 'stops_required';
  end if;
  if not exists (select 1 from jsonb_array_elements(p_points) x where (x ->> 'is_start')::boolean) then
    raise exception 'start_point_required';
  end if;

  if exists (
    select 1 from public.bookings b
      join public.stops s on s.id = b.stop_id
      join public.zones z on z.id = s.zone_id
     where z.route_id = v_route and b.status = 'active' and b.service_date >= v_today
       and not exists (select 1 from jsonb_array_elements(p_points) x where x ->> 'id' = s.id::text)
  ) then
    raise exception 'stop_has_bookings';
  end if;

  -- Hide everything, and park zone names so renumbering can't collide; the list brings back what stays.
  update public.stops set is_active = false where zone_id in (select id from public.zones where route_id = v_route);
  update public.zones set is_active = false, name = id::text where route_id = v_route;

  for p in select * from jsonb_array_elements(p_points) loop
    i := i + 1;
    if length(trim(coalesce(p ->> 'name', ''))) < 2 then raise exception 'stop_name_required'; end if;
    if coalesce(p ->> 'departure', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'invalid_time'; end if;
    v_label := 'المحطة ' || translate(i::text, '0123456789', '٠١٢٣٤٥٦٧٨٩');

    if p ->> 'id' is null then
      insert into public.zones (route_id, name, departure_time, sort_order, is_start)
      values (v_route, v_label, (p ->> 'departure')::time, i, coalesce((p ->> 'is_start')::boolean, false))
      returning id into v_zone;
      insert into public.stops (zone_id, name, sort_order) values (v_zone, trim(p ->> 'name'), 1);
    else
      v_zone := null;
      update public.stops s set name = trim(p ->> 'name'), is_active = true
        from public.zones z
       where s.id = (p ->> 'id')::uuid and z.id = s.zone_id and z.route_id = v_route
      returning s.zone_id into v_zone;
      if v_zone is null then raise exception 'invalid_stop'; end if;
      update public.zones
         set name = v_label, departure_time = (p ->> 'departure')::time, sort_order = i, is_active = true,
             is_start = coalesce((p ->> 'is_start')::boolean, false)
       where id = v_zone;
    end if;
  end loop;
end $$;

revoke execute on function private.assert_seat_available(uuid, date, uuid) from public;
revoke all on public.day_fleet from anon;
grant select on public.day_fleet to authenticated;
revoke execute on function public.save_day_fleet(date, jsonb), public.staff_set_return_slot(uuid, uuid) from public, anon;
grant execute on function public.save_day_fleet(date, jsonb), public.staff_set_return_slot(uuid, uuid) to authenticated;
