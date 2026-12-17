-- The trips page in one request: build the day's vans, then every van with its riders.
-- (It used to ask for each van's manifest separately: 40 requests on a busy day.)
create or replace function public.staff_day_trips(p_date date)
returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  perform public.build_day_trips(p_date);  -- checks staff
  return coalesce((
    select jsonb_agg(public.captain_trip(d.trip_id) || jsonb_build_object('captain_id', d.captain_id)
                     order by d.ordinality)
      from public.day_trips(p_date) with ordinality d), '[]'::jsonb);
end $$;
revoke execute on function public.staff_day_trips(date) from public, anon;
grant execute on function public.staff_day_trips(date) to authenticated;
