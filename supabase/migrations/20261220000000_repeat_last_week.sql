-- The closing-evening reminder: students who booked before can repeat their days in one tap.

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
  if extract(hour from v_now) <> 19 then return 0; end if;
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
         case when exists (select 1 from public.orders o where o.student_id = p.id and o.status <> 'cancelled')
              then 'دوس هنا واحجز نفس أيامك بدوسة، وادفع قبل ' || v_clock || '.'
              else 'لو هتركب الأسبوع الجاي احجز وادفع قبل ' || v_clock || '.' end, p_now
    from public.profiles p
   where p.status = 'active'
     and not exists (select 1 from public.staff s where s.user_id = p.id)
     and not exists (select 1 from public.orders o where o.student_id = p.id and o.week_start = v_week and o.status <> 'cancelled');
  get diagnostics m = row_count;
  return n + m;
end $$;
revoke execute on function private.weekly_reminder(timestamptz) from public, authenticated;
