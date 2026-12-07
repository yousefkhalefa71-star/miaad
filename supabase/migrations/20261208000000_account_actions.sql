-- A student deletes their own account from the app (Account → حذف الحساب).
-- Refused while they have an upcoming booking or an unpaid order, so refunds stay right.
-- With no history the login is deleted outright. If money or complaint records point
-- at them, those stay for the books and the account is anonymized and locked instead;
-- either way the mobile is free to sign up again.
create function public.delete_my_account()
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
  begin
    delete from auth.users where id = v_me;  -- profile goes with it (on delete cascade)
  exception when foreign_key_violation then
    update public.profiles
       set full_name = 'حساب محذوف', phone = 'deleted-' || v_me, status = 'suspended'
     where id = v_me;
    update auth.users
       set email = 'deleted-' || v_me || '@phone.miaad.app', phone = null,
           encrypted_password = '', banned_until = '2999-01-01'
     where id = v_me;
  end;
end $$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
