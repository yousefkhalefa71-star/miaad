-- Messages to the student inside the app (the bell on the home page):
-- payment confirmed or rejected, an unpaid order cancelled, a refund paid,
-- a complaint answered, and the reminder on the evening the week closes.

create table public.notifications (
  id          uuid primary key default gen_random_uuid(),
  student_id  uuid not null references public.profiles (id) on delete cascade,
  kind        text not null,
  title       text not null,
  body        text not null,
  read_at     timestamptz,
  created_at  timestamptz not null default now()
);
create index notifications_student on public.notifications (student_id, created_at desc);

alter table public.notifications enable row level security;
create policy notifications_own on public.notifications for select to authenticated
  using (student_id = (select auth.uid()));
revoke all on public.notifications from anon;
grant select on public.notifications to authenticated;

-- The app's bell updates while it's open (Realtime checks the policy above).
alter publication supabase_realtime add table public.notifications;

create function public.mark_notifications_read()
returns void
language sql security definer set search_path = '' as $$
  update public.notifications set read_at = now() where student_id = auth.uid() and read_at is null;
$$;

create function private.notify(p_student uuid, p_kind text, p_title text, p_body text)
returns void
language sql security definer set search_path = '' as $$
  insert into public.notifications (student_id, kind, title, body) values (p_student, p_kind, p_title, p_body);
$$;

-- "١١:٣٠ م" for a time of day.
create function private.arabic_clock(p_time time)
returns text
language sql immutable set search_path = '' as $$
  select translate(to_char(p_time, 'FMHH12:MI'), '0123456789', '٠١٢٣٤٥٦٧٨٩')
         || case when p_time < '12:00' then ' ص' else ' م' end;
$$;

create function private.notify_order_change()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_reason text;
begin
  if new.status = 'paid' and old.status <> 'paid' then
    perform private.notify(new.student_id, 'paid', 'الدفع اتأكد ✅', 'حجزك اتأكد وكرسيك محجوز.');
  elsif old.status = 'payment_submitted' and new.status = 'pending_payment' then
    select rejection_reason into v_reason from public.payments
     where order_id = new.id and status = 'rejected' order by reviewed_at desc nulls last limit 1;
    perform private.notify(new.student_id, 'payment_rejected', 'صورة التحويل اترفضت',
      coalesce('السبب: ' || v_reason || '. ', '') || 'حوّل وارفع صورة تانية قبل القفل.');
  elsif old.status in ('pending_payment', 'payment_submitted') and new.status = 'cancelled' and new.pay_by <= now() then
    perform private.notify(new.student_id, 'cancelled_unpaid', 'حجزك اتلغى',
      'الحجز اتلغى لأن الدفع ما اتأكدش قبل القفل. تقدر تحجز تاني لو فيه مكان.');
  end if;
  return null;
end $$;
create trigger orders_notify after update of status on public.orders
  for each row execute function private.notify_order_change();

create function private.notify_refund_paid()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'paid_out' and old.status <> 'paid_out' then
    perform private.notify((select student_id from public.orders where id = new.order_id), 'refund_paid',
      'رجعلك ' || translate(trim(to_char(new.amount, 'FM999999990.##'), '.'), '0123456789', '٠١٢٣٤٥٦٧٨٩') || ' ج',
      'المبلغ اتحوّل على نفس طريقة الدفع.');
  end if;
  return null;
end $$;
create trigger refunds_notify after update of status on public.refunds
  for each row execute function private.notify_refund_paid();

create function private.notify_complaint_closed()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'closed' and old.status <> 'closed' then
    perform private.notify(new.student_id, 'complaint_closed', 'رد الإدارة على رسالتك',
      coalesce(nullif(trim(new.resolution), ''), 'اتحلّت.'));
  end if;
  return null;
end $$;
create trigger complaints_notify after update of status on public.complaints
  for each row execute function private.notify_complaint_closed();

-- Runs every hour; does its work once, at 21:00 Cairo on the day the coming week closes.
-- Students who haven't paid are told to pay, students who haven't booked are told to book.
create function private.weekly_reminder(p_now timestamptz default now())
returns int
language plpgsql security definer set search_path = '' as $$
declare
  r        public.routes;
  v_now    timestamp;
  v_week   date;
  v_cutoff timestamptz;
  v_clock  text;
  n        int := 0;
  m        int;
begin
  select * into r from public.routes where is_active order by created_at limit 1;
  if not found then return 0; end if;
  v_now := p_now at time zone r.timezone;
  if extract(hour from v_now) <> 21 then return 0; end if;
  v_week := v_now::date + ((6 - extract(dow from v_now)::int + 7) % 7);  -- coming Saturday
  if v_now::date <> v_week - r.cutoff_days_before then return 0; end if;
  v_cutoff := public.week_cutoff(r.id, v_week);
  if v_cutoff <= p_now then return 0; end if;
  if exists (select 1 from public.notifications where kind = 'reminder' and created_at >= p_now - interval '6 hours') then
    return 0;
  end if;
  v_clock := private.arabic_clock((v_cutoff at time zone r.timezone)::time);

  insert into public.notifications (student_id, kind, title, body, created_at)
  select distinct o.student_id, 'reminder', 'ادفع قبل القفل ⏰',
         'حجز الأسبوع الجاي لسه ما اتدفعش. حوّل وارفع الصورة قبل ' || v_clock || ' النهارده وإلا هيتلغي.', p_now
    from public.orders o
   where o.week_start = v_week and o.status = 'pending_payment';
  get diagnostics m = row_count;
  n := n + m;

  insert into public.notifications (student_id, kind, title, body, created_at)
  select p.id, 'reminder', 'الحجز بيقفل النهارده ⏰',
         'لو هتركب الأسبوع الجاي احجز وادفع قبل ' || v_clock || '.', p_now
    from public.profiles p
   where p.status = 'active'
     and not exists (select 1 from public.staff s where s.user_id = p.id)
     and not exists (select 1 from public.orders o where o.student_id = p.id and o.week_start = v_week and o.status <> 'cancelled');
  get diagnostics m = row_count;
  return n + m;
end $$;

revoke execute on function public.mark_notifications_read() from public, anon;
grant execute on function public.mark_notifications_read() to authenticated;
revoke execute on function private.notify(uuid, text, text, text), private.arabic_clock(time),
  private.notify_order_change(), private.notify_refund_paid(), private.notify_complaint_closed(),
  private.weekly_reminder(timestamptz) from public, authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('weekly-reminder', '0 * * * *', 'select private.weekly_reminder()');
  end if;
end $$;
