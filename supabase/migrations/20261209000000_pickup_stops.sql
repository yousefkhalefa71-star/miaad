-- The real pickup points, in order, replacing the placeholder zones.
-- Each point has its own departure time, so each is its own zone ("المحطة ١" …).
-- Old zones and stops are hidden, not deleted: existing bookings still point at them.
-- To change a time later: update public.zones set departure_time = '08:15' where name = 'المحطة ٣';
do $$
declare
  v_route uuid := (select id from public.routes where is_active order by created_at limit 1);
begin
  if v_route is null then return; end if;  -- fresh database: seed.sql adds the same stops
  update public.stops set is_active = false
   where zone_id in (select id from public.zones where route_id = v_route);
  update public.zones set is_active = false where route_id = v_route;

  insert into public.zones (route_id, name, departure_time, sort_order)
  select v_route, v.zone, v.dep::time, v.ord
    from (values ('المحطة ١', '08:00', 1), ('المحطة ٢', '08:05', 2),
                 ('المحطة ٣', '08:10', 3), ('المحطة ٤', '08:20', 4)) as v(zone, dep, ord)
  on conflict (route_id, name) do update
    set departure_time = excluded.departure_time, sort_order = excluded.sort_order, is_active = true;

  insert into public.stops (zone_id, name, sort_order)
  select z.id, v.stop, 1
    from (values ('المحطة ١', 'شبين القناطر — بجوار المحكمة'), ('المحطة ٢', 'المرور'),
                 ('المحطة ٣', 'الطبالين'), ('المحطة ٤', 'كفر الشوبك')) as v(zone, stop)
    join public.zones z on z.route_id = v_route and z.name = v.zone
  on conflict (zone_id, name) do update set is_active = true;
end $$;
