-- Owners manage staff from the admin page instead of SQL. A new member must
-- already have a Miaad account (signed up with that mobile); removing a member
-- makes them a normal account again.

create or replace function private.require_owner() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_owner() then raise exception 'forbidden'; end if;
end $$;

-- Raises when the change would leave no owner. Locks the owner rows so two
-- owners demoting each other at once can't both pass.
create or replace function private.keep_an_owner(p_leaving uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.staff where role = 'owner' for update;
  if not exists (select 1 from public.staff where role = 'owner' and user_id <> p_leaving) then
    raise exception 'last_owner';
  end if;
end $$;

create or replace function public.staff_list()
returns table (user_id uuid, display_name text, phone text, role public.staff_role)
language sql stable security definer set search_path = '' as $$
  select s.user_id, s.display_name, split_part(u.email, '@', 1), s.role
    from public.staff s join auth.users u on u.id = s.user_id
   where private.is_owner()
   order by s.role, s.display_name;
$$;

-- p_phone: E.164 ("+2010…").
create or replace function public.staff_add(p_phone text, p_name text, p_role public.staff_role)
returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid;
begin
  perform private.require_owner();
  if length(trim(coalesce(p_name, ''))) < 3 then raise exception 'invalid_name'; end if;
  select id into v_user from auth.users where email = replace(p_phone, '+', '') || '@phone.miaad.app';
  if v_user is null then raise exception 'no_account'; end if;
  if exists (select 1 from public.staff where user_id = v_user) then raise exception 'already_staff'; end if;
  insert into public.staff (user_id, role, display_name) values (v_user, p_role, trim(p_name));
end $$;

create or replace function public.staff_set_role(p_user uuid, p_role public.staff_role)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_owner();
  if p_role <> 'owner' then perform private.keep_an_owner(p_user); end if;
  update public.staff set role = p_role where user_id = p_user;
  if not found then raise exception 'not_staff'; end if;
end $$;

create or replace function public.staff_remove(p_user uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_owner();
  if p_user = auth.uid() then raise exception 'cannot_remove_self'; end if;
  perform private.keep_an_owner(p_user);
  delete from public.staff where user_id = p_user;
  if not found then raise exception 'not_staff'; end if;
end $$;

revoke execute on function private.require_owner(), private.keep_an_owner(uuid) from public, anon, authenticated;
revoke execute on function public.staff_list(), public.staff_add(text, text, public.staff_role),
  public.staff_set_role(uuid, public.staff_role), public.staff_remove(uuid) from public, anon;
grant execute on function public.staff_list(), public.staff_add(text, text, public.staff_role),
  public.staff_set_role(uuid, public.staff_role), public.staff_remove(uuid) to authenticated;
