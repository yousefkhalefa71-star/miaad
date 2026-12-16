-- Staff rules, trip events, the pickup ETA and the reminder timing.
-- Runs on the live Supabase project (SQL Editor) and changes nothing: it ends
-- with an error on purpose, so every change rolls back. Success reads:
--   ERROR: ALL OK: ...
-- Anything else (an error starting with BUG) is a failure.
-- Needs: at least one owner and one signed-up student who is not staff.
do $$
declare
  v_owner   uuid := (select user_id from public.staff where role = 'owner' limit 1);
  v_student uuid;
  v_phone   text;
  v_trip    public.trips;
  v_left    timestamptz;
  v_n       int;
  v_out     text := '';
begin
  select u.id, '+' || split_part(u.email, '@', 1) into v_student, v_phone
    from auth.users u join public.profiles p on p.id = u.id
   where u.email like '%@phone.miaad.app' and u.id not in (select user_id from public.staff) limit 1;
  if v_owner is null or v_student is null then raise exception 'BUG: needs an owner and a student'; end if;

  -- ===== staff: owner rules =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  begin perform public.staff_remove(v_owner); raise exception 'BUG: owner removed self';
  exception when raise_exception then if sqlerrm <> 'cannot_remove_self' then raise; end if; end;
  begin perform public.staff_add('+201099999999', 'مش موجود', 'assistant'); raise exception 'BUG: added a phone with no account';
  exception when raise_exception then if sqlerrm <> 'no_account' then raise; end if; end;
  perform public.staff_add(v_phone, 'مساعد اختبار', 'assistant');
  begin perform public.staff_add(v_phone, 'مساعد اختبار', 'assistant'); raise exception 'BUG: added twice';
  exception when raise_exception then if sqlerrm <> 'already_staff' then raise; end if; end;
  -- Demoting every owner must stop at the last one.
  begin
    -- The others first, so the caller is still an owner when it reaches the last one.
    perform public.staff_set_role(user_id, 'manager') from public.staff where role = 'owner' order by user_id = v_owner;
    raise exception 'BUG: demoted the last owner';
  exception when raise_exception then if sqlerrm <> 'last_owner' then raise; end if; end;
  v_out := v_out || 'owner rules · ';

  -- ===== an assistant can't do manager work, directly or through functions =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_student, 'role', 'authenticated')::text, true);
  begin perform public.set_student_status(v_owner, 'suspended'); raise exception 'BUG: assistant suspended someone';
  exception when raise_exception then if sqlerrm <> 'forbidden' then raise; end if; end;
  begin perform public.set_trip_captain(gen_random_uuid(), null); raise exception 'BUG: assistant picked a captain';
  exception when raise_exception then if sqlerrm <> 'forbidden' then raise; end if; end;
  if exists (select 1 from public.staff_list()) then raise exception 'BUG: assistant listed staff'; end if;
  set local role authenticated;  -- RLS applies from here
  update public.trips set captain_id = null where true;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'BUG: assistant wrote trips directly'; end if;
  delete from public.staff where true;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'BUG: direct delete on staff'; end if;
  reset role;
  v_out := v_out || 'assistant limits · ';

  -- ===== trip events move forward only; a repeat notifies nobody =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  insert into public.trips (route_id, service_date, direction, zone_id)
  select r.id, (now() at time zone r.timezone)::date, 'to_campus',
         (select z.id from public.zones z where z.route_id = r.id and z.is_start order by z.sort_order limit 1)
    from public.routes r where r.is_active limit 1
  returning * into v_trip;
  v_left := (public.trip_event(v_trip.id, 'departed')).departed_at;
  if (public.trip_event(v_trip.id, 'departed')).departed_at <> v_left then raise exception 'BUG: second departed moved the time'; end if;
  perform public.trip_event(v_trip.id, 'arrived');
  if (public.trip_event(v_trip.id, 'departed')).status <> 'arrived' then raise exception 'BUG: departed after arrived'; end if;
  v_out := v_out || 'trip events · ';

  -- ===== pickup ETA: left time + timetable gap to the stop's zone =====
  select * into v_trip from public.trips where id = v_trip.id;
  if exists (
    select 1 from public.stops s join public.zones z on z.id = s.zone_id
     where z.route_id = v_trip.route_id and z.departure_time >= (select departure_time from public.zones where id = v_trip.zone_id)
       and private.pickup_eta(v_trip, s.id)
           <> v_trip.departed_at + (z.departure_time - (select departure_time from public.zones where id = v_trip.zone_id))) then
    raise exception 'BUG: pickup ETA';
  end if;
  v_out := v_out || 'pickup ETA · ';

  -- ===== reminder: closing Thursday at 19:xx Cairo only, once =====
  if private.weekly_reminder('2026-12-17 21:00 Africa/Cairo') <> 0
     or private.weekly_reminder('2026-12-17 18:30 Africa/Cairo') <> 0
     or private.weekly_reminder('2026-12-18 19:30 Africa/Cairo') <> 0 then
    raise exception 'BUG: reminder outside Wed/Thu 19:xx';
  end if;
  perform private.weekly_reminder('2026-12-17 19:30 Africa/Cairo');
  if private.weekly_reminder('2026-12-17 19:45 Africa/Cairo') <> 0 then raise exception 'BUG: reminder sent twice'; end if;
  v_out := v_out || 'reminder timing';

  raise exception 'ALL OK: %', v_out;
end $$;
