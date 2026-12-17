-- Students page: alphabetical (Latin, then Arabic; "طالب 2" before "طالب 10").
create collation if not exists public.natural (provider = icu, locale = 'und-u-kn-true');

create or replace function public.staff_students()
returns table(id uuid, full_name text, phone text, university text, status account_status, created_at timestamptz, upcoming integer)
language sql stable security definer set search_path to ''
as $$
  select p.id, p.full_name, p.phone, p.university, p.status, p.created_at,
         (select count(*)::int from public.bookings b join public.orders o on o.id = b.order_id
           where b.student_id = p.id and b.status = 'active' and o.status <> 'cancelled'
             and b.service_date >= (now() at time zone 'Africa/Cairo')::date)
    from public.profiles p
   where private.is_staff() and not exists (select 1 from public.staff s where s.user_id = p.id)
   order by p.full_name collate public.natural, p.created_at;
$$;
