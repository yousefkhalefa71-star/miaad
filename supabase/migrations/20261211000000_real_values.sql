-- Real working values replace the placeholders (agreed Dec 2026):
--   110 EGP/day + 10 late; weekly booking closes Thursday 23:30;
--   the tourism office's microbus (14 seats) at 1300 EGP/day. High-roof and bus
--   have no agreed rate yet, so they get none and the fleet plan won't suggest them.
alter table public.routes alter column cutoff_time set default '23:30';
update public.routes set cutoff_time = '23:30';

update public.price_rules set note = 'السعر الأول' where note = 'رقم عمل مبدئي';
insert into public.price_rules (route_id, price_per_day, late_surcharge, effective_from, note)
select r.id, 110, 10, now(), 'السعر الحالي'
  from public.routes r
 where not exists (select 1 from public.price_rules p where p.route_id = r.id and p.price_per_day = 110);

update public.operators set name = 'مكتب السياحة', notes = null where name = 'مكتب السياحة (تجريبي)';
delete from public.vehicle_type_rates where created_by is null and daily_rate in (1000, 1100, 1800);
insert into public.vehicle_type_rates (operator_id, vehicle_type_id, daily_rate, effective_from)
select o.id, vt.id, 1300, date '2026-01-01'
  from public.operators o, public.vehicle_types vt
 where o.name = 'مكتب السياحة' and vt.kind = 'microbus'
on conflict (operator_id, vehicle_type_id, effective_from) do update set daily_rate = excluded.daily_rate;
