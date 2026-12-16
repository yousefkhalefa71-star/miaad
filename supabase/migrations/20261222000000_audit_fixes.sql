-- Audit fixes (16 Dec): staff roles enforced in the database, not only hidden
-- in the app, and trip events only move forward.

-- Suspending students and picking captains are for managers and owners.
create or replace function public.set_student_status(p_student uuid, p_status public.account_status)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_manager() then raise exception 'forbidden'; end if;
  update public.profiles set status = p_status where id = p_student;
  if not found then raise exception 'student_not_found'; end if;
end $$;

create or replace function public.set_trip_captain(p_trip uuid, p_student uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_manager() then raise exception 'forbidden'; end if;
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

-- The app writes these tables only through the functions above and
-- build_day_trips / save_day_fleet / staff_*; direct writes let staff skip their rules.
drop policy trips_staff on public.trips;
create policy trips_read on public.trips for select to authenticated using (private.is_staff());
drop policy trip_passengers_staff_write on public.trip_passengers;
drop policy vehicles_staff on public.vehicles;
create policy vehicles_read on public.vehicles for select to authenticated using (private.is_staff());
drop policy staff_manage on public.staff;

-- A repeated or stale «اتحركنا» / «وصلنا» changes nothing and notifies nobody.
create or replace function public.trip_event(p_trip uuid, p_event text)
returns public.trips
language plpgsql security definer set search_path = '' as $$
declare v_trip public.trips;
begin
  v_trip := private.require_trip_captain(p_trip);
  if p_event not in ('departed', 'arrived') then raise exception 'unknown_event'; end if;
  if (p_event = 'departed' and v_trip.status <> 'planned')
     or (p_event = 'arrived' and v_trip.status <> 'departed') then
    return v_trip;
  end if;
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
  else
    update public.trips set status = 'arrived', arrived_at = now() where id = p_trip returning * into v_trip;
  end if;
  return v_trip;
end $$;
