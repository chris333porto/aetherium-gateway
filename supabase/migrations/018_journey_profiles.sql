-- 018 · The profile follows the person: results, trinity and avatar on the account
--
-- Until now the App kept a person's Self Discovery results, durable trinity and
-- avatar only in that phone's browser. Signing in on another device, or clearing
-- Safari, left an empty Profile. One row per journey token (journey_people.token,
-- 017) now holds them:
--   · scores        the five dimension scores, 0..100, and when they were taken
--   · trinity       the durable trinity: role, context, direction
--   · avatar        the generated portrait, a downscaled JPEG data URL
--   · onboarded_at  when the person finished the first path (mandala → avatar)
--
-- Written ONLY by the Trinity backend (service role). RLS on, no policies.
-- Additive: one new table.

create table if not exists public.journey_profiles (
  token         text        primary key references public.journey_people (token) on delete cascade,
  scores        jsonb,
  completed_at  timestamptz,
  trinity       jsonb,
  avatar        text        check (avatar is null or length(avatar) <= 3000000),
  avatar_at     timestamptz,
  onboarded_at  timestamptz,
  updated_at    timestamptz not null default now()
);

alter table public.journey_profiles enable row level security;
revoke all on public.journey_profiles from public, anon, authenticated;
grant  select, insert, update, delete on public.journey_profiles to service_role;
