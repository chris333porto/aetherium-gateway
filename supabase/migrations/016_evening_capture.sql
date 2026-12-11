-- 016 · The evening conversation, captured (AE-D-056)
--
-- Each Week One evening is ten questions in canon order (Call -> Return).
-- Every answer is kept as its own record, so the seven days can be reviewed,
-- reflected back on Day 6, and carried into later weeks. Each kept evening
-- also yields "threads": answer-fragments, in the person's own words, toward
-- the three perennial questions (who / why / where = role / context / direction),
-- and story beats per hero's-journey stage, the material for animating the
-- story the person has lived.
--
-- Written ONLY by the Trinity backend (service role). No anon access at all:
-- RLS on, no policies, no grants. The App reads through the backend.
-- Additive: creates two tables, changes nothing that exists.

create table if not exists public.trinity_answers (
  token          text        not null,
  day            int         not null check (day between 1 and 7),
  question_index int         not null check (question_index between 1 and 10),
  stage          text        not null,           -- Call, Refusal, Crossing, Trial — Pattern, …
  question       text        not null,           -- verbatim from the Week One canon
  answer         text,                           -- the person's own words (null when skipped)
  follow_up      text,                           -- Trinity's one follow-up, if asked
  follow_up_answer text,
  skipped        boolean     not null default false,
  mode           text        not null default 'text' check (mode in ('voice','text')),
  answered_at    timestamptz not null default now(),
  edited_at      timestamptz,
  primary key (token, day, question_index)
);

create table if not exists public.trinity_evenings (
  token       text        not null,
  day         int         not null check (day between 1 and 7),
  started_at  timestamptz not null default now(),
  kept_at     timestamptz,                         -- the person reviewed and kept it
  return_word text,                                -- echoed in the closing seal
  -- The evening as story material for the person's hero's-journey animation:
  -- [{ stage, index, beat, image, feeling }], one per stage that was answered.
  -- beat/image/feeling come only from the person's own words (null when absent);
  -- nothing is invented, so whatever is animated later is their lived story.
  story       jsonb       not null default '[]'::jsonb,
  primary key (token, day)
);

create table if not exists public.trinity_threads (
  id          bigint generated always as identity primary key,
  token       text        not null,
  day         int         not null check (day between 1 and 7),
  question    text        not null check (question in ('who','why','where')),
  fragment    text        not null,                -- the person's own words, lightly trimmed
  source_index int        check (source_index between 1 and 10),
  created_at  timestamptz not null default now()
);

-- Compass readings taken inside the App, kept per person. Before this they
-- were written only to the single-operator file archive, which is off on the
-- public backend, so readings were shown and then lost.
create table if not exists public.compass_readings (
  id             uuid        primary key default gen_random_uuid(),
  token          text        not null,
  created_at     timestamptz not null default now(),
  hexagram_number int        not null,
  hexagram_title text,
  inputs         jsonb       not null,   -- { context, role, intention, …details }
  coords         jsonb       not null    -- the nine coordinates as shown
);
create index if not exists compass_readings_token_idx on public.compass_readings (token, created_at desc);

create index if not exists trinity_threads_token_idx on public.trinity_threads (token, question, day);

alter table public.trinity_answers  enable row level security;
alter table public.trinity_evenings enable row level security;
alter table public.trinity_threads  enable row level security;
alter table public.compass_readings enable row level security;

revoke all on public.trinity_answers, public.trinity_evenings, public.trinity_threads, public.compass_readings from public, anon, authenticated;
grant select, insert, update, delete on public.trinity_answers, public.trinity_evenings, public.trinity_threads, public.compass_readings to service_role;
