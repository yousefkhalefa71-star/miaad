-- =====================================================================
-- Miaad (ميعاد) — initial schema
-- Postgres / Supabase. All money in EGP, all times in the route's timezone
-- (Africa/Cairo by default). Students write ONLY through the RPC functions
-- below; staff manage configuration tables directly under RLS.
-- =====================================================================

create schema if not exists private;

-- ---------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------
create type public.staff_role        as enum ('owner', 'manager', 'assistant');
create type public.account_status    as enum ('active', 'suspended');
create type public.carrier_of_record as enum ('company', 'operator');
create type public.vehicle_kind      as enum ('microbus', 'high_roof', 'bus');
create type public.order_status      as enum ('pending_payment', 'payment_submitted', 'paid', 'cancelled');
create type public.booking_status    as enum ('active', 'cancelled_by_student', 'cancelled_by_company', 'cancelled_unpaid');
create type public.payment_method    as enum ('instapay', 'wallet', 'cash', 'gateway');
create type public.payment_status    as enum ('submitted', 'confirmed', 'rejected');
create type public.refund_status     as enum ('awaiting_owner', 'pending', 'paid_out', 'rejected');
create type public.trip_direction    as enum ('to_campus', 'from_campus');
create type public.trip_status       as enum ('planned', 'departed', 'arrived', 'cancelled');
create type public.attendance_status as enum ('unknown', 'present', 'absent');
create type public.complaint_status  as enum ('open', 'in_progress', 'closed');

-- ---------------------------------------------------------------------
-- People
-- ---------------------------------------------------------------------
create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text not null check (length(trim(full_name)) >= 3),
  phone       text not null unique,
  university  text not null check (length(trim(university)) >= 2),
  status      public.account_status not null default 'active',
  created_at  timestamptz not null default now()
);

create table public.staff (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  role          public.staff_role not null,
  display_name  text not null,
  created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Network: routes → zones → stops, and return slots per route
-- ---------------------------------------------------------------------
create table public.routes (
  id                  uuid primary key default gen_random_uuid(),
  name                text not null unique,
  destination         text not null,
  carrier             public.carrier_of_record not null default 'company',
  timezone            text not null default 'Africa/Cairo',
  -- Postgres dow: 0=Sunday … 6=Saturday. Default = Saturday→Thursday.
  operating_dows      smallint[] not null default '{6,0,1,2,3,4}',
  -- Weekly booking closes N days before the Saturday week start at cutoff_time.
  cutoff_days_before  smallint not null default 2 check (cutoff_days_before between 1 and 6),
  cutoff_time         time not null default '22:00',
  -- Late booking for a day closes the evening before at late_cutoff_time.
  late_cutoff_time    time not null default '20:00',
  is_active           boolean not null default true,
  created_at          timestamptz not null default now()
);

create table public.zones (
  id              uuid primary key default gen_random_uuid(),
  route_id        uuid not null references public.routes (id),
  name            text not null,
  departure_time  time not null,
  sort_order      int not null default 0,
  is_active       boolean not null default true,
  unique (route_id, name)
);

create table public.stops (
  id            uuid primary key default gen_random_uuid(),
  zone_id       uuid not null references public.zones (id),
  name          text not null,
  sort_order    int not null default 0,
  location_url  text,
  is_active     boolean not null default true,
  unique (zone_id, name)
);

create table public.return_slots (
  id                     uuid primary key default gen_random_uuid(),
  route_id               uuid not null references public.routes (id),
  departs_at             time not null,
  is_main                boolean not null default false,
  -- Early slot (e.g. 14:30) runs only when its students fill a vehicle.
  requires_full_vehicle  boolean not null default false,
  is_active              boolean not null default true,
  unique (route_id, departs_at)
);

-- Price history: never updated in place; the newest rule whose
-- effective_from <= booking time wins. Bookings keep a price snapshot.
create table public.price_rules (
  id              uuid primary key default gen_random_uuid(),
  route_id        uuid not null references public.routes (id),
  price_per_day   numeric(10,2) not null check (price_per_day > 0),
  late_surcharge  numeric(10,2) not null default 0 check (late_surcharge >= 0),
  effective_from  timestamptz not null,
  note            text,
  created_by      uuid references auth.users (id) default auth.uid(),
  created_at      timestamptz not null default now()
);
create index price_rules_lookup on public.price_rules (route_id, effective_from desc);

-- ---------------------------------------------------------------------
-- Operators and vehicles
-- ---------------------------------------------------------------------
create table public.operators (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique,
  phone       text,
  notes       text,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

create table public.vehicle_types (
  id             uuid primary key default gen_random_uuid(),
  kind           public.vehicle_kind not null unique,
  name           text not null,
  default_seats  smallint not null check (default_seats > 0)
);

-- Owner-only: daily rate per vehicle type and operator, with history.
create table public.vehicle_type_rates (
  id               uuid primary key default gen_random_uuid(),
  operator_id      uuid not null references public.operators (id),
  vehicle_type_id  uuid not null references public.vehicle_types (id),
  daily_rate       numeric(10,2) not null check (daily_rate > 0),
  effective_from   date not null,
  created_by       uuid references auth.users (id) default auth.uid(),
  created_at       timestamptz not null default now(),
  unique (operator_id, vehicle_type_id, effective_from)
);

create table public.vehicles (
  id               uuid primary key default gen_random_uuid(),
  operator_id      uuid not null references public.operators (id),
  vehicle_type_id  uuid not null references public.vehicle_types (id),
  plate            text not null unique,
  seats            smallint not null check (seats > 0),
  driver_name      text,
  driver_phone     text,
  is_active        boolean not null default true
);

-- ---------------------------------------------------------------------
-- Orders (one per student per week), bookings (one per day), money
-- ---------------------------------------------------------------------
create table public.orders (
  id              uuid primary key default gen_random_uuid(),
  student_id      uuid not null references public.profiles (id),
  route_id        uuid not null references public.routes (id),
  week_start      date not null check (extract(dow from week_start) = 6),
  reference_code  text not null unique,
  total_amount    numeric(10,2) not null default 0 check (total_amount >= 0),
  status          public.order_status not null default 'pending_payment',
  is_late         boolean not null default false,
  pay_by          timestamptz not null,
  created_at      timestamptz not null default now()
);
create index orders_student on public.orders (student_id, week_start desc);
create index orders_unpaid on public.orders (pay_by) where status = 'pending_payment';

create table public.bookings (
  id              uuid primary key default gen_random_uuid(),
  order_id        uuid not null references public.orders (id) on delete cascade,
  student_id      uuid not null references public.profiles (id),
  route_id        uuid not null references public.routes (id),
  service_date    date not null,
  stop_id         uuid not null references public.stops (id),
  return_slot_id  uuid not null references public.return_slots (id),
  price           numeric(10,2) not null check (price >= 0),
  status          public.booking_status not null default 'active',
  created_at      timestamptz not null default now(),
  cancelled_at    timestamptz
);
create unique index bookings_one_active_per_day
  on public.bookings (student_id, service_date) where status = 'active';
create index bookings_by_day on public.bookings (route_id, service_date) where status = 'active';
create index bookings_by_order on public.bookings (order_id);

create table public.payments (
  id                uuid primary key default gen_random_uuid(),
  order_id          uuid not null references public.orders (id),
  method            public.payment_method not null,
  amount            numeric(10,2) not null check (amount > 0),
  transaction_ref   text,
  status            public.payment_status not null default 'submitted',
  submitted_by      uuid references auth.users (id) default auth.uid(),
  reviewed_by       uuid references auth.users (id),
  reviewed_at       timestamptz,
  rejection_reason  text,
  created_at        timestamptz not null default now()
);
create unique index payments_one_open_per_order on public.payments (order_id) where status = 'submitted';
-- The same transfer reference cannot pay two orders.
create unique index payments_ref_once
  on public.payments (method, transaction_ref)
  where transaction_ref is not null and status <> 'rejected';

create table public.refunds (
  id            uuid primary key default gen_random_uuid(),
  booking_id    uuid references public.bookings (id),
  order_id      uuid not null references public.orders (id),
  amount        numeric(10,2) not null check (amount > 0),
  reason        text not null,
  policy_based  boolean not null,
  status        public.refund_status not null,
  requested_by  uuid references auth.users (id) default auth.uid(),
  approved_by   uuid references auth.users (id),
  paid_out_by   uuid references auth.users (id),
  paid_out_at   timestamptz,
  created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Operations: trips, passengers, captains, issues
-- ---------------------------------------------------------------------
create table public.trips (
  id              uuid primary key default gen_random_uuid(),
  route_id        uuid not null references public.routes (id),
  service_date    date not null,
  direction       public.trip_direction not null,
  zone_id         uuid references public.zones (id),
  return_slot_id  uuid references public.return_slots (id),
  vehicle_id      uuid references public.vehicles (id),
  captain_id      uuid references public.profiles (id),
  status          public.trip_status not null default 'planned',
  departed_at     timestamptz,
  arrived_at      timestamptz,
  created_at      timestamptz not null default now(),
  check (
    (direction = 'to_campus'   and zone_id is not null and return_slot_id is null) or
    (direction = 'from_campus' and return_slot_id is not null and zone_id is null)
  )
);
create index trips_by_day on public.trips (route_id, service_date);

create table public.trip_passengers (
  trip_id     uuid not null references public.trips (id) on delete cascade,
  booking_id  uuid not null references public.bookings (id),
  attendance  public.attendance_status not null default 'unknown',
  marked_by   uuid references auth.users (id),
  marked_at   timestamptz,
  primary key (trip_id, booking_id)
);

create table public.trip_issues (
  id           uuid primary key default gen_random_uuid(),
  trip_id      uuid not null references public.trips (id),
  reported_by  uuid references auth.users (id) default auth.uid(),
  kind         text not null check (kind in ('delay', 'breakdown', 'other')),
  note         text,
  created_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Feedback and demand
-- ---------------------------------------------------------------------
create table public.complaints (
  id          uuid primary key default gen_random_uuid(),
  student_id  uuid not null references public.profiles (id) default auth.uid(),
  trip_id     uuid references public.trips (id),
  body        text not null check (length(trim(body)) > 0),
  status      public.complaint_status not null default 'open',
  handled_by  uuid references auth.users (id),
  resolution  text,
  created_at  timestamptz not null default now()
);

create table public.route_requests (
  id           uuid primary key default gen_random_uuid(),
  student_id   uuid not null references public.profiles (id) default auth.uid(),
  destination  text not null,
  area         text not null,
  created_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Audit log (who changed money, prices, rates, staff)
-- ---------------------------------------------------------------------
create table public.audit_log (
  id          bigint generated always as identity primary key,
  actor       uuid,
  action      text not null,
  table_name  text not null,
  row_id      text,
  old_data    jsonb,
  new_data    jsonb,
  at          timestamptz not null default now()
);

create function private.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log (actor, action, table_name, row_id, old_data, new_data)
  values (
    auth.uid(), tg_op, tg_table_name,
    case when tg_op = 'DELETE' then to_jsonb(old) ->> 'id' else to_jsonb(new) ->> 'id' end,
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end
  );
  return coalesce(new, old);
end $$;

create trigger audit_price_rules        after insert or update or delete on public.price_rules        for each row execute function private.audit();
create trigger audit_vehicle_type_rates after insert or update or delete on public.vehicle_type_rates for each row execute function private.audit();
create trigger audit_payments           after insert or update or delete on public.payments           for each row execute function private.audit();
create trigger audit_refunds            after insert or update or delete on public.refunds            for each row execute function private.audit();
create trigger audit_orders             after update of status or delete on public.orders            for each row execute function private.audit();
create trigger audit_staff              after insert or update or delete on public.staff              for each row execute function private.audit();
create trigger audit_routes             after insert or update or delete on public.routes             for each row execute function private.audit();

-- =====================================================================
-- Helpers
-- =====================================================================
create function private.is_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.staff where user_id = auth.uid());
$$;

create function private.is_owner() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.staff where user_id = auth.uid() and role = 'owner');
$$;

create function private.require_staff() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_staff() then raise exception 'forbidden'; end if;
end $$;

-- Thursday 22:00 (by default) before the Saturday week start, as an instant.
create function public.week_cutoff(p_route uuid, p_week_start date) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select ((p_week_start - r.cutoff_days_before) + r.cutoff_time) at time zone r.timezone
  from public.routes r where r.id = p_route;
$$;

-- 20:00 (by default) the evening before the service date, as an instant.
create function public.late_cutoff(p_route uuid, p_service_date date) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select ((p_service_date - 1) + r.late_cutoff_time) at time zone r.timezone
  from public.routes r where r.id = p_route;
$$;

create function public.current_price(p_route uuid, p_at timestamptz default now())
returns table (price_per_day numeric, late_surcharge numeric)
language sql stable security definer set search_path = '' as $$
  select pr.price_per_day, pr.late_surcharge
  from public.price_rules pr
  where pr.route_id = p_route and pr.effective_from <= p_at
  order by pr.effective_from desc
  limit 1;
$$;

-- Late bookings may only take empty seats on vehicles already planned for
-- the zone that day. Locks the zone's trips so two late bookers serialize.
create function private.assert_seat_available(p_route uuid, p_date date, p_zone uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_seats  int;
  v_booked int;
begin
  perform 1 from public.trips t
   where t.route_id = p_route and t.service_date = p_date
     and t.direction = 'to_campus' and t.zone_id = p_zone and t.status <> 'cancelled'
   for update;

  select coalesce(sum(v.seats), 0) into v_seats
    from public.trips t join public.vehicles v on v.id = t.vehicle_id
   where t.route_id = p_route and t.service_date = p_date
     and t.direction = 'to_campus' and t.zone_id = p_zone and t.status <> 'cancelled';

  select count(*) into v_booked
    from public.bookings b join public.stops s on s.id = b.stop_id
   where b.route_id = p_route and b.service_date = p_date
     and b.status = 'active' and s.zone_id = p_zone;

  if v_booked >= v_seats then raise exception 'no_seats_left'; end if;
end $$;

create function private.new_reference_code() returns text
language plpgsql volatile security definer set search_path = '' as $$
declare v_code text;
begin
  loop
    v_code := 'MI-' || lpad((floor(random() * 1000000))::int::text, 6, '0');
    exit when not exists (select 1 from public.orders where reference_code = v_code);
  end loop;
  return v_code;
end $$;

-- =====================================================================
-- Student RPCs
-- =====================================================================

-- Called right after phone OTP sign-in. Phone comes from auth, not the client.
create function public.register_profile(p_full_name text, p_university text)
returns public.profiles
language plpgsql security definer set search_path = '' as $$
declare
  v_phone   text;
  v_profile public.profiles;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select u.phone into v_phone from auth.users u where u.id = auth.uid();
  if v_phone is null or v_phone = '' then raise exception 'phone_required'; end if;

  insert into public.profiles (id, full_name, phone, university)
  values (auth.uid(), trim(p_full_name), v_phone, trim(p_university))
  on conflict (id) do update
    set full_name = excluded.full_name, university = excluded.university
  returning * into v_profile;
  return v_profile;
end $$;

-- p_items: [{"date":"2027-02-06","stop_id":"…","return_slot_id":"…"}, …]
create function public.create_order(p_route uuid, p_week_start date, p_items jsonb)
returns public.orders
language plpgsql security definer set search_path = '' as $$
declare
  v_uid      uuid := auth.uid();
  v_now      timestamptz := now();
  v_route    public.routes;
  v_cutoff   timestamptz;
  v_is_late  boolean;
  v_price    numeric;
  v_extra    numeric;
  v_unit     numeric;
  v_pay_by   timestamptz;
  v_order    public.orders;
  v_item     jsonb;
  v_date     date;
  v_stop     uuid;
  v_slot     uuid;
  v_zone     uuid;
  v_count    int := 0;
begin
  if v_uid is null then raise exception 'not_authenticated'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'active') then
    raise exception 'account_not_active';
  end if;

  select * into v_route from public.routes where id = p_route and is_active;
  if not found then raise exception 'route_not_found'; end if;
  if extract(dow from p_week_start) <> 6 then raise exception 'week_must_start_saturday'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'no_days_selected';
  end if;

  v_cutoff  := public.week_cutoff(p_route, p_week_start);
  v_is_late := v_now >= v_cutoff;

  select cp.price_per_day, cp.late_surcharge into v_price, v_extra
    from public.current_price(p_route, v_now) cp;
  if v_price is null then raise exception 'no_price_configured'; end if;
  v_unit   := v_price + case when v_is_late then v_extra else 0 end;
  v_pay_by := case when v_is_late then null else v_cutoff end;

  -- Pass 1: validate every day and work out the payment deadline.
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_date := (v_item ->> 'date')::date;
    v_stop := (v_item ->> 'stop_id')::uuid;
    v_slot := (v_item ->> 'return_slot_id')::uuid;

    if v_date < p_week_start or v_date > p_week_start + 6 then raise exception 'date_outside_week'; end if;
    if not (extract(dow from v_date)::smallint = any (v_route.operating_dows)) then
      raise exception 'not_an_operating_day';
    end if;

    select z.id into v_zone
      from public.stops s join public.zones z on z.id = s.zone_id
     where s.id = v_stop and s.is_active and z.is_active and z.route_id = p_route;
    if v_zone is null then raise exception 'invalid_stop'; end if;

    if not exists (select 1 from public.return_slots rs
                    where rs.id = v_slot and rs.route_id = p_route and rs.is_active) then
      raise exception 'invalid_return_slot';
    end if;

    if v_is_late then
      if v_now >= public.late_cutoff(p_route, v_date) then raise exception 'late_booking_closed'; end if;
      perform private.assert_seat_available(p_route, v_date, v_zone);
      v_pay_by := least(v_pay_by, public.late_cutoff(p_route, v_date));
    end if;
  end loop;

  insert into public.orders (student_id, route_id, week_start, reference_code, status, is_late, pay_by)
  values (v_uid, p_route, p_week_start, private.new_reference_code(), 'pending_payment', v_is_late, v_pay_by)
  returning * into v_order;

  -- Pass 2: create the day bookings with the price snapshot.
  begin
    for v_item in select value from jsonb_array_elements(p_items) loop
      insert into public.bookings (order_id, student_id, route_id, service_date, stop_id, return_slot_id, price)
      values (v_order.id, v_uid, p_route, (v_item ->> 'date')::date,
              (v_item ->> 'stop_id')::uuid, (v_item ->> 'return_slot_id')::uuid, v_unit);
      v_count := v_count + 1;
    end loop;
  exception when unique_violation then
    raise exception 'day_already_booked';
  end;

  update public.orders set total_amount = v_unit * v_count
   where id = v_order.id
  returning * into v_order;
  return v_order;
end $$;

-- Student reports an InstaPay / wallet transfer; staff confirms it later.
create function public.submit_payment(p_order uuid, p_method public.payment_method, p_transaction_ref text)
returns public.payments
language plpgsql security definer set search_path = '' as $$
declare
  v_order   public.orders;
  v_payment public.payments;
begin
  if p_method not in ('instapay', 'wallet') then raise exception 'method_not_allowed'; end if;
  if length(trim(coalesce(p_transaction_ref, ''))) < 4 then raise exception 'transaction_ref_required'; end if;

  select * into v_order from public.orders
   where id = p_order and student_id = auth.uid()
   for update;
  if not found then raise exception 'order_not_found'; end if;
  if v_order.status <> 'pending_payment' then raise exception 'order_not_awaiting_payment'; end if;
  if now() >= v_order.pay_by then raise exception 'payment_deadline_passed'; end if;

  begin
    insert into public.payments (order_id, method, amount, transaction_ref, status)
    values (p_order, p_method, v_order.total_amount, trim(p_transaction_ref), 'submitted')
    returning * into v_payment;
  exception when unique_violation then
    raise exception 'transaction_ref_already_used';
  end;

  update public.orders set status = 'payment_submitted' where id = p_order;
  return v_payment;
end $$;

-- Cancel one day. Before the weekly cutoff only. A paid day becomes a
-- policy refund that staff pays out; an unpaid day just shrinks the order.
create function public.cancel_booking(p_booking uuid)
returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  v_booking public.bookings;
  v_order   public.orders;
  v_left    numeric;
begin
  select * into v_booking from public.bookings
   where id = p_booking and student_id = auth.uid()
   for update;
  if not found then raise exception 'booking_not_found'; end if;
  if v_booking.status <> 'active' then raise exception 'booking_not_active'; end if;

  select * into v_order from public.orders where id = v_booking.order_id for update;
  if now() >= public.week_cutoff(v_order.route_id, v_order.week_start) then
    raise exception 'cancellation_closed';
  end if;
  if v_order.status = 'payment_submitted' then raise exception 'payment_under_review'; end if;

  update public.bookings set status = 'cancelled_by_student', cancelled_at = now()
   where id = p_booking
  returning * into v_booking;

  if v_order.status = 'paid' then
    insert into public.refunds (booking_id, order_id, amount, reason, policy_based, status)
    values (p_booking, v_order.id, v_booking.price, 'student_cancel_before_cutoff', true, 'pending');
  else
    select coalesce(sum(price), 0) into v_left
      from public.bookings where order_id = v_order.id and status = 'active';
    update public.orders
       set total_amount = v_left,
           status = case when v_left = 0 then 'cancelled'::public.order_status else status end
     where id = v_order.id;
  end if;
  return v_booking;
end $$;

-- The trips the signed-in student rides today, with driver details.
-- Driver data is shown only on the day and only to that vehicle's riders.
create function public.my_trips_today()
returns table (
  trip_id uuid, direction public.trip_direction, departs_at time, label text,
  plate text, driver_name text, driver_phone text, is_captain boolean
)
language sql stable security definer set search_path = '' as $$
  select t.id, t.direction,
         coalesce(z.departure_time, rs.departs_at),
         coalesce(z.name, r.destination),
         v.plate, v.driver_name, v.driver_phone,
         coalesce(t.captain_id = auth.uid(), false)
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
     and b.service_date = (now() at time zone r.timezone)::date;
$$;

-- =====================================================================
-- Captain RPCs (trip captain is a student assigned by staff)
-- =====================================================================
create function private.require_trip_captain(p_trip uuid) returns public.trips
language plpgsql security definer set search_path = '' as $$
declare v_trip public.trips; v_tz text;
begin
  select t.* into v_trip from public.trips t where t.id = p_trip for update;
  if not found then raise exception 'trip_not_found'; end if;
  if private.is_staff() then return v_trip; end if;
  if v_trip.captain_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  select r.timezone into v_tz from public.routes r where r.id = v_trip.route_id;
  if v_trip.service_date <> (now() at time zone v_tz)::date then raise exception 'not_trip_day'; end if;
  return v_trip;
end $$;

create function public.mark_attendance(p_trip uuid, p_booking uuid, p_attendance public.attendance_status)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_trip_captain(p_trip);
  update public.trip_passengers
     set attendance = p_attendance, marked_by = auth.uid(), marked_at = now()
   where trip_id = p_trip and booking_id = p_booking;
  if not found then raise exception 'passenger_not_on_trip'; end if;
end $$;

create function public.trip_event(p_trip uuid, p_event text)
returns public.trips
language plpgsql security definer set search_path = '' as $$
declare v_trip public.trips;
begin
  perform private.require_trip_captain(p_trip);
  if p_event = 'departed' then
    update public.trips set status = 'departed', departed_at = now() where id = p_trip returning * into v_trip;
  elsif p_event = 'arrived' then
    update public.trips set status = 'arrived', arrived_at = now() where id = p_trip returning * into v_trip;
  else
    raise exception 'unknown_event';
  end if;
  return v_trip;
end $$;

create function public.report_trip_issue(p_trip uuid, p_kind text, p_note text default null)
returns public.trip_issues
language plpgsql security definer set search_path = '' as $$
declare v_issue public.trip_issues;
begin
  perform private.require_trip_captain(p_trip);
  insert into public.trip_issues (trip_id, kind, note) values (p_trip, p_kind, p_note)
  returning * into v_issue;
  return v_issue;
end $$;

-- =====================================================================
-- Staff RPCs (money)
-- =====================================================================
create function public.confirm_payment(p_payment uuid)
returns public.payments
language plpgsql security definer set search_path = '' as $$
declare v_payment public.payments;
begin
  perform private.require_staff();
  select * into v_payment from public.payments where id = p_payment for update;
  if not found then raise exception 'payment_not_found'; end if;
  if v_payment.status <> 'submitted' then raise exception 'payment_not_pending'; end if;

  update public.payments
     set status = 'confirmed', reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_payment
  returning * into v_payment;
  update public.orders set status = 'paid' where id = v_payment.order_id;
  return v_payment;
end $$;

create function public.reject_payment(p_payment uuid, p_reason text)
returns public.payments
language plpgsql security definer set search_path = '' as $$
declare
  v_payment public.payments;
  v_order   public.orders;
begin
  perform private.require_staff();
  select * into v_payment from public.payments where id = p_payment for update;
  if not found then raise exception 'payment_not_found'; end if;
  if v_payment.status <> 'submitted' then raise exception 'payment_not_pending'; end if;

  update public.payments
     set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
   where id = p_payment
  returning * into v_payment;

  select * into v_order from public.orders where id = v_payment.order_id for update;
  if now() < v_order.pay_by then
    update public.orders set status = 'pending_payment' where id = v_order.id;
  else
    update public.orders set status = 'cancelled' where id = v_order.id;
    update public.bookings set status = 'cancelled_unpaid', cancelled_at = now()
     where order_id = v_order.id and status = 'active';
  end if;
  return v_payment;
end $$;

create function public.record_cash_payment(p_order uuid, p_amount numeric)
returns public.payments
language plpgsql security definer set search_path = '' as $$
declare
  v_order   public.orders;
  v_payment public.payments;
begin
  perform private.require_staff();
  select * into v_order from public.orders where id = p_order for update;
  if not found then raise exception 'order_not_found'; end if;
  if v_order.status <> 'pending_payment' then raise exception 'order_not_awaiting_payment'; end if;
  if p_amount <> v_order.total_amount then raise exception 'amount_mismatch'; end if;

  insert into public.payments (order_id, method, amount, status, reviewed_by, reviewed_at)
  values (p_order, 'cash', p_amount, 'confirmed', auth.uid(), now())
  returning * into v_payment;
  update public.orders set status = 'paid' where id = p_order;
  return v_payment;
end $$;

-- Policy refunds (and owner-approved exceptions) can be paid out by any staff.
create function public.mark_refund_paid(p_refund uuid)
returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare v_refund public.refunds;
begin
  perform private.require_staff();
  select * into v_refund from public.refunds where id = p_refund for update;
  if not found then raise exception 'refund_not_found'; end if;
  if v_refund.status <> 'pending' then raise exception 'refund_not_pending'; end if;
  if not v_refund.policy_based and v_refund.approved_by is null then
    raise exception 'owner_approval_required';
  end if;

  update public.refunds set status = 'paid_out', paid_out_by = auth.uid(), paid_out_at = now()
   where id = p_refund
  returning * into v_refund;
  return v_refund;
end $$;

-- Exception refund (outside policy): an assistant's request waits for an owner.
create function public.request_exception_refund(p_order uuid, p_booking uuid, p_amount numeric, p_reason text)
returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare v_refund public.refunds; v_owner boolean := private.is_owner();
begin
  perform private.require_staff();
  insert into public.refunds (booking_id, order_id, amount, reason, policy_based, status, approved_by)
  values (p_booking, p_order, p_amount, p_reason, false,
          case when v_owner then 'pending'::public.refund_status else 'awaiting_owner'::public.refund_status end,
          case when v_owner then auth.uid() end)
  returning * into v_refund;
  return v_refund;
end $$;

create function public.approve_refund(p_refund uuid)
returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare v_refund public.refunds;
begin
  if not private.is_owner() then raise exception 'forbidden'; end if;
  update public.refunds set status = 'pending', approved_by = auth.uid()
   where id = p_refund and status = 'awaiting_owner'
  returning * into v_refund;
  if not found then raise exception 'refund_not_awaiting_owner'; end if;
  return v_refund;
end $$;

create function public.set_student_status(p_student uuid, p_status public.account_status)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_staff();
  update public.profiles set status = p_status where id = p_student;
  if not found then raise exception 'student_not_found'; end if;
end $$;

-- Run by the scheduler (pg_cron) — not exposed to app users.
-- Cancels orders still unpaid at their deadline. Orders whose transfer
-- is awaiting review ('payment_submitted') are left alone.
create function private.cancel_unpaid_orders() returns int
language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  with expired as (
    update public.orders set status = 'cancelled'
     where status = 'pending_payment' and pay_by <= now()
    returning id
  )
  update public.bookings b set status = 'cancelled_unpaid', cancelled_at = now()
    from expired e
   where b.order_id = e.id and b.status = 'active';
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- =====================================================================
-- Privileges and Row Level Security
-- =====================================================================
revoke all on schema private from public;
grant usage on schema private to authenticated;
revoke execute on all functions in schema private from public;
grant execute on function private.is_staff(), private.is_owner() to authenticated;

revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;

revoke all on all tables in schema public from anon;

-- Newer Supabase projects no longer grant table access to `authenticated`
-- by default, so grant it explicitly; RLS policies below decide which rows.
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Students never write money/booking tables directly; RPCs do.
revoke insert, update, delete on public.orders, public.bookings, public.payments,
  public.refunds, public.audit_log, public.trip_issues
  from authenticated;
revoke insert, update, delete on public.profiles from authenticated;

alter table public.profiles           enable row level security;
alter table public.staff              enable row level security;
alter table public.routes             enable row level security;
alter table public.zones              enable row level security;
alter table public.stops              enable row level security;
alter table public.return_slots       enable row level security;
alter table public.price_rules        enable row level security;
alter table public.operators          enable row level security;
alter table public.vehicle_types      enable row level security;
alter table public.vehicle_type_rates enable row level security;
alter table public.vehicles           enable row level security;
alter table public.orders             enable row level security;
alter table public.bookings           enable row level security;
alter table public.payments           enable row level security;
alter table public.refunds            enable row level security;
alter table public.trips              enable row level security;
alter table public.trip_passengers    enable row level security;
alter table public.trip_issues        enable row level security;
alter table public.complaints         enable row level security;
alter table public.route_requests     enable row level security;
alter table public.audit_log          enable row level security;

-- Profiles
create policy profiles_self_read  on public.profiles for select to authenticated
  using (id = auth.uid() or private.is_staff());

-- Staff table
create policy staff_read   on public.staff for select to authenticated
  using (user_id = auth.uid() or private.is_owner());
create policy staff_manage on public.staff for all to authenticated
  using (private.is_owner()) with check (private.is_owner());

-- Network config: everyone signed in reads active rows; staff manage.
create policy routes_read  on public.routes for select to authenticated using (is_active or private.is_staff());
create policy routes_write on public.routes for all to authenticated
  using (private.is_owner()) with check (private.is_owner());

create policy zones_read  on public.zones for select to authenticated using (is_active or private.is_staff());
create policy zones_write on public.zones for all to authenticated
  using (private.is_staff()) with check (private.is_staff());

create policy stops_read  on public.stops for select to authenticated using (is_active or private.is_staff());
create policy stops_write on public.stops for all to authenticated
  using (private.is_staff()) with check (private.is_staff());

create policy return_slots_read  on public.return_slots for select to authenticated using (is_active or private.is_staff());
create policy return_slots_write on public.return_slots for all to authenticated
  using (private.is_owner()) with check (private.is_owner());

-- Prices: readable by all signed in; only owners add rules (insert-only history).
create policy price_rules_read   on public.price_rules for select to authenticated using (true);
create policy price_rules_insert on public.price_rules for insert to authenticated with check (private.is_owner());

-- Operators / vehicles: staff only. Rates: owners only (assistant can't see margins).
create policy operators_read      on public.operators for select to authenticated using (private.is_staff());
create policy operators_write     on public.operators for all to authenticated
  using (private.is_owner()) with check (private.is_owner());
create policy vehicle_types_read  on public.vehicle_types for select to authenticated using (private.is_staff());
create policy vehicle_types_write on public.vehicle_types for all to authenticated
  using (private.is_owner()) with check (private.is_owner());
create policy rates_owner         on public.vehicle_type_rates for all to authenticated
  using (private.is_owner()) with check (private.is_owner());
create policy vehicles_staff      on public.vehicles for all to authenticated
  using (private.is_staff()) with check (private.is_staff());

-- Orders / bookings / payments / refunds: own rows or staff (read only; writes via RPC).
create policy orders_read   on public.orders   for select to authenticated using (student_id = auth.uid() or private.is_staff());
create policy bookings_read on public.bookings for select to authenticated using (student_id = auth.uid() or private.is_staff());
create policy payments_read on public.payments for select to authenticated
  using (private.is_staff() or exists (select 1 from public.orders o where o.id = order_id and o.student_id = auth.uid()));
create policy refunds_read  on public.refunds  for select to authenticated
  using (private.is_staff() or exists (select 1 from public.orders o where o.id = order_id and o.student_id = auth.uid()));

-- Trips: staff manage; captains/students use RPCs.
create policy trips_staff            on public.trips for all to authenticated
  using (private.is_staff()) with check (private.is_staff());
create policy trip_passengers_read   on public.trip_passengers for select to authenticated using (private.is_staff());
create policy trip_issues_read       on public.trip_issues for select to authenticated using (private.is_staff());

-- Staff write trip_passengers directly when building manifests.
create policy trip_passengers_staff_write on public.trip_passengers for all to authenticated
  using (private.is_staff()) with check (private.is_staff());

-- Complaints and route requests
create policy complaints_insert on public.complaints for insert to authenticated with check (student_id = auth.uid());
create policy complaints_read   on public.complaints for select to authenticated using (student_id = auth.uid() or private.is_staff());
create policy complaints_staff  on public.complaints for update to authenticated
  using (private.is_staff()) with check (private.is_staff());

create policy route_requests_insert on public.route_requests for insert to authenticated with check (student_id = auth.uid());
create policy route_requests_read   on public.route_requests for select to authenticated using (student_id = auth.uid() or private.is_staff());

-- Audit log: owners only.
create policy audit_owner_read on public.audit_log for select to authenticated using (private.is_owner());

-- Scheduler-only function stays private (no grant to authenticated).
revoke execute on function private.cancel_unpaid_orders() from authenticated;
