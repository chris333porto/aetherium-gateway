-- ============================================================
-- Migration 021: close anonymous access to Gateway records (AE-D-013)
--
-- Before: select and update policies allowed `user_id is null`, so anyone with
-- the public key could read or change every record not tied to an account.
--
-- After:
--   - signed-out visitors can add records, and can't list, read or change them
--   - a signed-in person sees only their own records, matched by account or by
--     a profile they own
--   - a profile saved before sign-in can be claimed only by the confirmed owner
--     of that email address
--
-- Changes access rules only. No rows are changed or deleted. Safe to run twice.
-- Deploy the matching app change (client-made ids + the two functions below)
-- right after this runs.
-- ============================================================

begin;

-- 1. Clear every existing rule on these tables, including any made by hand.
do $$
declare r record;
begin
  for r in
    select tablename, policyname from pg_policies
    where schemaname = 'public' and tablename in
      ('assessments','assessment_answers','profile_states','profiles',
       'archetype_results','ai_generations','discovery_emails','discovery_results')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

alter table public.assessments        enable row level security;
alter table public.assessment_answers enable row level security;
alter table public.profile_states     enable row level security;
alter table public.profiles           enable row level security;
alter table public.archetype_results  enable row level security;
alter table public.ai_generations     enable row level security;
alter table public.discovery_emails   enable row level security;
alter table public.discovery_results  enable row level security;

revoke all on public.assessments, public.assessment_answers, public.profile_states,
  public.profiles, public.archetype_results, public.ai_generations,
  public.discovery_emails, public.discovery_results
  from public, anon, authenticated;
-- Column grants survive a table-level revoke only if made per column; clear the one we set.
revoke update (user_id) on public.profiles from anon, authenticated;

grant insert on public.assessments, public.assessment_answers, public.profile_states,
  public.archetype_results, public.discovery_emails, public.discovery_results
  to anon, authenticated;
grant select on public.assessments, public.assessment_answers, public.profile_states,
  public.profiles, public.archetype_results, public.ai_generations
  to authenticated;
grant update (user_id) on public.profiles to authenticated;

-- 2. Helpers. In a schema the public API does not expose.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated;

create or replace function private.confirmed_email() returns text
language sql stable security definer set search_path = '' as $$
  select lower(u.email) from auth.users u
  where u.id = auth.uid() and u.email_confirmed_at is not null
$$;

-- True while an assessment is not yet saved to anyone, or belongs to the caller.
create or replace function private.can_add_to_assessment(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.assessments a
    left join public.profiles p on p.id = a.profile_id
    where a.id = p_id
      and ((a.user_id is null and a.profile_id is null)
           or a.user_id = auth.uid() or p.user_id = auth.uid()))
$$;

create or replace function private.can_add_to_profile_state(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profile_states s
    left join public.profiles p on p.id = s.profile_id
    where s.id = p_id
      and ((s.user_id is null and s.profile_id is null)
           or s.user_id = auth.uid() or p.user_id = auth.uid()))
$$;

revoke all on function private.confirmed_email(), private.can_add_to_assessment(uuid),
  private.can_add_to_profile_state(uuid) from public;
grant execute on function private.confirmed_email() to authenticated;
grant execute on function private.can_add_to_assessment(uuid),
  private.can_add_to_profile_state(uuid) to anon, authenticated;

-- 3. Reading: signed in, own records only.
create policy profiles_read_own on public.profiles for select to authenticated
  using (user_id = auth.uid()
         or (user_id is null and lower(email) = (select private.confirmed_email())));
create policy profiles_claim_own on public.profiles for update to authenticated
  using (user_id = auth.uid()
         or (user_id is null and lower(email) = (select private.confirmed_email())))
  with check (user_id = auth.uid());

create policy assessments_read_own on public.assessments for select to authenticated
  using (user_id = auth.uid() or exists (
    select 1 from public.profiles p where p.id = profile_id and p.user_id = auth.uid()));
create policy profile_states_read_own on public.profile_states for select to authenticated
  using (user_id = auth.uid() or exists (
    select 1 from public.profiles p where p.id = profile_id and p.user_id = auth.uid()));
-- These two inherit the rule of the record they belong to.
create policy answers_read_own on public.assessment_answers for select to authenticated
  using (exists (select 1 from public.assessments a where a.id = assessment_id));
create policy archetype_results_read_own on public.archetype_results for select to authenticated
  using (exists (select 1 from public.profile_states s where s.id = profile_state_id));
create policy ai_generations_read_own on public.ai_generations for select to authenticated
  using (exists (select 1 from public.profile_states s where s.id = profile_state_id)
         or exists (select 1 from public.assessments a where a.id = assessment_id));

-- 4. Adding: never on someone else's behalf.
create policy assessments_add on public.assessments for insert to anon, authenticated
  with check ((user_id is null or user_id = auth.uid()) and profile_id is null);
create policy answers_add on public.assessment_answers for insert to anon, authenticated
  with check (private.can_add_to_assessment(assessment_id));
create policy profile_states_add on public.profile_states for insert to anon, authenticated
  with check ((user_id is null or user_id = auth.uid()) and profile_id is null
              and (assessment_id is null or private.can_add_to_assessment(assessment_id)));
create policy archetype_results_add on public.archetype_results for insert to anon, authenticated
  with check (private.can_add_to_profile_state(profile_state_id));
create policy discovery_emails_add on public.discovery_emails for insert to anon, authenticated
  with check (true);
create policy discovery_results_add on public.discovery_results for insert to anon, authenticated
  with check (true);

-- 5. The two changes the assessment needs, each by an unguessable id.
create or replace function public.complete_assessment(p_assessment_id uuid) returns void
language sql security definer set search_path = '' as $$
  update public.assessments
  set status = 'completed', completed_at = now(), updated_at = now()
  where id = p_assessment_id and private.can_add_to_assessment(p_assessment_id)
$$;

-- Saves a profile and attaches this result to it. Returns nothing about anyone.
-- Never changes a profile that already exists unless the caller owns that email,
-- and never attaches a result to a claimed profile unless the caller owns it.
create or replace function public.save_profile(
  p_email text, p_first_name text, p_last_name text, p_birth_date date,
  p_city text, p_region text, p_country text, p_timezone text,
  p_assessment_id uuid, p_profile_state_id uuid
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(trim(p_email));
  v_id uuid; v_owner uuid;
begin
  if v_email is null or position('@' in v_email) < 2 then
    raise exception 'valid email required' using errcode = '22023';
  end if;

  -- One save per email at a time, so this works with or without a unique index.
  perform pg_advisory_xact_lock(hashtextextended(v_email, 21));
  select id, user_id into v_id, v_owner from public.profiles
    where lower(email) = v_email order by (user_id is not null) desc, created_at limit 1;

  if v_id is null then
    insert into public.profiles
      (email, first_name, last_name, birth_date, city, region, country, timezone, metadata)
    values (v_email, coalesce(p_first_name,''), coalesce(p_last_name,''), p_birth_date,
            p_city, p_region, p_country, p_timezone, '{}'::jsonb)
    returning id into v_id;
  end if;

  if v_owner is not null and v_owner is distinct from auth.uid() then
    raise exception 'sign in to save to this profile' using errcode = '42501';
  end if;

  if v_owner = auth.uid() or private.confirmed_email() = v_email then
    update public.profiles set
      first_name = coalesce(nullif(p_first_name,''), first_name),
      last_name  = coalesce(nullif(p_last_name,''),  last_name),
      birth_date = coalesce(p_birth_date, birth_date),
      city       = coalesce(p_city, city),
      region     = coalesce(p_region, region),
      country    = coalesce(p_country, country),
      timezone   = coalesce(p_timezone, timezone)
    where id = v_id;
  end if;

  update public.assessments set profile_id = v_id
    where id = p_assessment_id and private.can_add_to_assessment(id);
  update public.profile_states set profile_id = v_id
    where id = p_profile_state_id and private.can_add_to_profile_state(id);
end $$;

revoke all on function public.complete_assessment(uuid),
  public.save_profile(text,text,text,date,text,text,text,text,uuid,uuid) from public;
grant execute on function public.complete_assessment(uuid),
  public.save_profile(text,text,text,date,text,text,text,text,uuid,uuid) to anon, authenticated;

commit;
