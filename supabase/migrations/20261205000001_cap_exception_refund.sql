-- An exception refund can't return more than was actually paid for the order,
-- minus refunds already given or in progress.
create or replace function public.request_exception_refund(p_order uuid, p_booking uuid, p_amount numeric, p_reason text)
returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare v_refund public.refunds; v_owner boolean := private.is_owner(); v_left numeric;
begin
  perform private.require_staff();
  perform 1 from public.orders where id = p_order for update;  -- one refund request at a time per order
  if not found then raise exception 'order_not_found'; end if;
  select coalesce((select sum(amount) from public.payments where order_id = p_order and status = 'confirmed'), 0)
       - coalesce((select sum(amount) from public.refunds  where order_id = p_order and status <> 'rejected'), 0)
    into v_left;
  if p_amount > v_left then raise exception 'refund_exceeds_paid'; end if;
  insert into public.refunds (booking_id, order_id, amount, reason, policy_based, status, approved_by)
  values (p_booking, p_order, p_amount, p_reason, false,
          case when v_owner then 'pending'::public.refund_status else 'awaiting_owner'::public.refund_status end,
          case when v_owner then auth.uid() end)
  returning * into v_refund;
  return v_refund;
end $$;
