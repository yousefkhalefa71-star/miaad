-- Trips of the day with a student captain, and the staff students list.
--
-- A day's trips are built from its paid, active bookings:
--   * to campus: one trip per start zone; a stop that is not a start rides
--     with the start zone before it on the route (or the first one).
--   * from campus: one trip per return slot.
-- shortcut: one trip per start zone / return slot, not per vehicle; split per vehicle once a zone runs 2+ vehicles daily.

-- The start zone whose trip picks up a stop in this zone.
create or replace function private.morning_zone(p_zone uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select s.id from public.zones s join public.zones z on z.route_id = s.route_id
      where z.id = p_zone and s.is_start and s.is_active and s.sort_order <= z.sort_order
      order by s.sort_order desc limit 1),
    (select s.id from public.zones s join public.zones z on z.route_id = s.route_id
      where z.id = p_zone and s.is_start and s.is_active
      order by s.sort_order limit 1),
    p_zone);
$$;

-- Creates the day's missing trips and syncs their passenger lists.
-- Safe to run again: attendance already marked is kept.
create or replace function public.build_day_trips(p_date date)
returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_route uuid := (select id from public.routes where is_active order by created_at limit 1);
  v_count int;
begin
  perform private.require_staff();

  insert into public.trips (route_id, service_date, direction, zone_id)
  select distinct v_route, p_date, 'to_campus'::public.trip_direction, private.morning_zone(s.zone_id)
    from public.bookings b
    join public.orders o on o.id = b.order_id and o.status = 'paid'
    join public.stops s on s.id = b.stop_id
   where b.route_id = v_route and b.service_date = p_date and b.status = 'active'
     and not exists (select 1 from public.trips t
                      where t.route_id = v_route and t.service_date = p_date and t.status <> 'cancelled'
                        and t.direction = 'to_campus' and t.zone_id = private.morning_zone(s.zone_id));

  insert into public.trips (route_id, service_date, direction, return_slot_id)
  select distinct v_route, p_date, 'from_campus'::public.trip_direction, b.return_slot_id
    from public.bookings b
    join public.orders o on o.id = b.order_id and o.status = 'paid'
   where b.route_id = v_route and b.service_date = p_date and b.status = 'active'
     and not exists (select 1 from public.trips t
                      where t.route_id = v_route and t.service_date = p_date and t.status <> 'cancelled'
                        and t.direction = 'from_campus' and t.return_slot_id = b.return_slot_id);

  -- Drop riders who cancelled or moved, unless the captain already marked them.
  delete from public.trip_passengers tp
   using public.trips t
   where t.id = tp.trip_id and t.route_id = v_route and t.service_date = p_date
     and tp.attendance = 'unknown'
     and not exists (
       select 1 from public.bookings b
         join public.orders o on o.id = b.order_id and o.status = 'paid'
         join public.stops s on s.id = b.stop_id
        where b.id = tp.booking_id and b.status = 'active'
          and ((t.direction = 'to_campus' and t.zone_id = private.morning_zone(s.zone_id))
            or (t.direction = 'from_campus' and t.return_slot_id = b.return_slot_id)));

  insert into public.trip_passengers (trip_id, booking_id)
  select t.id, b.id
    from public.bookings b
    join public.orders o on o.id = b.order_id and o.status = 'paid'
    join public.stops s on s.id = b.stop_id
    join public.trips t on t.route_id = v_route and t.service_date = p_date and t.status <> 'cancelled'
     and ((t.direction = 'to_campus' and t.zone_id = private.morning_zone(s.zone_id))
       or (t.direction = 'from_campus' and t.return_slot_id = b.return_slot_id))
   where b.route_id = v_route and b.service_date = p_date and b.status = 'active'
  on conflict do nothing;

  -- A captain who is no longer on the trip stops being its captain.
  update public.trips t set captain_id = null
   where t.route_id = v_route and t.service_date = p_date and t.captain_id is not null
     and not exists (select 1 from public.trip_passengers tp join public.bookings b on b.id = tp.booking_id
                      where tp.trip_id = t.id and b.student_id = t.captain_id);

  select count(*) into v_count from public.trips
   where route_id = v_route and service_date = p_date and status <> 'cancelled';
  return v_count;
end $$;

-- The day's trips for the staff page.
create or replace function public.day_trips(p_date date)
returns table (trip_id uuid, direction public.trip_direction, label text, departs_at time,
               status public.trip_status, captain_id uuid, captain_name text,
               passengers int, present int, absent int)
language sql stable security definer set search_path = '' as $$
  select t.id, t.direction,
         coalesce((select s.name from public.stops s where s.zone_id = z.id order by s.sort_order limit 1),
                  'رجوع ' || private.arabic_clock(rs.departs_at)),
         coalesce(z.departure_time, rs.departs_at),
         t.status, t.captain_id, c.full_name,
         (select count(*)::int from public.trip_passengers tp where tp.trip_id = t.id),
         (select count(*)::int from public.trip_passengers tp where tp.trip_id = t.id and tp.attendance = 'present'),
         (select count(*)::int from public.trip_passengers tp where tp.trip_id = t.id and tp.attendance = 'absent')
    from public.trips t
    left join public.zones z on z.id = t.zone_id
    left join public.return_slots rs on rs.id = t.return_slot_id
    left join public.profiles c on c.id = t.captain_id
   where private.is_staff() and t.service_date = p_date and t.status <> 'cancelled'
   order by t.direction, coalesce(z.departure_time, rs.departs_at);
$$;

-- Staff pick the captain from the trip's riders (null clears it).
create or replace function public.set_trip_captain(p_trip uuid, p_student uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_staff();
  if p_student is not null and not exists (
    select 1 from public.trip_passengers tp join public.bookings b on b.id = tp.booking_id
     where tp.trip_id = p_trip and b.student_id = p_student) then
    raise exception 'captain_not_on_trip';
  end if;
  update public.trips set captain_id = p_student where id = p_trip;
  if not found then raise exception 'trip_not_found'; end if;
  if p_student is not null then
    perform private.notify(p_student, 'captain', 'انت كابتن الرحلة 🚐',
      'افتح ميعاد يوم الرحلة، وعلّم مين ركب ودوس «اتحركنا» أول ما العربية تتحرك.');
  end if;
end $$;

-- What the captain's screen shows: the trip and its riders in pickup order.
create or replace function public.captain_trip(p_trip uuid)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_trip public.trips; v_tz text;
begin
  select * into v_trip from public.trips where id = p_trip;
  if not found then raise exception 'trip_not_found'; end if;
  if not private.is_staff() then
    if v_trip.captain_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
    select timezone into v_tz from public.routes where id = v_trip.route_id;
    if v_trip.service_date <> (now() at time zone v_tz)::date then raise exception 'not_trip_day'; end if;
  end if;
  return (
    select jsonb_build_object(
      'trip_id', v_trip.id,
      'direction', v_trip.direction,
      'status', v_trip.status,
      'label', coalesce((select s.name from public.stops s where s.zone_id = z.id order by s.sort_order limit 1),
                        'رجوع ' || private.arabic_clock(rs.departs_at)),
      'departs_at', coalesce(z.departure_time, rs.departs_at),
      'passengers', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'booking_id', b.id, 'student_id', b.student_id, 'name', p.full_name, 'phone', p.phone,
                 'stop', s.name, 'attendance', tp.attendance)
               order by sz.sort_order, s.sort_order, p.full_name)
          from public.trip_passengers tp
          join public.bookings b on b.id = tp.booking_id
          join public.profiles p on p.id = b.student_id
          join public.stops s on s.id = b.stop_id
          join public.zones sz on sz.id = s.zone_id
         where tp.trip_id = v_trip.id), '[]'::jsonb))
      from (select 1) one
      left join public.zones z on z.id = v_trip.zone_id
      left join public.return_slots rs on rs.id = v_trip.return_slot_id);
end $$;

-- Same as before, plus: riders hear when their vehicle leaves.
create or replace function public.trip_event(p_trip uuid, p_event text)
returns public.trips
language plpgsql security definer set search_path = '' as $$
declare v_trip public.trips;
begin
  perform private.require_trip_captain(p_trip);
  if p_event = 'departed' then
    update public.trips set status = 'departed', departed_at = now() where id = p_trip returning * into v_trip;
    perform private.notify(b.student_id, 'trip_departed',
             case when v_trip.direction = 'to_campus' then 'العربية اتحركت 🚐' else 'عربية الرجوع اتحركت 🚐' end,
             case when v_trip.direction = 'to_campus'
                  then 'العربية اتحركت دلوقتي. خليك في نقطة الركوب.'
                  else 'عربية الرجوع اتحركت من الأكاديمية.' end)
       from public.trip_passengers tp join public.bookings b on b.id = tp.booking_id
      where tp.trip_id = p_trip and b.student_id is distinct from v_trip.captain_id
        and tp.attendance <> 'absent';
  elsif p_event = 'arrived' then
    update public.trips set status = 'arrived', arrived_at = now() where id = p_trip returning * into v_trip;
  else
    raise exception 'unknown_event';
  end if;
  return v_trip;
end $$;

-- Students (not staff) for the staff page, with their upcoming booked days.
create or replace function public.staff_students()
returns table (id uuid, full_name text, phone text, university text,
               status public.account_status, created_at timestamptz, upcoming int)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name, p.phone, p.university, p.status, p.created_at,
         (select count(*)::int from public.bookings b join public.orders o on o.id = b.order_id
           where b.student_id = p.id and b.status = 'active' and o.status <> 'cancelled'
             and b.service_date >= (now() at time zone 'Africa/Cairo')::date)
    from public.profiles p
   where private.is_staff() and not exists (select 1 from public.staff s where s.user_id = p.id)
   order by p.created_at desc;
$$;

revoke execute on function private.morning_zone(uuid) from public;
revoke execute on function public.build_day_trips(date), public.day_trips(date), public.set_trip_captain(uuid, uuid),
  public.captain_trip(uuid), public.staff_students() from public, anon;
grant execute on function public.build_day_trips(date), public.day_trips(date), public.set_trip_captain(uuid, uuid),
  public.captain_trip(uuid), public.staff_students() to authenticated;
