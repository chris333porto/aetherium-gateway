-- 020 · The practice log
--
-- Every practice session the person completes in the App: a sit at the Source,
-- an energy arc, and later the others. Each keeps what was practiced, when, how
-- long, and an optional short reflection in the person's own words, so the
-- practice can be looked back on and carried forward.
--
-- Written ONLY by the Trinity backend (service role). No anon access at all:
-- RLS on, no policies, no grants. The App reads through the backend.
-- Additive: creates one table, changes nothing that exists.

create table if not exists public.practice_sessions (
  id           uuid        primary key default gen_random_uuid(),
  token        text        not null,
  practice     text        not null,               -- 'source', 'arc:earth', 'arc:water', …
  title        text        not null,               -- as shown: "The Source", "Earth · Embodiment"
  started_at   timestamptz not null,
  ended_at     timestamptz not null,
  duration_s   int         not null check (duration_s >= 0),
  planned_s    int         check (planned_s >= 0), -- the chosen length; null for an open sit
  completed    boolean     not null default true,  -- false when ended early
  reflection   text,                               -- the person's own words, or null
  details      jsonb       not null default '{}'::jsonb,
  created_at   timestamptz not null default now()
);
create index if not exists practice_sessions_token_idx on public.practice_sessions (token, started_at desc);

alter table public.practice_sessions enable row level security;
revoke all on public.practice_sessions from public, anon, authenticated;
grant select, insert, update, delete on public.practice_sessions to service_role;
