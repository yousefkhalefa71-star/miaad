-- 1) A transfer rejected at the last minute (or after the deadline) no longer cancels the
--    booking on the spot: the student gets two hours to send a new one, but never past the
--    start of the first booked day. Late bookings (after the weekly cutoff) work the same.
-- 2) The pay reminder also goes out on Wednesday evening, so proofs don't all pile up on
--    Thursday night.

create or replace function public.reject_payment(p_payment uuid, p_reason text)
returns public.payments
language plpgsql security definer set search_path = '' as $$
declare
  v_payment public.payments;
  v_order   public.orders;
  v_pay_by  timestamptz;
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
  select least(greatest(v_order.pay_by, now() + interval '2 hours'),
               min(b.service_date)::timestamp at time zone r.timezone)
    into v_pay_by
    from public.bookings b join public.routes r on r.id = b.route_id
   where b.order_id = v_order.id and b.status = 'active'
   group by r.timezone;

  if v_pay_by > now() then
    update public.orders set status = 'pending_payment', pay_by = v_pay_by where id = v_order.id;
  else
    update public.orders set status = 'cancelled' where id = v_order.id;
    update public.bookings set status = 'cancelled_unpaid', cancelled_at = now()
     where order_id = v_order.id and status = 'active';
  end if;
  return v_payment;
end $$;

create or replace function private.notify_order_change()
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
      coalesce('السبب: ' || v_reason || '. ', '') || 'حوّل وارفع صورة تانية قبل '
      || case when new.pay_by < now() + interval '1 day'
              then private.arabic_clock((new.pay_by at time zone 'Africa/Cairo')::time)
              else 'القفل' end || '.');
  elsif old.status in ('pending_payment', 'payment_submitted') and new.status = 'cancelled' and new.pay_by <= now() then
    perform private.notify(new.student_id, 'cancelled_unpaid', 'حجزك اتلغى',
      'الحجز اتلغى لأن الدفع ما اتأكدش قبل القفل. تقدر تحجز تاني لو فيه مكان.');
  end if;
  return null;
end $$;

create or replace function private.weekly_reminder(p_now timestamptz default now())
returns int
language plpgsql security definer set search_path = '' as $$
declare
  r        public.routes;
  v_now    timestamp;
  v_week   date;
  v_cutoff timestamptz;
  v_clock  text;
  v_last   boolean;  -- the evening the week closes (else the evening before)
  n        int := 0;
  m        int;
begin
  select * into r from public.routes where is_active order by created_at limit 1;
  if not found then return 0; end if;
  v_now := p_now at time zone r.timezone;
  if extract(hour from v_now) <> 21 then return 0; end if;
  v_week := v_now::date + ((6 - extract(dow from v_now)::int + 7) % 7);  -- coming Saturday
  v_last := v_now::date = v_week - r.cutoff_days_before;
  if not v_last and v_now::date <> v_week - r.cutoff_days_before - 1 then return 0; end if;
  v_cutoff := public.week_cutoff(r.id, v_week);
  if v_cutoff <= p_now then return 0; end if;
  if exists (select 1 from public.notifications where kind = 'reminder' and created_at >= p_now - interval '6 hours') then
    return 0;
  end if;
  v_clock := private.arabic_clock((v_cutoff at time zone r.timezone)::time);

  insert into public.notifications (student_id, kind, title, body, created_at)
  select distinct o.student_id, 'reminder', 'ادفع قبل القفل ⏰',
         'حجز الأسبوع الجاي لسه ما اتدفعش. حوّل وارفع الصورة قبل ' || v_clock
         || case when v_last then ' النهارده وإلا هيتلغي.' else ' بكره، وبدري أحسن عشان المراجعة.' end, p_now
    from public.orders o
   where o.week_start = v_week and o.status = 'pending_payment';
  get diagnostics m = row_count;
  n := n + m;
  if not v_last then return n; end if;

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

revoke execute on function private.notify_order_change(), private.weekly_reminder(timestamptz) from public, authenticated;
