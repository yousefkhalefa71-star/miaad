-- Deleting an account also removes the phone-notification devices and, when booking history
-- keeps the profile, the university too (the privacy page promises both).
create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'not_authenticated'; end if;
  if exists (select 1 from public.staff where user_id = v_me) then raise exception 'staff_account'; end if;
  if exists (select 1 from public.bookings where student_id = v_me and status = 'active'
               and service_date >= (now() at time zone 'Africa/Cairo')::date)
     or exists (select 1 from public.orders where student_id = v_me
               and status in ('pending_payment', 'payment_submitted')) then
    raise exception 'has_upcoming_bookings';
  end if;

  delete from public.route_requests where student_id = v_me;
  delete from public.push_tokens where student_id = v_me;
  begin
    delete from auth.users where id = v_me;  -- profile goes with it (on delete cascade)
  exception when foreign_key_violation then
    update public.profiles
       set full_name = 'حساب محذوف', phone = 'deleted-' || v_me, university = 'محذوف', status = 'suspended'
     where id = v_me;
    update auth.users
       set email = 'deleted-' || v_me || '@phone.miaad.app', phone = null,
           encrypted_password = '', banned_until = '2999-01-01'
     where id = v_me;
  end;
end $$;
