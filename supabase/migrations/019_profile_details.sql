-- 019 · The rest of the profile follows the person
--
-- 018 put Self Discovery results, the durable trinity and the avatar on the
-- account. Four smaller things were still kept only in the phone's browser;
-- they move onto the same row:
--   · details      optional onboarding details: full name, birthdate, place, timezone
--   · first_sign   the first Sign received (energy, when, where); set once, never replaced
--   · day_returns  each day's Return, the line carried forward: { "1": {text, savedAt}, … }
--   · settings     small preferences, e.g. { "voice": true } for the evening voice
--
-- Written ONLY by the Trinity backend (service role), like the rest of the row.
-- Additive: four nullable columns.

alter table public.journey_profiles
  add column if not exists details     jsonb,
  add column if not exists first_sign  jsonb,
  add column if not exists day_returns jsonb,
  add column if not exists settings    jsonb;
