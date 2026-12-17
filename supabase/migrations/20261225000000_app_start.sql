-- Everything the app needs when it opens, in one request instead of six.
-- Security invoker: RLS decides what each part returns (own profile, own staff row).
create or replace function public.app_start()
returns jsonb language sql stable set search_path to '' as $$
  with r as (select id from public.routes where is_active order by created_at limit 1)
  select jsonb_build_object(
    'profile', (select to_jsonb(p) from public.profiles p where p.id = auth.uid()),
    'staff', (select jsonb_build_object('role', s.role, 'display_name', s.display_name)
                from public.staff s where s.user_id = auth.uid()),
    'route_id', (select id from r),
    'stops', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', s.id, 'name', s.name, 'sort_order', s.sort_order,
               'zones', jsonb_build_object('name', z.name, 'departure_time', z.departure_time,
                                           'sort_order', z.sort_order, 'is_start', z.is_start))
             order by z.sort_order, s.sort_order)
        from public.stops s join public.zones z on z.id = s.zone_id
       where s.is_active and z.is_active and z.route_id = (select id from r)), '[]'::jsonb),
    'return_slots', coalesce((
      select jsonb_agg(jsonb_build_object('id', rs.id, 'departs_at', rs.departs_at, 'is_main', rs.is_main,
                                          'requires_full_vehicle', rs.requires_full_vehicle)
             order by rs.is_main desc, rs.departs_at)
        from public.return_slots rs where rs.route_id = (select id from r) and rs.is_active), '[]'::jsonb),
    'price', (select cp.price_per_day from public.current_price((select id from r)) cp limit 1));
$$;
revoke execute on function public.app_start() from public, anon;
grant execute on function public.app_start() to authenticated;
