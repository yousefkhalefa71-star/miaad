-- Same access rules, evaluated once per request instead of once per row:
-- wrapping auth.uid() and the staff checks in (select …) lets Postgres compute them
-- a single time (a 2,500-booking week was running the staff lookup 2,500 times).

alter policy bookings_read on public.bookings
  using (student_id = (select auth.uid()) or (select private.is_staff()));
alter policy orders_read on public.orders
  using (student_id = (select auth.uid()) or (select private.is_staff()));
alter policy payments_read on public.payments
  using ((select private.is_staff()) or exists (
    select 1 from public.orders o where o.id = payments.order_id and o.student_id = (select auth.uid())));
alter policy refunds_read on public.refunds
  using ((select private.is_staff()) or exists (
    select 1 from public.orders o where o.id = refunds.order_id and o.student_id = (select auth.uid())));
alter policy profiles_self_read on public.profiles
  using (id = (select auth.uid()) or (select private.is_staff()));
alter policy staff_read on public.staff
  using (user_id = (select auth.uid()) or (select private.is_owner()));
alter policy complaints_read on public.complaints
  using (student_id = (select auth.uid()) or (select private.is_staff()));
alter policy complaints_insert on public.complaints
  with check (student_id = (select auth.uid()));
alter policy route_requests_read on public.route_requests
  using (student_id = (select auth.uid()) or (select private.is_staff()));
alter policy route_requests_insert on public.route_requests
  with check (student_id = (select auth.uid()));

-- Keys we look up or delete by.
create index if not exists refunds_by_order on public.refunds (order_id);
create index if not exists complaints_by_student on public.complaints (student_id);
create index if not exists route_requests_by_student on public.route_requests (student_id);
create index if not exists bookings_by_stop on public.bookings (stop_id);

-- Read messages older than 90 days are cleared every Friday morning, so the table doesn't grow forever.
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('old-notifications', '0 4 * * 5',
      $q$delete from public.notifications where read_at is not null and created_at < now() - interval '90 days'$q$);
  end if;
end $$;
