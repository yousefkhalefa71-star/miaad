-- Sign-in by email code (free) next to phone. A student who signed in by email
-- gives their mobile at registration so staff can reach them; a verified phone
-- from auth always wins over what the client sends.
drop function public.register_profile(text, text);

create function public.register_profile(p_full_name text, p_university text, p_phone text default null)
returns public.profiles
language plpgsql security definer set search_path = '' as $$
declare
  v_phone   text;
  v_profile public.profiles;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select nullif(u.phone, '') into v_phone from auth.users u where u.id = auth.uid();
  if v_phone is null then
    v_phone := nullif(trim(p_phone), '');
    if v_phone is null then raise exception 'phone_required'; end if;
    if v_phone !~ '^201[0125][0-9]{8}$' then raise exception 'invalid_phone'; end if;
  end if;

  insert into public.profiles (id, full_name, phone, university)
  values (auth.uid(), trim(p_full_name), v_phone, trim(p_university))
  on conflict (id) do update
    set full_name = excluded.full_name, university = excluded.university
  returning * into v_profile;
  return v_profile;
exception when unique_violation then
  raise exception 'phone_taken';
end $$;

revoke execute on function public.register_profile(text, text, text) from public, anon;
grant execute on function public.register_profile(text, text, text) to authenticated;
