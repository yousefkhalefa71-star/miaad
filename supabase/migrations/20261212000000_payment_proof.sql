-- Students upload a screenshot of their transfer instead of typing a transaction code.
-- Images live in a private bucket: a student writes only under their own folder,
-- staff read them. Once an order's week is over the image is no longer needed:
-- the admin app removes it through the Storage API (Supabase refuses SQL deletes,
-- which would leave the file behind), then clear_purged_proofs() forgets the path.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-proofs', 'payment-proofs', false, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

-- Path: <student id>/<order id>/<file>
create policy proofs_student_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'payment-proofs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy proofs_read on storage.objects for select to authenticated
  using (bucket_id = 'payment-proofs' and ((storage.foldername(name))[1] = auth.uid()::text or private.is_staff()));
create policy proofs_staff_delete on storage.objects for delete to authenticated
  using (bucket_id = 'payment-proofs' and private.is_staff());

alter table public.payments add column proof_path text;
-- A screenshot can't be checked for reuse like a code; staff look at it instead.
drop index public.payments_ref_once;

drop function public.submit_payment(uuid, public.payment_method, text);
create function public.submit_payment(p_order uuid, p_method public.payment_method, p_proof_path text)
returns public.payments
language plpgsql security definer set search_path = '' as $$
declare
  v_order   public.orders;
  v_payment public.payments;
begin
  if p_method not in ('instapay', 'wallet') then raise exception 'method_not_allowed'; end if;

  select * into v_order from public.orders
   where id = p_order and student_id = auth.uid()
   for update;
  if not found then raise exception 'order_not_found'; end if;
  if v_order.status <> 'pending_payment' then raise exception 'order_not_awaiting_payment'; end if;
  if now() >= v_order.pay_by then raise exception 'payment_deadline_passed'; end if;

  if coalesce(p_proof_path, '') not like auth.uid()::text || '/' || p_order::text || '/%'
     or not exists (select 1 from storage.objects where bucket_id = 'payment-proofs' and name = p_proof_path) then
    raise exception 'proof_required';
  end if;

  insert into public.payments (order_id, method, amount, proof_path, status)
  values (p_order, p_method, v_order.total_amount, p_proof_path, 'submitted')
  returning * into v_payment;

  update public.orders set status = 'payment_submitted' where id = p_order;
  return v_payment;
end $$;
revoke execute on function public.submit_payment(uuid, public.payment_method, text) from public, anon;
grant execute on function public.submit_payment(uuid, public.payment_method, text) to authenticated;

-- Images of orders whose week ended (Friday passed, Cairo time) and that are no longer waiting for a check.
create function public.old_payment_proofs()
returns setof text
language sql stable security definer set search_path = '' as $$
  select p.proof_path
    from public.payments p join public.orders o on o.id = p.order_id
   where private.is_staff()
     and p.proof_path is not null
     and p.status <> 'submitted'
     and o.week_start + 7 <= (now() at time zone 'Africa/Cairo')::date
$$;

-- After the app removed the files: forget paths whose file is gone.
create function public.clear_purged_proofs()
returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if not private.is_staff() then raise exception 'forbidden'; end if;
  update public.payments p set proof_path = null
   where p.proof_path is not null
     and not exists (select 1 from storage.objects s where s.bucket_id = 'payment-proofs' and s.name = p.proof_path);
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.old_payment_proofs(), public.clear_purged_proofs() from public, anon;
grant execute on function public.old_payment_proofs(), public.clear_purged_proofs() to authenticated;
