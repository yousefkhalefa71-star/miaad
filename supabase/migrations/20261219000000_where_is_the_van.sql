-- «العربية فين؟»: riders see when their vehicle left and about when it reaches
-- their stop, and the Thursday reminder moves to 7:30 PM Cairo.

-- About when a morning vehicle that already left reaches a stop: the time it
-- left plus the timetable gap between its first zone and the stop's zone.
-- shortcut: timetable gap, not GPS; add live location if riders need more.
create or replace function private.pickup_eta(p_trip public.trips, p_stop uuid)
returns timestamptz
language sql stable set search_path = '' as $$
  select p_trip.departed_at + (sz.departure_time - tz.departure_time)
    from public.stops s
    join public.zones sz on sz.id = s.zone_id
    join public.zones tz on tz.id = p_trip.zone_id
   where s.id = p_stop and p_trip.direction = 'to_campus'
     and p_trip.departed_at is not null and sz.departure_time >= tz.departure_time;
$$;

drop function public.my_trips_today();
create function public.my_trips_today()
returns table (trip_id uuid, direction public.trip_direction, departs_at time, label text,
               plate text, driver_name text, driver_phone text, is_captain boolean,
               status public.trip_status, departed_at timestamptz, eta timestamptz)
language sql stable security definer set search_path = '' as $$
  select t.id, t.direction,
         coalesce(z.departure_time, rs.departs_at),
         coalesce(z.name, r.destination),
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
revoke execute on function public.my_trips_today() from public, anon;
grant execute on function public.my_trips_today() to authenticated;

-- Same as before; the morning message now says about when the vehicle reaches the rider.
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
             case when v_trip.direction <> 'to_campus' then 'عربية الرجوع اتحركت من الأكاديمية.'
                  when private.pickup_eta(v_trip, b.stop_id) is null then 'العربية اتحركت دلوقتي. خليك في نقطة الركوب.'
                  else 'العربية اتحركت. هتوصل محطتك حوالي '
                       || private.arabic_clock((private.pickup_eta(v_trip, b.stop_id) at time zone 'Africa/Cairo')::time)
                       || '. خليك في نقطة الركوب.' end)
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

-- Booking closes Thursday 23:30; remind at 19:30 Cairo (the evening before and the closing evening).
do $$
begin
  if exists (select 1 from cron.job where jobname = 'weekly-reminder') then
    perform cron.unschedule('weekly-reminder');
  end if;
  perform cron.schedule('weekly-reminder', '30 * * * *', 'select private.weekly_reminder()');
end $$;

-- Same as before, at 19:xx instead of 21:xx.
create or replace function private.weekly_reminder(p_now timestamptz default now())
returns int
language plpgsql security definer set search_path = '' as $$
declare
  r        public.routes;
  v_now    timestamp;
  v_week   date;
  v_cutoff timestamptz;
  v_clock  text;
  v_last   boolean;  -- the evening the week closes (else the evening before)
  n        int := 0;
  m        int;
begin
  select * into r from public.routes where is_active order by created_at limit 1;
  if not found then return 0; end if;
  v_now := p_now at time zone r.timezone;
  if extract(hour from v_now) <> 19 then return 0; end if;
  v_week := v_now::date + ((6 - extract(dow from v_now)::int + 7) % 7);  -- coming Saturday
  v_last := v_now::date = v_week - r.cutoff_days_before;
  if not v_last and v_now::date <> v_week - r.cutoff_days_before - 1 then return 0; end if;
  v_cutoff := public.week_cutoff(r.id, v_week);
  if v_cutoff <= p_now then return 0; end if;
  if exists (select 1 from public.notifications where kind = 'reminder' and created_at >= p_now - interval '6 hours') then
    return 0;
  end if;
  v_clock := private.arabic_clock((v_cutoff at time zone r.timezone)::time);

  insert into public.notifications (student_id, kind, title, body, created_at)
  select distinct o.student_id, 'reminder', 'ادفع قبل القفل ⏰',
         'حجز الأسبوع الجاي لسه ما اتدفعش. حوّل وارفع الصورة قبل ' || v_clock
         || case when v_last then ' النهارده وإلا هيتلغي.' else ' بكره، وبدري أحسن عشان المراجعة.' end, p_now
    from public.orders o
   where o.week_start = v_week and o.status = 'pending_payment';
  get diagnostics m = row_count;
  n := n + m;
  if not v_last then return n; end if;

  insert into public.notifications (student_id, kind, title, body, created_at)
  select p.id, 'reminder', 'الحجز بيقفل النهارده ⏰',
         'لو هتركب الأسبوع الجاي احجز وادفع قبل ' || v_clock || '.', p_now
    from public.profiles p
   where p.status = 'active'
     and not exists (select 1 from public.staff s where s.user_id = p.id)
     and not exists (select 1 from public.orders o where o.student_id = p.id and o.week_start = v_week and o.status <> 'cancelled');
  get diagnostics m = row_count;
  return n + m;
end $$;
revoke execute on function private.weekly_reminder(timestamptz) from public, authenticated;
revoke execute on function private.pickup_eta(public.trips, uuid) from public, anon, authenticated;
