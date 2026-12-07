-- Managers and owners edit pickup points and times from the admin app (page "المحطات").
-- The app sends the whole ordered list; each point is its own zone named by its position.
-- Points left out are hidden, not deleted (old bookings point at them), and refused
-- while a student still has an upcoming booking on them.

create function private.is_manager() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.staff where user_id = auth.uid() and role in ('owner', 'manager'));
$$;
revoke execute on function private.is_manager() from public;
grant execute on function private.is_manager() to authenticated;

-- Assistants could write zones and stops directly before; now only managers and owners.
alter policy zones_write on public.zones using (private.is_manager()) with check (private.is_manager());
alter policy stops_write on public.stops using (private.is_manager()) with check (private.is_manager());

create trigger audit_zones after insert or update or delete on public.zones for each row execute function private.audit();
create trigger audit_stops after insert or update or delete on public.stops for each row execute function private.audit();

-- p_points: [{"id": <stop uuid or null for a new point>, "name": "...", "departure": "08:05"}, ...]
create function public.save_pickup_points(p_points jsonb)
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
      insert into public.zones (route_id, name, departure_time, sort_order)
      values (v_route, v_label, (p ->> 'departure')::time, i)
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
         set name = v_label, departure_time = (p ->> 'departure')::time, sort_order = i, is_active = true
       where id = v_zone;
    end if;
  end loop;
end $$;

revoke execute on function public.save_pickup_points(jsonb) from public, anon;
grant execute on function public.save_pickup_points(jsonb) to authenticated;
