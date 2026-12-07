-- Vehicle types that have an agreed daily rate today, for the fleet plan.
-- All staff get the types and seats; only owners get the rate (rates stay owner-only).
create function public.fleet_vehicle_options()
returns table (kind text, name text, seats int, daily_rate numeric)
language sql stable security definer set search_path = '' as $$
  select vt.kind::text, vt.name, vt.default_seats::int,
         case when private.is_owner() then r.daily_rate end
    from public.vehicle_types vt
    join lateral (
      select x.daily_rate from public.vehicle_type_rates x
       where x.vehicle_type_id = vt.id and x.effective_from <= (now() at time zone 'Africa/Cairo')::date
       order by x.effective_from desc limit 1
    ) r on true
   where private.is_staff()
   order by vt.default_seats;
$$;
revoke execute on function public.fleet_vehicle_options() from public, anon;
grant execute on function public.fleet_vehicle_options() to authenticated;
