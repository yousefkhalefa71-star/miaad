-- Tidy-up from the code review: same behaviour, less work per query.

-- Write policies were "for all", so every SELECT checked two policies.
-- Split them into insert/update/delete; the *_read policies already let staff read.
do $$
declare t text; who text;
begin
  foreach t in array array['routes','zones','stops','return_slots','operators','vehicle_types'] loop
    who := case when t in ('zones','stops') then 'private.is_manager()' else 'private.is_owner()' end;
    execute format('drop policy %I on public.%I', t || '_write', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (%s)', t || '_insert', t, who);
    execute format('create policy %I on public.%I for update to authenticated using (%s) with check (%s)', t || '_update', t, who, who);
    execute format('create policy %I on public.%I for delete to authenticated using (%s)', t || '_delete', t, who);
  end loop;
end $$;

-- Only called from inside other functions now (staff_day_trips, create_order,
-- cancel_booking, weekly_reminder), never by the app.
revoke execute on function public.build_day_trips(date) from authenticated, anon, public;
revoke execute on function public.day_trips(date) from authenticated, anon, public;
revoke execute on function public.late_cutoff(uuid, date) from authenticated, anon, public;
revoke execute on function public.week_cutoff(uuid, date) from authenticated, anon, public;

-- Deleting a booking (a cancelled order, a deleted account) looks these up.
create index if not exists trip_passengers_booking on public.trip_passengers (booking_id);
create index if not exists refunds_booking on public.refunds (booking_id);
