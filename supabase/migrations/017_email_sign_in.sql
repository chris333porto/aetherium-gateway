-- 017 · Email sign-in: one person, one journey, on any device
--
-- Until now the only identity was the token Self Discovery leaves in the
-- browser, so a person who came straight to app.aetherium.one, or opened it on
-- a second device, had no record to write to. Now a person signs in with their
-- email (Supabase Auth, a code or link sent by email) and the Trinity backend
-- links that account to exactly one journey token:
--   · the Discovery token already on the device they sign in from, if it is
--     not linked to anyone else ('discovery'), or
--   · a new token, for someone who has not done Self Discovery yet ('new').
-- Signing in on another device returns the same token, so the evenings,
-- threads and readings follow the person.
--
-- Never linked by matching the email typed into Discovery: that address was
-- never verified, so anyone could have typed someone else's.
--
-- Written ONLY by the Trinity backend (service role). RLS on, no policies.
-- Additive: one new table; the trial-state upsert also accepts these tokens.

create table if not exists public.journey_people (
  user_id     uuid        primary key references auth.users (id) on delete cascade,
  token       text        not null unique,
  email       text,
  linked_via  text        not null check (linked_via in ('discovery', 'new')),
  created_at  timestamptz not null default now()
);

alter table public.journey_people enable row level security;
revoke all on public.journey_people from public, anon, authenticated;
grant  all on public.journey_people to service_role;

-- The trial-state upsert (015) accepted only tokens Discovery issued. It now
-- also accepts a signed-in person's token. Body otherwise unchanged.
create or replace function public.upsert_trinity_state(
  p_token text,
  p_email text default null,
  p_role text default null,
  p_context text default null,
  p_direction text default null,
  p_consciousness_map jsonb default null,
  p_last_session_summary text default null,
  p_day_in_journey int default null,
  p_start_trial boolean default false
)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.discovery_results where token = p_token)
     and not exists (select 1 from public.journey_people where token = p_token) then
    return;  -- unknown token: write nothing
  end if;

  insert into public.trinity_state as t (
    token, email, role, context, direction, consciousness_map,
    last_session_summary, day_in_journey, trial_started_at
  ) values (
    p_token, p_email, p_role, p_context, p_direction,
    coalesce(p_consciousness_map, '{}'::jsonb),
    p_last_session_summary, coalesce(p_day_in_journey, 0),
    case when p_start_trial then now() else null end
  )
  on conflict (token) do update set
    email                = coalesce(p_email, t.email),
    role                 = coalesce(p_role, t.role),
    context              = coalesce(p_context, t.context),
    direction            = coalesce(p_direction, t.direction),
    consciousness_map    = coalesce(p_consciousness_map, t.consciousness_map),
    last_session_summary = coalesce(p_last_session_summary, t.last_session_summary),
    day_in_journey       = coalesce(p_day_in_journey, t.day_in_journey),
    trial_started_at     = case
                             when p_start_trial and t.trial_started_at is null then now()
                             else t.trial_started_at
                           end,
    updated_at           = now();
end;
$$;

revoke execute on function public.upsert_trinity_state(text,text,text,text,text,jsonb,text,int,boolean) from public, anon, authenticated;
grant  execute on function public.upsert_trinity_state(text,text,text,text,text,jsonb,text,int,boolean) to service_role;
