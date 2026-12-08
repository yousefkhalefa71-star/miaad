-- Phone notifications: every new row in notifications is also sent as a push
-- (Firebase Cloud Messaging) to the browsers where the student turned them on.
-- The database only asks the "push" Edge Function to send notification <id>;
-- the function reads the row itself and sends it once (pushed_at), so calling it
-- can't send anything that isn't already a student's notification.

create table public.push_tokens (
  token       text primary key,
  student_id  uuid not null references public.profiles (id) on delete cascade,
  updated_at  timestamptz not null default now()
);
create index push_tokens_student on public.push_tokens (student_id);
alter table public.push_tokens enable row level security;  -- no policies: only the function reads them
revoke all on public.push_tokens from anon, authenticated;

-- One browser = one token; signing in as someone else on it moves the token to them.
create function public.save_push_token(p_token text)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not exists (select 1 from public.profiles where id = auth.uid()) then
    raise exception 'not_authenticated';
  end if;
  if length(coalesce(p_token, '')) not between 20 and 4096 then raise exception 'invalid_token'; end if;
  insert into public.push_tokens (token, student_id) values (p_token, auth.uid())
  on conflict (token) do update set student_id = excluded.student_id, updated_at = now();
end $$;
revoke execute on function public.save_push_token(text) from public, anon;
grant execute on function public.save_push_token(text) to authenticated;

alter table public.notifications add column pushed_at timestamptz;

do $$ begin  -- pg_net is Supabase's; a plain local Postgres has no such extension
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net with schema extensions;
  end if;
end $$;

create function private.push_notification()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if to_regnamespace('net') is null then return null; end if;  -- local test database
  if not exists (select 1 from public.push_tokens where student_id = new.student_id) then return null; end if;
  perform net.http_post(
    url := 'https://xekcgckdeefylmvbinwk.supabase.co/functions/v1/push',
    body := jsonb_build_object('id', new.id),
    headers := '{"Content-Type": "application/json"}'::jsonb
  );
  return null;
end $$;
revoke execute on function private.push_notification() from public, authenticated;
create trigger notifications_push after insert on public.notifications
  for each row execute function private.push_notification();
