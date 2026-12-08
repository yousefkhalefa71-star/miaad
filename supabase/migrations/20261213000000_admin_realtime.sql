-- Admin pages refresh when students book, pay or cancel (Supabase Realtime).
-- Realtime checks RLS, so each user only hears about rows they can already read.
alter publication supabase_realtime add table public.orders, public.bookings, public.payments, public.refunds;
