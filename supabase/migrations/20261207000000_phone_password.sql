-- Students sign up with their mobile as the username and a password (no SMS).
-- The app signs them in as <mobile>@phone.miaad.app (an internal address no
-- mail is ever sent to), so the phone is read from the account, never from the app.
drop function if exists public.register_profile(text, text, text);
drop function if exists public.register_profile(text, text);

create function public.register_profile(p_full_name text, p_university text)
returns public.profiles
language plpgsql security definer set search_path = '' as $$
declare
  v_phone   text;
  v_profile public.profiles;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select coalesce(nullif(u.phone, ''), substring(u.email from '^(201[0125][0-9]{8})@phone\.miaad\.app$'))
    into v_phone from auth.users u where u.id = auth.uid();
  if v_phone is null then raise exception 'phone_required'; end if;
  if length(trim(coalesce(p_full_name, ''))) < 3 then raise exception 'name_required'; end if;

  insert into public.profiles (id, full_name, phone, university)
  values (auth.uid(), trim(p_full_name), v_phone, trim(p_university))
  on conflict (id) do update
    set full_name = excluded.full_name, university = excluded.university
  returning * into v_profile;
  return v_profile;
exception when unique_violation then
  raise exception 'phone_taken';
end $$;

revoke execute on function public.register_profile(text, text) from public, anon;
grant execute on function public.register_profile(text, text) to authenticated;
