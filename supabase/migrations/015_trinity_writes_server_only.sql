-- 015 · Trinity's durable store: writes from the backend only (AE-D-041, gate item 7)
--
-- Migration 014 let the anon (public, in-browser) key write trinity_state and
-- trinity_sessions. Anyone holding a navigator's token could therefore rewrite
-- that navigator's memory, which Trinity then reads into its prompt: a stored
-- prompt-injection path. From here:
--
--   * only the service role (the Trinity backend) may write;
--   * the upsert accepts only tokens that Discovery issued;
--   * reads by token (get_trinity_state, recent_trinity_sessions) are unchanged.
--
-- ORDER MATTERS. Before applying this:
--   1. set SUPABASE_SERVICE_ROLE_KEY on the Trinity backend and redeploy it
--      (Aetherium-Trinity: "Trinity gate" PR), and
--   2. ship the App change that starts the trial through the backend's
--      /api/trial/start instead of calling upsert_trinity_state with the anon key.
-- Applying it earlier makes memory writes and trial starts fail quietly (both
-- degrade to the device's own copy; nothing breaks for the navigator).
--
-- Additive in effect: no data is changed or removed.

-- 1. No direct inserts from the browser.
drop policy if exists "anon can insert trinity_state"    on public.trinity_state;
drop policy if exists "anon can insert trinity_sessions" on public.trinity_sessions;

-- 2. The upsert: only for a token Discovery issued; executable by the service role only.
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
  if not exists (select 1 from public.discovery_results where token = p_token) then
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
