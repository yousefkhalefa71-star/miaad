-- Development seed only. Numbers are the working figures from docs/business-model.md;
-- Pickup points and times are the real ones (same as migration 20261209000000_pickup_stops.sql).

insert into public.vehicle_types (kind, name, default_seats) values
  ('microbus',  'ميكروباص',  14),
  ('high_roof', 'سقف عالي',  15),
  ('bus',       'أتوبيس',    28);

with r as (
  insert into public.routes (name, destination)
  values ('شبين القناطر ← الشروق', 'أكاديمية الشروق')
  returning id
),
z as (
  insert into public.zones (route_id, name, departure_time, sort_order)
  select r.id, v.name, v.dep::time, v.ord
    from r, (values ('المحطة ١', '08:00', 1), ('المحطة ٢', '08:05', 2),
                    ('المحطة ٣', '08:10', 3), ('المحطة ٤', '08:20', 4)) as v(name, dep, ord)
  returning id, name
),
s as (
  insert into public.stops (zone_id, name, sort_order)
  select z.id, v.stop, 1
    from z join (values ('المحطة ١', 'شبين القناطر — بجوار المحكمة'), ('المحطة ٢', 'المرور'),
                        ('المحطة ٣', 'الطبالين'), ('المحطة ٤', 'كفر الشوبك')) as v(zone, stop) on v.zone = z.name
  returning id
),
rs as (
  insert into public.return_slots (route_id, departs_at, is_main, requires_full_vehicle)
  select r.id, v.departs::time, v.is_main, v.needs_full
    from r, (values ('14:30', false, true), ('16:00', true, false)) as v(departs, is_main, needs_full)
  returning id
)
insert into public.price_rules (route_id, price_per_day, late_surcharge, effective_from, note)
select r.id, 120, 10, now() - interval '1 day', 'رقم عمل مبدئي'
  from r;

with o as (
  insert into public.operators (name, notes) values ('مكتب السياحة (تجريبي)', 'بيانات تجريبية')
  returning id
)
insert into public.vehicle_type_rates (operator_id, vehicle_type_id, daily_rate, effective_from)
select o.id, vt.id,
       case vt.kind when 'microbus' then 1000 when 'high_roof' then 1100 else 1800 end,
       current_date - 1
  from o, public.vehicle_types vt;

-- First owner: after signing in once, run with the real user id:
-- insert into public.staff (user_id, role, display_name) values ('<auth user uuid>', 'owner', 'الاسم');
