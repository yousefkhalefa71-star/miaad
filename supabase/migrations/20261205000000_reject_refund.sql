-- An owner turns down an exception refund an assistant asked for.
-- The audit trigger on refunds records who did it.
create function public.reject_refund(p_refund uuid)
returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare v_refund public.refunds;
begin
  if not private.is_owner() then raise exception 'forbidden'; end if;
  update public.refunds set status = 'rejected'
   where id = p_refund and status = 'awaiting_owner'
  returning * into v_refund;
  if not found then raise exception 'refund_not_awaiting_owner'; end if;
  return v_refund;
end $$;

revoke execute on function public.reject_refund(uuid) from public, anon;
grant execute on function public.reject_refund(uuid) to authenticated;
