-- One trip per vehicle, not per stop group: each van gets its own manifest and captain.
-- Vehicles come from the fleet plan; if it is short, extra vans are added so nobody is left off a manifest.
alter table public.trips add column if not exists vehicle_no smallint not null default 1;

-- " · عربية ٢" when a stop group / return time has more than one vehicle.
create or replace function private.vehicle_suffix(p_trip public.trips)
returns text language sql stable security definer set search_path to '' as $$
  select case when count(*) > 1
              then ' · عربية ' || translate(p_trip.vehicle_no::text, '0123456789', '٠١٢٣٤٥٦٧٨٩') else '' end
    from public.trips t
   where t.route_id = p_trip.route_id and t.service_date = p_trip.service_date
     and t.direction = p_trip.direction and t.status <> 'cancelled'
     and t.zone_id is not distinct from p_trip.zone_id
     and t.return_slot_id is not distinct from p_trip.return_slot_id;
$$;

create or replace function public.build_day_trips(p_date date)
returns integer language plpgsql security definer set search_path to '' as $$
declare
  v_route   uuid := (select id from public.routes where is_active order by created_at limit 1);
  v_default int  := coalesce((select min(default_seats) from public.vehicle_types), 14);
  v_dir     public.trip_direction;
  r         record;
  v_grp     uuid;
  v_no      int;
  v_trip    uuid;
  v_count   int;
begin
  perform private.require_staff();
  drop table if exists pg_temp.riders, pg_temp.veh, pg_temp.asg;
  create temp table riders (booking_id uuid, grp uuid, own boolean, ord bigint) on commit drop;
  create temp table veh (grp uuid, no int, cap int, used int not null default 0) on commit drop;
  create temp table asg (booking_id uuid, grp uuid, no int) on commit drop;

  foreach v_dir in array array['to_campus', 'from_campus']::public.trip_direction[] loop
    -- shortcut: once a direction has started (departed or attendance marked), its vans stay as they are.
    continue when exists (
      select 1 from public.trips t
        left join public.trip_passengers tp on tp.trip_id = t.id and tp.attendance <> 'unknown'
       where t.route_id = v_route and t.service_date = p_date and t.direction = v_dir
         and (t.status in ('departed', 'arrived') or tp.trip_id is not null));

    truncate pg_temp.riders, pg_temp.veh, pg_temp.asg;

    -- Paid riders. Morning: own = boards at a start point; the rest fill free seats on the way.
    insert into pg_temp.riders
    select b.id,
           case when v_dir = 'to_campus' then private.morning_zone(sz.id) else b.return_slot_id end,
           v_dir = 'from_campus' or sz.is_start,
           row_number() over (order by sz.sort_order, s.sort_order, p.full_name, b.id)
      from public.bookings b
      join public.orders o   on o.id = b.order_id and o.status = 'paid'
      join public.stops s    on s.id = b.stop_id
      join public.zones sz   on sz.id = s.zone_id
      join public.profiles p on p.id = b.student_id
     where b.route_id = v_route and b.service_date = p_date and b.status = 'active';

    -- Vans per group: the fleet plan, or enough to seat the group's own riders if the plan is short.
    insert into pg_temp.veh (grp, no, cap)
    select g.grp, n, g.cap
      from (
        select x.grp,
               coalesce(max(vt.default_seats), v_default) cap,
               coalesce(sum(f.vehicles), 0)::int planned,
               (select count(*) from pg_temp.riders rr where rr.grp = x.grp and rr.own)::int own
          from (select grp from pg_temp.riders
                union
                select case when v_dir = 'to_campus' then f.start_zone_id else f.return_slot_id end
                  from public.day_fleet f
                 where f.route_id = v_route and f.service_date = p_date and f.vehicles > 0
                   and (case when v_dir = 'to_campus' then f.start_zone_id else f.return_slot_id end) is not null) x
          left join public.day_fleet f
            on f.route_id = v_route and f.service_date = p_date
           and x.grp = case when v_dir = 'to_campus' then f.start_zone_id else f.return_slot_id end
          left join public.vehicle_types vt on vt.id = f.vehicle_type_id
         group by x.grp
      ) g
      cross join lateral generate_series(1, greatest(g.planned, ceil(g.own::numeric / g.cap)::int)) n;

    -- Fill vans in stop order: own riders first, then the rest into any free seat (their own group first).
    for r in select * from pg_temp.riders order by own desc, ord loop
      select v.grp, v.no into v_grp, v_no from pg_temp.veh v
       where v.used < v.cap and (r.own is false or v.grp = r.grp)
       order by v.grp = r.grp desc, v.grp, v.no limit 1;
      if v_grp is null then
        v_grp := r.grp;
        v_no := coalesce((select max(no) from pg_temp.veh where grp = r.grp), 0) + 1;
        insert into pg_temp.veh (grp, no, cap) values (v_grp, v_no, v_default);
      end if;
      update pg_temp.veh set used = used + 1 where grp = v_grp and no = v_no;
      insert into pg_temp.asg values (r.booking_id, v_grp, v_no);
      v_grp := null;
    end loop;

    delete from public.trip_passengers tp using public.trips t
     where t.id = tp.trip_id and t.route_id = v_route and t.service_date = p_date
       and t.direction = v_dir and t.status = 'planned';

    for r in select grp, no from pg_temp.veh where used > 0 loop
      select t.id into v_trip from public.trips t
       where t.route_id = v_route and t.service_date = p_date and t.direction = v_dir and t.status = 'planned'
         and t.vehicle_no = r.no
         and (case when v_dir = 'to_campus' then t.zone_id else t.return_slot_id end) = r.grp
       order by t.created_at limit 1;
      if v_trip is null then
        insert into public.trips (route_id, service_date, direction, zone_id, return_slot_id, vehicle_no)
        values (v_route, p_date, v_dir,
                case when v_dir = 'to_campus' then r.grp end,
                case when v_dir = 'from_campus' then r.grp end, r.no)
        returning id into v_trip;
      end if;
      insert into public.trip_passengers (trip_id, booking_id)
      select v_trip, a.booking_id from pg_temp.asg a where a.grp = r.grp and a.no = r.no;
      v_trip := null;
    end loop;

    -- Vans nobody rides any more.
    update public.trips t set status = 'cancelled'
     where t.route_id = v_route and t.service_date = p_date and t.direction = v_dir and t.status = 'planned'
       and not exists (select 1 from public.trip_passengers tp where tp.trip_id = t.id);
  end loop;

  update public.trips t set captain_id = null
   where t.route_id = v_route and t.service_date = p_date and t.captain_id is not null
     and not exists (select 1 from public.trip_passengers tp join public.bookings b on b.id = tp.booking_id
                      where tp.trip_id = t.id and b.student_id = t.captain_id);

  select count(*) into v_count from public.trips
   where route_id = v_route and service_date = p_date and status <> 'cancelled';
  return v_count;
end $$;

create or replace function public.day_trips(p_date date)
returns table(trip_id uuid, direction trip_direction, label text, departs_at time, status trip_status,
              captain_id uuid, captain_name text, passengers integer, present integer, absent integer)
language sql stable security definer set search_path to '' as $$
  select t.id, t.direction,
         coalesce((select s.name from public.stops s where s.zone_id = z.id order by s.sort_order limit 1),
                  'رجوع ' || private.arabic_clock(rs.departs_at)) || private.vehicle_suffix(t),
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
   order by t.direction, coalesce(z.departure_time, rs.departs_at), z.sort_order, t.vehicle_no;
$$;

create or replace function public.captain_trip(p_trip uuid)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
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
                        'رجوع ' || private.arabic_clock(rs.departs_at)) || private.vehicle_suffix(v_trip),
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

create or replace function public.my_trips_today()
returns table(trip_id uuid, direction trip_direction, departs_at time, label text, plate text, driver_name text,
              driver_phone text, is_captain boolean, status trip_status, departed_at timestamptz, eta timestamptz)
language sql stable security definer set search_path to '' as $$
  select t.id, t.direction,
         coalesce(z.departure_time, rs.departs_at),
         coalesce(z.name, r.destination) || private.vehicle_suffix(t),
         v.plate, v.driver_name, v.driver_phone,
         coalesce(t.captain_id = auth.uid(), false),
         t.status, t.departed_at, private.pickup_eta(t, b.stop_id)
    from public.bookings b
    join public.orders o           on o.id = b.order_id and o.status = 'paid'
    join public.trip_passengers tp on tp.booking_id = b.id
    join public.trips t            on t.id = tp.trip_id and t.status <> 'cancelled'
    join public.routes r           on r.id = t.route_id
    left join public.vehicles v    on v.id = t.vehicle_id
    left join public.zones z       on z.id = t.zone_id
    left join public.return_slots rs on rs.id = t.return_slot_id
   where b.student_id = auth.uid()
     and b.status = 'active'
     and b.service_date = (now() at time zone r.timezone)::date
   order by coalesce(z.departure_time, rs.departs_at);
$$;
