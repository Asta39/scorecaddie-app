-- Production apply, prepared 2026-12-18. Run once, as a whole, in the Supabase
-- SQL editor for project score-caddie. One transaction: if any statement
-- fails, nothing changes.
--   1. the draft, now supabase/migrations/20261218235900_club_id_reference_clubs.sql
--      (admin_notifications onto
--      clubs ids, get_user_home_club fixed; other readers only if stale)
--   2. supabase/migrations/20261219000000_reciprocal_play.sql
-- Skip 20261219000100: production's memberships already reference clubs.
-- Afterwards, re-run supabase/checks/club_id_forms.sql to confirm.
-- Applied 2026-12-18 by the portal session as the two files directly (same SQL).

begin;

-- DRAFT. NOT A MIGRATION YET.
--
-- Moves every club_id that the app migrations declared as "Course"(id) onto
-- clubs(id), which is what the club portal writes and what club_admins,
-- reciprocal play and the security_hardening policies compare against.
--
-- Production, checked read-only on 2026-12-18 (docs/club-id-reconcile.md):
-- competitions, club_posts and player_club_memberships are already uuid with
-- a foreign key to clubs, and every row holds a clubs id. admin_notifications
-- is text with a foreign key to "Course" and has no rows. Of the readers,
-- only get_user_home_club() still reads "Course". So there this file:
--   - repoints admin_notifications at clubs (it must go in with or before
--     20261219000000_reciprocal_play.sql, or club notices land under the
--     course id, which the admins' policy never shows);
--   - replaces get_user_home_club();
--   - leaves everything else alone: each other reader is replaced only where
--     its live definition still reads "Course", and tables that already
--     reference clubs are left as they are.
--
-- Elsewhere (a database built from this repo), re-run
-- supabase/checks/club_id_forms.sql first; rows holding Course ids stop it.
-- See docs/club-id-reconcile.md.
--
-- Works whether a table's club_id is text (as the repo creates it) or uuid
-- (as production has competitions, club_posts and memberships):
--   text: drops the "Course" foreign key, adds a uuid check and a trigger that
--         requires a clubs row, and deletes the rows when their club is
--         deleted (the old reference cascaded). The column stays text, since
--         the admins' policies compare it with club_admins.club_id::text.
--   uuid: drops a "Course" key if any, and adds a clubs foreign key with
--         on delete cascade if it has none.
--   missing: skipped.

-- ── 1. Stop on rows that are not clubs ids ──────────────────────────────────
do $$
declare
  t text;
  bad boolean;
begin
  foreach t in array array['competitions', 'club_posts', 'admin_notifications'] loop
    if to_regclass(format('public.%I', t)) is null then
      continue;
    end if;
    execute format(
      'select exists (select 1 from public.%I x
         where x.club_id::text !~ ''^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$''
            or not exists (select 1 from public.clubs c where c.id::text = x.club_id::text))', t)
      into bad;
    if bad then
      raise exception '% has club_id values that are not clubs ids; fix them first (see supabase/checks/club_id_forms.sql)', t;
    end if;
  end loop;
end
$$;

-- ── 2. The reference itself ─────────────────────────────────────────────────
-- A text club_id must name a clubs row. One trigger function serves every
-- table; it reads the column through jsonb so it works on any of them.
create or replace function public.club_id_names_club()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v text := to_jsonb(new) ->> 'club_id';
begin
  if not exists (select 1 from public.clubs c where c.id::text = v) then
    raise exception '%.club_id % is not a clubs id', tg_table_name, v
      using errcode = '23503';
  end if;
  return new;
end;
$$;

do $$
declare
  t text;
  ty text;
  r record;
begin
  foreach t in array array['competitions', 'club_posts', 'admin_notifications'] loop
    if to_regclass(format('public.%I', t)) is null then
      continue;
    end if;
    for r in
      select k.conname from pg_constraint k
      where k.conrelid = format('public.%I', t)::regclass
        and k.contype = 'f'
        and k.confrelid = 'public."Course"'::regclass
    loop
      execute format('alter table public.%I drop constraint %I', t, r.conname);
    end loop;

    select c.data_type into ty from information_schema.columns c
    where c.table_schema = 'public' and c.table_name = t and c.column_name = 'club_id';

    if ty = 'uuid' then
      if not exists (
        select 1 from pg_constraint k
        where k.conrelid = format('public.%I', t)::regclass
          and k.contype = 'f'
          and k.confrelid = 'public.clubs'::regclass
      ) then
        execute format('alter table public.%I add constraint %I foreign key (club_id) references public.clubs(id) on delete cascade',
                       t, t || '_club_id_clubs_fkey');
      end if;
    else
      execute format('alter table public.%I drop constraint if exists %I', t, t || '_club_id_is_uuid');
      execute format('alter table public.%I add constraint %I check (club_id::uuid is not null)', t, t || '_club_id_is_uuid');
      execute format('drop trigger if exists club_id_names_club on public.%I', t);
      execute format('create trigger club_id_names_club before insert or update of club_id on public.%I
                      for each row execute function public.club_id_names_club()', t);
    end if;
  end loop;
end
$$;

-- Deleting a club removes its rows in the text-typed tables, as the old
-- "Course" reference did. (uuid-typed tables cascade through their key.)
create or replace function public.clubs_delete_club_rows()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  t text;
begin
  foreach t in array array['competitions', 'club_posts', 'admin_notifications'] loop
    if exists (select 1 from information_schema.columns c
               where c.table_schema = 'public' and c.table_name = t
                 and c.column_name = 'club_id' and c.data_type = 'text') then
      execute format('delete from public.%I where club_id = $1', t) using old.id::text;
    end if;
  end loop;
  return old;
end;
$$;

drop trigger if exists clubs_delete_club_rows on public.clubs;
create trigger clubs_delete_club_rows
  after delete on public.clubs
  for each row execute function public.clubs_delete_club_rows();
-- ── 3. Readers that looked club_id up in "Course" ───────────────────────────
-- Only where the view still joins "Course" (production's already does not).
do $ddl$
begin
  if to_regclass('public.player_home_club') is null
     or pg_get_viewdef(to_regclass('public.player_home_club')) ~ '"Course"' then
    execute $f$
create or replace view public.player_home_club
with (security_invoker = true) as
select
  u.id as player_id,
  u.name as full_name,
  u."handicapIndex" as handicap_index,
  pcm.club_id as home_club_id,
  c.name::text as home_club_name
from public."User" u
left join public.player_club_memberships pcm
  on pcm.player_id = u.id
  and pcm.is_home_club = true
  and pcm.status = 'active'
left join public.clubs c on c.id::text = pcm.club_id::text;
$f$;
  end if;
end
$ddl$;

create or replace function public.get_user_home_club(p_user_id text)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_club_name text;
begin
  select c.name into v_club_name
  from public.player_club_memberships pcm
  join public.clubs c on c.id::text = pcm.club_id::text
  where pcm.player_id = p_user_id
    and pcm.status = 'active'
  order by
    case when pcm.membership_type = 'full' then 1 else 2 end,
    pcm.created_at asc
  limit 1;

  return coalesce(v_club_name, 'No Home Club');
end;
$$;

-- The starting-sheet lock let a club bypass it when the caller created the
-- club's "Course" row, which never matches a clubs id. The club's admins
-- bypass it instead.
create or replace function public.caller_admins_club(p_club text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.club_admins ca
    where ca.user_id = auth.uid()
      and ca.club_id::text = p_club
      and coalesce(ca.is_active, true)
  );
$$;

revoke execute on function public.caller_admins_club(text) from public, anon;
grant execute on function public.caller_admins_club(text) to authenticated;

-- Only where the lock still checks "Course".
do $ddl$
begin
  if to_regprocedure('public.check_tee_time_lock()') is not null
     and pg_get_functiondef(to_regprocedure('public.check_tee_time_lock()')) ~ '"Course"' then
    execute $f$
create or replace function public.check_tee_time_lock()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  comp_start_date date;
  rules_config jsonb;
  lock_hours int;
  lock_timestamp timestamptz;
  target_club_id text;
begin
  if new.tee_time = old.tee_time and new.tee_number = old.tee_number and new.group_number = old.group_number then
    return new;
  end if;

  select c.start_date, c.rules_config, c.club_id::text into comp_start_date, rules_config, target_club_id
  from public.competitions c
  where c.id = new.competition_id;

  if public.caller_admins_club(target_club_id) then
    return new;
  end if;

  lock_hours := coalesce((rules_config->>'tee_time_lock_hours')::int, 24);
  lock_timestamp := comp_start_date::timestamptz - make_interval(hours := lock_hours);

  if now() >= lock_timestamp then
    raise exception 'Tee time modifications are closed for this competition. The deadline was % hours before the start date.', lock_hours;
  end if;

  return new;
end;
$$;
$f$;
  end if;
end
$ddl$;

-- Only where the lock still checks "Course".
do $ddl$
begin
  if to_regprocedure('public.check_tee_time_lock_insert_delete()') is not null
     and pg_get_functiondef(to_regprocedure('public.check_tee_time_lock_insert_delete()')) ~ '"Course"' then
    execute $f$
create or replace function public.check_tee_time_lock_insert_delete()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  comp_start_date date;
  rules_config jsonb;
  lock_hours int;
  lock_timestamp timestamptz;
  target_comp_id uuid;
  target_club_id text;
begin
  if tg_op = 'DELETE' then
    target_comp_id := old.competition_id;
  else
    target_comp_id := new.competition_id;
  end if;

  select c.start_date, c.rules_config, c.club_id::text into comp_start_date, rules_config, target_club_id
  from public.competitions c
  where c.id = target_comp_id;

  if public.caller_admins_club(target_club_id) then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  lock_hours := coalesce((rules_config->>'tee_time_lock_hours')::int, 24);
  lock_timestamp := comp_start_date::timestamptz - make_interval(hours := lock_hours);

  if now() >= lock_timestamp then
    raise exception 'Starting sheet modifications are closed for this competition. The deadline was % hours before the start date.', lock_hours;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;
$f$;
  end if;
end
$ddl$;


-- Competition scoring looked the holes up with club_id as the Course id.
-- Unchanged from 20260620180000 apart from the lookup after the first select.
-- Only where scoring is missing or still looks the holes up by club_id itself.
do $ddl$
begin
  if to_regprocedure('public.calculate_competition_score(uuid, uuid, text, jsonb)') is null
     or (pg_get_functiondef(to_regprocedure('public.calculate_competition_score(uuid, uuid, text, jsonb)')) ~ '"courseId" = v_club_id'
         and pg_get_functiondef(to_regprocedure('public.calculate_competition_score(uuid, uuid, text, jsonb)')) !~ 'course_id') then
    execute $f$
CREATE OR REPLACE FUNCTION public.calculate_competition_score(
  p_competition_id UUID,
  p_entry_id UUID,
  p_player_id TEXT,
  p_scorecard JSONB
)
RETURNS RECORD AS $$
DECLARE
  v_comp_type TEXT;
  v_club_id TEXT;
  v_playing_handicap NUMERIC;
  v_gross_score INT := 0;
  v_net_score NUMERIC := 0;
  v_stableford_points INT := 0;
  
  v_hole_record RECORD;
  v_strokes INT;
  v_par INT;
  v_hole_num INT;
  v_handicap_index INT;
  
  v_strokes_received INT;
  v_ph_abs INT;
  v_strokes_base INT;
  v_strokes_extra INT;
  v_net_hole_score INT;
  v_points INT;
  
  v_result RECORD;
BEGIN
  -- Get competition details
  SELECT competition_type, club_id INTO v_comp_type, v_club_id
  FROM competitions WHERE id = p_competition_id;

  -- club_id is a clubs id; holes are keyed on the club's Course id. A legacy
  -- row that still holds a Course id is used as it is.
  v_club_id := coalesce((SELECT c.course_id FROM public.clubs c WHERE c.id::text = v_club_id), v_club_id);
  
  -- Get playing handicap from entry
  SELECT playing_handicap INTO v_playing_handicap
  FROM competition_entries WHERE id = p_entry_id;
  
  IF v_playing_handicap IS NULL THEN
    v_playing_handicap := 0;
  END IF;

  -- Iterate through scorecard holes
  FOR v_hole_record IN SELECT * FROM jsonb_to_recordset(p_scorecard) AS x(hole INT, strokes INT, par INT) LOOP
    v_hole_num := v_hole_record.hole;
    v_strokes := v_hole_record.strokes;
    v_par := v_hole_record.par;
    
    IF v_strokes IS NOT NULL AND v_strokes > 0 THEN
      v_gross_score := v_gross_score + v_strokes;
      
      -- Look up hole's handicap index (stroke index) from CourseHole
      SELECT "handicapIndex" INTO v_handicap_index
      FROM public."CourseHole"
      WHERE "courseId" = v_club_id AND "holeNumber" = v_hole_num;
      
      IF v_handicap_index IS NULL THEN
        -- Fallback to hole number
        v_handicap_index := v_hole_num;
      END IF;
      
      -- Allocate strokes according to WHS rules
      IF v_playing_handicap >= 0 THEN
        v_strokes_base := FLOOR(v_playing_handicap / 18)::INT;
        v_strokes_extra := MOD(ROUND(v_playing_handicap)::INT, 18);
        v_strokes_received := v_strokes_base;
        IF v_handicap_index <= v_strokes_extra THEN
          v_strokes_received := v_strokes_received + 1;
        END IF;
      ELSE
        v_ph_abs := ABS(ROUND(v_playing_handicap))::INT;
        v_strokes_base := FLOOR(v_ph_abs / 18)::INT;
        v_strokes_extra := MOD(v_ph_abs, 18);
        v_strokes_received := -v_strokes_base;
        -- Plus golfer gives back strokes starting from easiest holes (18, 17...)
        IF (19 - v_handicap_index) <= v_strokes_extra THEN
          v_strokes_received := v_strokes_received - 1;
        END IF;
      END IF;
      
      v_net_hole_score := v_strokes - v_strokes_received;
      
      IF v_comp_type IN ('stableford', 'betterball') THEN
        -- Stableford points: 2 points for net par, +1 for each stroke under, minimum 0
        v_points := 2 + (v_par - v_net_hole_score);
        IF v_points < 0 THEN
          v_points := 0;
        END IF;
        v_stableford_points := v_stableford_points + v_points;
      ELSIF v_comp_type = 'bogey' THEN
        -- Bogey/Par points: Net Birdie or better (+1), Net Par (0), Net Bogey or worse (-1)
        IF v_net_hole_score < v_par THEN
          v_stableford_points := v_stableford_points + 1;
        ELSIF v_net_hole_score > v_par THEN
          v_stableford_points := v_stableford_points - 1;
        END IF;
      END IF;
    END IF;
  END LOOP;
  
  v_net_score := v_gross_score - v_playing_handicap;
  
  -- If not a points format, stableford_points is null
  IF v_comp_type NOT IN ('stableford', 'betterball', 'bogey') THEN
    v_stableford_points := NULL;
  END IF;
  
  SELECT v_gross_score AS gross_score, v_net_score AS net_score, v_stableford_points AS stableford_points INTO v_result;
  RETURN v_result;
END;
$$ LANGUAGE plpgsql SET search_path = public;
$f$;
  end if;
end
$ddl$;

-- ── Repointing Course ids (run by hand, only after reviewing the check) ────
-- For a table whose check shows "Course ids that map to one club", this
-- rewrites those rows to the club's id. Drop the table's "Course" foreign key
-- first if it still has one. Replace <table> and run once per table:
--
--   update public.<table> x
--   set club_id = c.id::text            -- c.id without ::text if club_id is uuid
--   from public.clubs c
--   where c.course_id = x.club_id::text
--     and (select count(*) from public.clubs c2 where c2.course_id = x.club_id::text) = 1;


-- ═════ 20261219000000_reciprocal_play.sql ═════

-- Reciprocal play
--
-- A member of one club plays a partner club at a reciprocal rate under a
-- bilateral agreement. This replaces the paper introduction letter and the
-- visitors' book with a live membership check, a QR pass and a visit ledger.
--
-- Names and shapes are fixed in docs/reciprocal-play/contract.md, shared with
-- the club-admin portal. Change them there too.
--
-- Ids: users are text (public."User".id, compared with auth.uid()::text);
-- clubs are clubs.id uuid; player_club_memberships.club_id holds the clubs
-- uuid. The repo creates that column as text, but production may have it as
-- uuid, so it is always compared as club_id::text = <uuid>::text, which works
-- for both.
--
-- Every write goes through the security definer functions below. The tables
-- have select policies only.

-- ── Tables ──────────────────────────────────────────────────────────────────

create table if not exists public.reciprocal_agreements (
  id               uuid primary key default gen_random_uuid(),
  club_a           uuid not null references public.clubs(id) on delete cascade,
  club_b           uuid not null references public.clubs(id) on delete cascade,
  status           text not null default 'proposed'
                   check (status in ('proposed', 'active', 'paused', 'ended')),
  proposed_by_club uuid references public.clubs(id) on delete set null,
  proposed_by      text,
  accepted_by      text,
  accepted_at      timestamptz,
  starts_on        date,
  ends_on          date,
  distance_km      numeric,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check (club_a < club_b),
  unique (club_a, club_b)
);
create index if not exists reciprocal_agreements_club_b_idx on public.reciprocal_agreements (club_b);

-- One row per direction. host_club_id is the club being visited; the other
-- party is the home club, which alone sets home_approval.
create table if not exists public.reciprocal_terms (
  id                   uuid primary key default gen_random_uuid(),
  agreement_id         uuid not null references public.reciprocal_agreements(id) on delete cascade,
  host_club_id         uuid not null references public.clubs(id) on delete cascade,
  fee_kes_18           int not null default 0 check (fee_kes_18 >= 0),
  fee_kes_9            int check (fee_kes_9 >= 0),
  visits_per_period    int check (visits_per_period > 0),
  period               text not null default 'month' check (period in ('month', 'year')),
  eligible_types       text[] not null default '{full}',
  blocked_weekdays     smallint[] not null default '{}'
                       check (blocked_weekdays <@ array[1,2,3,4,5,6,7]::smallint[]),
  certificate_required text not null default 'never'
                       check (certificate_required in ('never', 'weekends', 'always')),
  guests_allowed       boolean not null default false,
  advance_days         int not null default 14 check (advance_days between 0 and 365),
  home_approval        text not null default 'auto' check (home_approval in ('auto', 'manual')),
  updated_at           timestamptz not null default now(),
  unique (agreement_id, host_club_id)
);

-- Partners that are not on ScoreCaddie: listed for members, nothing more.
create table if not exists public.reciprocal_offplatform_partners (
  id         uuid primary key default gen_random_uuid(),
  club_id    uuid not null references public.clubs(id) on delete cascade,
  name       text not null,
  location   text,
  notes      text,
  created_at timestamptz not null default now()
);
create index if not exists reciprocal_offplatform_partners_club_idx on public.reciprocal_offplatform_partners (club_id);

create table if not exists public.reciprocal_passes (
  id             uuid primary key default gen_random_uuid(),
  token          text not null unique check (length(token) >= 32),
  code           text not null unique check (code ~ '^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$'),
  player_id      text not null,
  home_club_id   uuid not null references public.clubs(id) on delete cascade,
  host_club_id   uuid not null references public.clubs(id) on delete cascade,
  terms_id       uuid references public.reciprocal_terms(id) on delete set null,
  booking_id     uuid references public.casual_tee_time_bookings(id) on delete set null,
  play_date      date not null,
  holes          smallint not null default 18 check (holes in (9, 18)),
  fee_kes        int not null default 0,
  status         text not null default 'requested'
                 check (status in ('requested', 'approved', 'declined', 'used', 'expired', 'revoked')),
  decided_by     text,
  decided_at     timestamptz,
  handicap_index numeric,
  handicap_as_of timestamptz,
  created_at     timestamptz not null default now()
);
create index if not exists reciprocal_passes_player_idx on public.reciprocal_passes (player_id, play_date desc);
create index if not exists reciprocal_passes_host_idx on public.reciprocal_passes (host_club_id, play_date);
create index if not exists reciprocal_passes_home_idx on public.reciprocal_passes (home_club_id, status);

create table if not exists public.reciprocal_visits (
  id                uuid primary key default gen_random_uuid(),
  pass_id           uuid not null unique references public.reciprocal_passes(id) on delete cascade,
  player_id         text not null,
  home_club_id      uuid not null references public.clubs(id) on delete cascade,
  host_club_id      uuid not null references public.clubs(id) on delete cascade,
  played_on         date not null,
  checked_in_by     text,
  rate_kes          int not null default 0,
  payment           text not null default 'at_shop',
  payment_reference text,
  created_at        timestamptz not null default now()
);
create index if not exists reciprocal_visits_host_idx on public.reciprocal_visits (host_club_id, played_on);
create index if not exists reciprocal_visits_home_idx on public.reciprocal_visits (home_club_id, played_on);
create index if not exists reciprocal_visits_player_idx on public.reciprocal_visits (player_id, host_club_id, played_on);

alter table public.casual_tee_time_bookings
  add column if not exists rate_type text check (rate_type in ('member', 'reciprocal', 'visitor', 'guest')),
  add column if not exists fee_kes int,
  add column if not exists pass_id uuid references public.reciprocal_passes(id) on delete set null;

-- ── Helpers ─────────────────────────────────────────────────────────────────

-- Club days run on Kenyan time, not the database's UTC.
create or replace function public.reciprocal_today()
returns date
language sql
stable
set search_path = public
as $$
  select (now() at time zone 'Africa/Nairobi')::date;
$$;

create or replace function public.reciprocal_km_between(lat1 numeric, lon1 numeric, lat2 numeric, lon2 numeric)
returns numeric
language sql
immutable
set search_path = public
as $$
  select case when lat1 is null or lon1 is null or lat2 is null or lon2 is null then null
  else round((2 * 6371 * asin(sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2)
      + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lon2 - lon1) / 2), 2)
  )))::numeric, 1) end;
$$;

-- The caller's club as an active club admin, else null. (get_user_club_id
-- ignores is_active and returns text, so it is not reused here.)
create or replace function public.reciprocal_admin_club()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select ca.club_id from public.club_admins ca
  where ca.user_id = auth.uid() and coalesce(ca.is_active, true)
  order by ca.created_at
  limit 1;
$$;

create or replace function public.reciprocal_good_standing(p_player text, p_club uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.player_club_memberships m
    where m.player_id = p_player
      and m.club_id::text = p_club::text
      and m.status = 'active'
      and (m.renewal_date is null or m.renewal_date >= public.reciprocal_today())
  );
$$;

-- The agreement between two clubs that is in force on a date, if any.
create or replace function public.reciprocal_agreement_between(p_x uuid, p_y uuid, p_on date)
returns public.reciprocal_agreements
language sql
stable
security definer
set search_path = public
as $$
  select a.* from public.reciprocal_agreements a
  where a.club_a = least(p_x, p_y) and a.club_b = greatest(p_x, p_y)
    and a.status = 'active'
    and (a.starts_on is null or a.starts_on <= p_on)
    and (a.ends_on is null or a.ends_on >= p_on);
$$;

-- Start of the cap period that holds a date.
create or replace function public.reciprocal_period_start(p_period text, p_on date)
returns date
language sql
immutable
set search_path = public
as $$
  select date_trunc(case when p_period = 'year' then 'year' else 'month' end, p_on)::date;
$$;

-- Visits counted against a cap: checked-in visits plus live passes (requested
-- or approved) in the period. Declined, expired and revoked passes don't count.
create or replace function public.reciprocal_visits_used(
  p_player text, p_host uuid, p_period text, p_on date, p_except_pass uuid default null)
returns int
language sql
stable
security definer
set search_path = public
as $$
  with bounds as (
    select public.reciprocal_period_start(p_period, p_on) as s,
           (public.reciprocal_period_start(p_period, p_on)
             + case when p_period = 'year' then interval '1 year' else interval '1 month' end)::date as e
  )
  select (
    (select count(*) from public.reciprocal_visits v, bounds b
      where v.player_id = p_player and v.host_club_id = p_host
        and v.played_on >= b.s and v.played_on < b.e)
    +
    (select count(*) from public.reciprocal_passes p, bounds b
      where p.player_id = p_player and p.host_club_id = p_host
        and p.status in ('requested', 'approved')
        and p.play_date >= b.s and p.play_date < b.e
        and p.id is distinct from p_except_pass)
  )::int;
$$;

create or replace function public.reciprocal_terms_json(t public.reciprocal_terms)
returns jsonb
language sql
stable
set search_path = public
as $$
  select case when t.id is null then null else jsonb_build_object(
    'id', t.id,
    'agreement_id', t.agreement_id,
    'host_club_id', t.host_club_id,
    'fee_kes_18', t.fee_kes_18,
    'fee_kes_9', t.fee_kes_9,
    'visits_per_period', t.visits_per_period,
    'period', t.period,
    'eligible_types', to_jsonb(t.eligible_types),
    'blocked_weekdays', to_jsonb(t.blocked_weekdays),
    'certificate_required', t.certificate_required,
    'guests_allowed', t.guests_allowed,
    'advance_days', t.advance_days,
    'home_approval', t.home_approval
  ) end;
$$;

-- The caller's home club: the club flagged as home, else their oldest active
-- membership. Only memberships whose club_id names a clubs row count.
create or replace function public.reciprocal_home_club(p_player text)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select c.id from public.player_club_memberships m
  join public.clubs c on c.id::text = m.club_id::text
  where m.player_id = p_player
  order by m.is_home_club desc, (m.status = 'active') desc, m.created_at
  limit 1;
$$;

create or replace function public.reciprocal_new_code()
returns text
language plpgsql
volatile
set search_path = public
as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  b bytea;
  c text;
  i int;
begin
  loop
    b := uuid_send(gen_random_uuid());
    c := '';
    -- 32 symbols, so a byte mod 32 is unbiased. Bytes 6 and 8 carry the uuid
    -- version and variant bits, so use the others.
    foreach i in array array[0, 1, 2, 3, 10, 11] loop
      c := c || substr(alphabet, (get_byte(b, i) % 32) + 1, 1);
    end loop;
    exit when not exists (select 1 from public.reciprocal_passes where code = c);
  end loop;
  return c;
end;
$$;

-- Notify a club's admins in the portal inbox. The portal and the
-- security_hardening policy key admin_notifications.club_id on the clubs uuid,
-- but the table was first created referencing "Course"(id), and which one
-- production enforces is unverified. So: try the clubs uuid, fall back to the
-- club's course id, and never let a missing inbox row undo a pass or an
-- agreement change.
create or replace function public.reciprocal_notify_club(p_club uuid, p_title text, p_message text, p_link text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_course text;
begin
  begin
    insert into public.admin_notifications (club_id, title, message, link)
    values (p_club, p_title, p_message, p_link);
    return;
  exception when foreign_key_violation then
    null;
  end;
  select course_id::text into v_course from public.clubs where id = p_club;
  if v_course is null then
    return;
  end if;
  begin
    insert into public.admin_notifications (club_id, title, message, link)
    values (v_course, p_title, p_message, p_link);
  exception when foreign_key_violation then
    null;
  end;
end;
$$;

create or replace function public.reciprocal_notify_player(p_player text, p_title text, p_body text, p_data jsonb)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public."Notification" ("userId", title, body, "dataJson")
  values (p_player, p_title, p_body, p_data::text);
$$;

-- ── Player functions (app) ──────────────────────────────────────────────────

create or replace function public.reciprocal_partners(p_club uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_club uuid := coalesce(p_club, public.reciprocal_home_club(auth.uid()::text));
  v_on   jsonb;
  v_off  jsonb;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if v_club is null then
    return '[]'::jsonb;
  end if;

  select coalesce(jsonb_agg(row order by row->>'name'), '[]'::jsonb) into v_on
  from (
    select jsonb_build_object(
      'on_platform', true,
      'agreement_id', a.id,
      'club_id', pc.id,
      'name', pc.name,
      'location', pc.location,
      'logo_url', pc.logo_url,
      'course_id', pc.course_id,
      'distance_km', a.distance_km,
      'terms_as_visitor', public.reciprocal_terms_json(t)
    ) as row
    from public.reciprocal_agreements a
    join public.clubs pc on pc.id = case when a.club_a = v_club then a.club_b else a.club_a end
    left join public.reciprocal_terms t on t.agreement_id = a.id and t.host_club_id = pc.id
    where (a.club_a = v_club or a.club_b = v_club)
      and a.status = 'active'
      and (a.ends_on is null or a.ends_on >= public.reciprocal_today())
  ) s;

  select coalesce(jsonb_agg(jsonb_build_object(
      'on_platform', false,
      'id', o.id,
      'club_id', null,
      'name', o.name,
      'location', o.location,
      'notes', o.notes
    ) order by o.name), '[]'::jsonb) into v_off
  from public.reciprocal_offplatform_partners o
  where o.club_id = v_club;

  return v_on || v_off;
end;
$$;

-- Whether the caller may play p_host_club on p_date at the reciprocal rate.
-- Terms (fee, cap, weekdays) come back whenever an agreement is found, even
-- when not eligible, so the app can show the rate with the reason.
create or replace function public.reciprocal_eligibility(p_host_club uuid, p_date date, p_holes int default 18)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_player text := auth.uid()::text;
  v_today  date := public.reciprocal_today();
  -- The agreement is looked up as of the play date, or today for a past date
  -- (which then fails as past_date rather than no_agreement).
  v_on     date := greatest(coalesce(p_date, public.reciprocal_today()), public.reciprocal_today());
  v_home   uuid;
  v_member public.player_club_memberships;
  v_agr    public.reciprocal_agreements;
  v_terms  public.reciprocal_terms;
  v_used   int := 0;
  v_reason text;
  v_fee    int;
begin
  if v_player is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;

  -- The player's membership at a club that has an agreement with the host,
  -- home club first. Falls back to any membership so "not a member" and "no
  -- agreement" can be told apart.
  select m.* into v_member
  from public.player_club_memberships m
  join public.clubs c on c.id::text = m.club_id::text
  where m.player_id = v_player and c.id <> p_host_club
  order by ((public.reciprocal_agreement_between(c.id, p_host_club, v_on)).id is not null) desc,
           m.is_home_club desc, (m.status = 'active') desc, m.created_at
  limit 1;

  if v_member.id is null then
    v_reason := 'not_member';
  else
    v_home := v_member.club_id::uuid;
    v_agr := public.reciprocal_agreement_between(v_home, p_host_club, v_on);
    if v_agr.id is null then
      v_reason := 'no_agreement';
    else
      select * into v_terms from public.reciprocal_terms
      where agreement_id = v_agr.id and host_club_id = p_host_club;
      if v_terms.id is null then
        v_reason := 'no_agreement';
      end if;
    end if;
  end if;

  if v_terms.id is not null then
    v_fee := case when p_holes = 9 then v_terms.fee_kes_9 else v_terms.fee_kes_18 end;
    v_used := public.reciprocal_visits_used(v_player, p_host_club, v_terms.period, coalesce(p_date, v_today));

    if not public.reciprocal_good_standing(v_player, v_home) then
      v_reason := 'not_good_standing';
    elsif not (v_member.membership_type = any (v_terms.eligible_types)) then
      v_reason := 'type_not_eligible';
    elsif v_terms.visits_per_period is not null and v_used >= v_terms.visits_per_period then
      v_reason := 'cap_reached';
    elsif p_date is not null and extract(isodow from p_date)::smallint = any (v_terms.blocked_weekdays) then
      v_reason := 'blocked_day';
    elsif p_date is not null and p_date < v_today then
      v_reason := 'past_date';
    elsif p_date is not null and p_date > v_today + v_terms.advance_days then
      v_reason := 'too_far_ahead';
    elsif p_holes = 9 and v_terms.fee_kes_9 is null then
      v_reason := 'holes_not_offered';
    end if;
  end if;

  return jsonb_build_object(
    'eligible', v_reason is null,
    'reason', v_reason,
    'fee_kes', v_fee,
    'fee_kes_18', v_terms.fee_kes_18,
    'fee_kes_9', v_terms.fee_kes_9,
    'visits_used', v_used,
    'visits_cap', v_terms.visits_per_period,
    'period', v_terms.period,
    'blocked_weekdays', to_jsonb(v_terms.blocked_weekdays),
    'advance_days', v_terms.advance_days,
    'certificate_required', v_terms.certificate_required,
    'guests_allowed', v_terms.guests_allowed,
    'home_approval', v_terms.home_approval,
    'home_club_id', v_home,
    'home_club_name', (select name from public.clubs where id = v_home),
    'terms_id', v_terms.id
  );
end;
$$;

create or replace function public.request_reciprocal_pass(
  p_host_club uuid, p_date date, p_holes int default 18, p_booking_id uuid default null)
returns public.reciprocal_passes
language plpgsql
security definer
set search_path = public
as $$
declare
  v_player  text := auth.uid()::text;
  v_elig    jsonb;
  v_terms   public.reciprocal_terms;
  v_booking public.casual_tee_time_bookings;
  v_pass    public.reciprocal_passes;
  v_hcp     numeric;
  v_name    text;
  v_host    text;
begin
  if v_player is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if p_holes not in (9, 18) then
    raise exception 'holes_not_offered';
  end if;

  v_elig := public.reciprocal_eligibility(p_host_club, p_date, p_holes);
  if not (v_elig->>'eligible')::boolean then
    raise exception '%', v_elig->>'reason';
  end if;
  select * into v_terms from public.reciprocal_terms where id = (v_elig->>'terms_id')::uuid;

  if p_booking_id is not null then
    select b.* into v_booking from public.casual_tee_time_bookings b where b.id = p_booking_id for update;
    if v_booking.id is null or v_booking.player_id is distinct from v_player then
      raise exception 'booking_not_found';
    end if;
    if v_booking.booking_date <> p_date
       or v_booking.course_id is distinct from (select course_id from public.clubs where id = p_host_club) then
      raise exception 'booking_mismatch';
    end if;
    if v_booking.pass_id is not null then
      raise exception 'booking_has_pass';
    end if;
  end if;

  select u."handicapIndex", u.name into v_hcp, v_name from public."User" u where u.id = v_player;

  insert into public.reciprocal_passes (
    token, code, player_id, home_club_id, host_club_id, terms_id, booking_id,
    play_date, holes, fee_kes, status, decided_at, handicap_index, handicap_as_of)
  values (
    replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
    public.reciprocal_new_code(),
    v_player, (v_elig->>'home_club_id')::uuid, p_host_club, v_terms.id, p_booking_id,
    p_date, p_holes, (v_elig->>'fee_kes')::int,
    case when v_terms.home_approval = 'auto' then 'approved' else 'requested' end,
    case when v_terms.home_approval = 'auto' then now() end,
    v_hcp, now())
  returning * into v_pass;

  if p_booking_id is not null then
    update public.casual_tee_time_bookings
    set rate_type = 'reciprocal', fee_kes = v_pass.fee_kes, pass_id = v_pass.id
    where id = p_booking_id;
  end if;

  if v_pass.status = 'requested' then
    select name into v_host from public.clubs where id = p_host_club;
    perform public.reciprocal_notify_club(
      v_pass.home_club_id,
      'Reciprocal pass request',
      coalesce(v_name, 'A member') || ' asks to play ' || coalesce(v_host, 'a partner club')
        || ' on ' || to_char(p_date, 'Dy DD Mon') || '.',
      '/reciprocal?pass=' || v_pass.id);
  end if;

  return v_pass;
end;
$$;

-- The caller's passes, newest play date first, with the clubs' names.
create or replace function public.my_reciprocal_passes()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(to_jsonb(p) || jsonb_build_object(
      'host_club_name', h.name,
      'host_logo_url', h.logo_url,
      'host_course_id', h.course_id,
      'home_club_name', hm.name,
      'tee_time', b.tee_time,
      'qr_payload', 'scorecaddie://pass/' || p.token
    ) order by p.play_date desc, p.created_at desc), '[]'::jsonb)
  from public.reciprocal_passes p
  join public.clubs h on h.id = p.host_club_id
  join public.clubs hm on hm.id = p.home_club_id
  left join public.casual_tee_time_bookings b on b.id = p.booking_id
  where p.player_id = auth.uid()::text;
$$;

-- The player cancels a pass they no longer need (or the booking it came
-- with). Cancelled passes don't count against the cap.
create or replace function public.cancel_reciprocal_pass(p_pass uuid)
returns public.reciprocal_passes
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pass public.reciprocal_passes;
begin
  select * into v_pass from public.reciprocal_passes where id = p_pass for update;
  if v_pass.id is null or v_pass.player_id is distinct from auth.uid()::text then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if v_pass.status not in ('requested', 'approved') then
    raise exception 'not_cancellable';
  end if;

  update public.reciprocal_passes
  set status = 'revoked', decided_by = auth.uid()::text, decided_at = now()
  where id = p_pass returning * into v_pass;
  return v_pass;
end;
$$;

-- ── Home club admin (portal) ────────────────────────────────────────────────

create or replace function public.decide_reciprocal_pass(p_pass uuid, p_approve boolean)
returns public.reciprocal_passes
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club uuid := public.reciprocal_admin_club();
  v_pass public.reciprocal_passes;
  v_host text;
begin
  select * into v_pass from public.reciprocal_passes where id = p_pass for update;
  if v_pass.id is null or v_club is null or v_pass.home_club_id <> v_club then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if v_pass.status <> 'requested' then
    raise exception 'not_requested';
  end if;

  update public.reciprocal_passes
  set status = case when p_approve then 'approved' else 'declined' end,
      decided_by = auth.uid()::text, decided_at = now()
  where id = p_pass
  returning * into v_pass;

  if not p_approve and v_pass.booking_id is not null then
    -- The tee time stays booked but loses the reciprocal rate.
    update public.casual_tee_time_bookings
    set rate_type = 'visitor', fee_kes = null, pass_id = null
    where id = v_pass.booking_id and pass_id = v_pass.id;
  end if;

  select name into v_host from public.clubs where id = v_pass.host_club_id;
  perform public.reciprocal_notify_player(
    v_pass.player_id,
    case when p_approve then 'Reciprocal pass approved' else 'Reciprocal pass declined' end,
    case when p_approve
      then 'Your pass for ' || coalesce(v_host, 'the partner club') || ' on ' || to_char(v_pass.play_date, 'Dy DD Mon') || ' is ready.'
      else 'Your club declined the pass for ' || coalesce(v_host, 'the partner club') || ' on ' || to_char(v_pass.play_date, 'Dy DD Mon') || '.'
    end,
    jsonb_build_object('type', 'reciprocalPass', 'pass_id', v_pass.id, 'status', v_pass.status));

  return v_pass;
end;
$$;

create or replace function public.set_reciprocal_home_approval(p_terms uuid, p_mode text)
returns public.reciprocal_terms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club  uuid := public.reciprocal_admin_club();
  v_terms public.reciprocal_terms;
  v_agr   public.reciprocal_agreements;
begin
  if p_mode not in ('auto', 'manual') then
    raise exception 'invalid_mode';
  end if;
  select * into v_terms from public.reciprocal_terms where id = p_terms for update;
  select * into v_agr from public.reciprocal_agreements where id = v_terms.agreement_id;
  if v_terms.id is null or v_club is null
     or v_club not in (v_agr.club_a, v_agr.club_b) or v_club = v_terms.host_club_id then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  update public.reciprocal_terms set home_approval = p_mode, updated_at = now()
  where id = p_terms returning * into v_terms;
  return v_terms;
end;
$$;

-- ── Host club admin (portal) ────────────────────────────────────────────────

create or replace function public.propose_reciprocal_agreement(p_partner uuid)
returns public.reciprocal_agreements
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club uuid := public.reciprocal_admin_club();
  v_agr  public.reciprocal_agreements;
  v_km   numeric;
  v_name text;
begin
  if v_club is null then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if p_partner is null or p_partner = v_club or not exists (select 1 from public.clubs where id = p_partner) then
    raise exception 'invalid_partner';
  end if;

  select public.reciprocal_km_between(ca.latitude, ca.longitude, cb.latitude, cb.longitude) into v_km
  from public.clubs a
  join public.clubs b on b.id = p_partner
  left join public."Course" ca on ca.id = a.course_id
  left join public."Course" cb on cb.id = b.course_id
  where a.id = v_club;

  select * into v_agr from public.reciprocal_agreements
  where club_a = least(v_club, p_partner) and club_b = greatest(v_club, p_partner) for update;

  if v_agr.id is not null and v_agr.status <> 'ended' then
    raise exception 'agreement_exists';
  end if;

  if v_agr.id is null then
    insert into public.reciprocal_agreements (club_a, club_b, status, proposed_by_club, proposed_by, distance_km)
    values (least(v_club, p_partner), greatest(v_club, p_partner), 'proposed', v_club, auth.uid()::text, v_km)
    returning * into v_agr;
  else
    -- Re-proposing an ended agreement reuses its row (one row per pair).
    update public.reciprocal_agreements
    set status = 'proposed', proposed_by_club = v_club, proposed_by = auth.uid()::text,
        accepted_by = null, accepted_at = null, starts_on = null, ends_on = null,
        distance_km = v_km, updated_at = now()
    where id = v_agr.id returning * into v_agr;
  end if;

  insert into public.reciprocal_terms (agreement_id, host_club_id)
  values (v_agr.id, v_club), (v_agr.id, p_partner)
  on conflict (agreement_id, host_club_id) do nothing;

  select name into v_name from public.clubs where id = v_club;
  perform public.reciprocal_notify_club(
    p_partner, 'Reciprocal agreement proposed',
    coalesce(v_name, 'A club') || ' proposes a reciprocal play agreement.',
    '/reciprocal?agreement=' || v_agr.id);

  return v_agr;
end;
$$;

create or replace function public.respond_reciprocal_agreement(p_agreement uuid, p_accept boolean)
returns public.reciprocal_agreements
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club uuid := public.reciprocal_admin_club();
  v_agr  public.reciprocal_agreements;
  v_name text;
begin
  select * into v_agr from public.reciprocal_agreements where id = p_agreement for update;
  if v_agr.id is null or v_club is null or v_club not in (v_agr.club_a, v_agr.club_b)
     or v_club = v_agr.proposed_by_club then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if v_agr.status <> 'proposed' then
    raise exception 'not_proposed';
  end if;

  update public.reciprocal_agreements
  set status = case when p_accept then 'active' else 'ended' end,
      accepted_by = case when p_accept then auth.uid()::text end,
      accepted_at = case when p_accept then now() end,
      starts_on = case when p_accept then public.reciprocal_today() end,
      ends_on = case when p_accept then null else public.reciprocal_today() end,
      updated_at = now()
  where id = p_agreement returning * into v_agr;

  select name into v_name from public.clubs where id = v_club;
  perform public.reciprocal_notify_club(
    v_agr.proposed_by_club,
    case when p_accept then 'Reciprocal agreement accepted' else 'Reciprocal agreement declined' end,
    coalesce(v_name, 'The partner club') || case when p_accept then ' accepted' else ' declined' end
      || ' your reciprocal play agreement.',
    '/reciprocal?agreement=' || v_agr.id);

  return v_agr;
end;
$$;

create or replace function public.set_reciprocal_agreement_status(p_agreement uuid, p_status text)
returns public.reciprocal_agreements
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club uuid := public.reciprocal_admin_club();
  v_agr  public.reciprocal_agreements;
begin
  if p_status not in ('paused', 'active', 'ended') then
    raise exception 'invalid_status';
  end if;
  select * into v_agr from public.reciprocal_agreements where id = p_agreement for update;
  if v_agr.id is null or v_club is null or v_club not in (v_agr.club_a, v_agr.club_b) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if (p_status = 'active' and v_agr.status <> 'paused')
     or (p_status = 'paused' and v_agr.status <> 'active')
     or (p_status = 'ended' and v_agr.status = 'ended') then
    raise exception 'invalid_transition';
  end if;

  update public.reciprocal_agreements
  set status = p_status,
      ends_on = case when p_status = 'ended' then public.reciprocal_today() else ends_on end,
      updated_at = now()
  where id = p_agreement returning * into v_agr;

  if p_status = 'ended' then
    -- Passes for days the agreement no longer covers can't be used.
    update public.reciprocal_passes p
    set status = 'revoked', decided_by = auth.uid()::text, decided_at = now()
    from public.reciprocal_terms t
    where t.id = p.terms_id and t.agreement_id = v_agr.id
      and p.status in ('requested', 'approved') and p.play_date > public.reciprocal_today();
  end if;

  return v_agr;
end;
$$;

-- Set the terms for visitors to the caller's club. Every field except
-- home_approval (the other club's to set); missing keys keep their value.
create or replace function public.upsert_reciprocal_terms(p_agreement uuid, p_terms jsonb)
returns public.reciprocal_terms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club  uuid := public.reciprocal_admin_club();
  v_agr   public.reciprocal_agreements;
  v_terms public.reciprocal_terms;
begin
  select * into v_agr from public.reciprocal_agreements where id = p_agreement;
  if v_agr.id is null or v_club is null or v_club not in (v_agr.club_a, v_agr.club_b) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if v_agr.status = 'ended' then
    raise exception 'agreement_ended';
  end if;

  insert into public.reciprocal_terms (agreement_id, host_club_id)
  values (p_agreement, v_club)
  on conflict (agreement_id, host_club_id) do nothing;

  update public.reciprocal_terms t set
    fee_kes_18 = case when p_terms ? 'fee_kes_18' then (p_terms->>'fee_kes_18')::int else t.fee_kes_18 end,
    fee_kes_9 = case when p_terms ? 'fee_kes_9' then (p_terms->>'fee_kes_9')::int else t.fee_kes_9 end,
    visits_per_period = case when p_terms ? 'visits_per_period' then (p_terms->>'visits_per_period')::int else t.visits_per_period end,
    period = case when p_terms ? 'period' then p_terms->>'period' else t.period end,
    eligible_types = case when p_terms ? 'eligible_types'
      then array(select jsonb_array_elements_text(p_terms->'eligible_types')) else t.eligible_types end,
    blocked_weekdays = case when p_terms ? 'blocked_weekdays'
      then array(select (x)::smallint from jsonb_array_elements_text(p_terms->'blocked_weekdays') x order by 1)
      else t.blocked_weekdays end,
    certificate_required = case when p_terms ? 'certificate_required' then p_terms->>'certificate_required' else t.certificate_required end,
    guests_allowed = case when p_terms ? 'guests_allowed' then (p_terms->>'guests_allowed')::boolean else t.guests_allowed end,
    advance_days = case when p_terms ? 'advance_days' then (p_terms->>'advance_days')::int else t.advance_days end,
    updated_at = now()
  where t.agreement_id = p_agreement and t.host_club_id = v_club
  returning * into v_terms;

  return v_terms;
end;
$$;

-- What the host's shop sees when it scans a pass or types its code. Read only.
create or replace function public.preview_reciprocal_pass(p_token_or_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_club  uuid := public.reciprocal_admin_club();
  v_key   text := btrim(coalesce(p_token_or_code, ''));
  v_pass  public.reciprocal_passes;
  v_terms public.reciprocal_terms;
  v_user  record;
  v_type  text;
  v_good  boolean;
  v_used  int;
  v_problem text;
begin
  if v_club is null then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  v_key := regexp_replace(v_key, '^scorecaddie://pass/', '');

  select * into v_pass from public.reciprocal_passes
  where token = v_key or code = upper(v_key)
  limit 1;
  if v_pass.id is null then
    raise exception 'pass_not_found';
  end if;

  if v_pass.host_club_id <> v_club then
    -- Another club's pass: say so and show nothing about the player.
    return jsonb_build_object('pass_id', null, 'problem', 'wrong_club');
  end if;

  select u.name, u."avatarUrl" as photo into v_user from public."User" u where u.id = v_pass.player_id;
  select m.membership_type into v_type from public.player_club_memberships m
  where m.player_id = v_pass.player_id and m.club_id::text = v_pass.home_club_id::text;
  v_good := public.reciprocal_good_standing(v_pass.player_id, v_pass.home_club_id);
  select * into v_terms from public.reciprocal_terms where id = v_pass.terms_id;
  select count(*)::int into v_used from public.reciprocal_visits v
  where v.player_id = v_pass.player_id and v.host_club_id = v_club
    and v.played_on >= public.reciprocal_period_start(coalesce(v_terms.period, 'month'), v_pass.play_date)
    and v.played_on < (public.reciprocal_period_start(coalesce(v_terms.period, 'month'), v_pass.play_date)
      + case when v_terms.period = 'year' then interval '1 year' else interval '1 month' end)::date;

  v_problem := case
    when v_pass.status = 'revoked' then 'revoked'
    when v_pass.status = 'used' then 'already_used'
    when v_pass.status = 'expired' or v_pass.play_date < public.reciprocal_today() then 'expired'
    when v_pass.status <> 'approved' then 'not_approved'
    when v_pass.play_date <> public.reciprocal_today() then 'wrong_date'
    when not v_good then 'not_good_standing'
  end;

  return jsonb_build_object(
    'pass_id', v_pass.id,
    'player_name', v_user.name,
    'player_photo_url', v_user.photo,
    'home_club_name', (select name from public.clubs where id = v_pass.home_club_id),
    'good_standing', v_good,
    'membership_type', v_type,
    'handicap_index', v_pass.handicap_index,
    'handicap_as_of', v_pass.handicap_as_of,
    'play_date', v_pass.play_date,
    'holes', v_pass.holes,
    'fee_kes', v_pass.fee_kes,
    'visits_used', v_used,
    'visits_cap', v_terms.visits_per_period,
    'status', v_pass.status,
    'code', v_pass.code,
    'problem', v_problem
  );
end;
$$;

create or replace function public.check_in_reciprocal(p_pass uuid)
returns public.reciprocal_visits
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club    uuid := public.reciprocal_admin_club();
  v_pass    public.reciprocal_passes;
  v_preview jsonb;
  v_terms   public.reciprocal_terms;
  v_visit   public.reciprocal_visits;
begin
  select * into v_pass from public.reciprocal_passes where id = p_pass for update;
  if v_pass.id is null or v_club is null or v_pass.host_club_id <> v_club then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  v_preview := public.preview_reciprocal_pass(v_pass.token);
  if v_preview->>'problem' is not null then
    raise exception '%', v_preview->>'problem';
  end if;
  if (public.reciprocal_agreement_between(v_pass.home_club_id, v_pass.host_club_id, v_pass.play_date)).id is null then
    raise exception 'no_agreement';
  end if;

  select * into v_terms from public.reciprocal_terms where id = v_pass.terms_id;
  if v_terms.visits_per_period is not null
     and (v_preview->>'visits_used')::int >= v_terms.visits_per_period then
    raise exception 'cap_reached';
  end if;

  insert into public.reciprocal_visits (pass_id, player_id, home_club_id, host_club_id, played_on, checked_in_by, rate_kes)
  values (v_pass.id, v_pass.player_id, v_pass.home_club_id, v_pass.host_club_id, v_pass.play_date,
          auth.uid()::text, v_pass.fee_kes)
  returning * into v_visit;

  update public.reciprocal_passes set status = 'used' where id = v_pass.id;
  return v_visit;
end;
$$;

-- Visits each way with every partner of the caller's club. balance is
-- visits_in - visits_out: positive means the caller's club hosted more.
create or replace function public.reciprocal_report(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_club uuid := public.reciprocal_admin_club();
  v_out  jsonb;
begin
  if v_club is null then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  with partners as (
    select case when a.club_a = v_club then a.club_b else a.club_a end as pid
    from public.reciprocal_agreements a where v_club in (a.club_a, a.club_b)
    union
    select v.home_club_id from public.reciprocal_visits v where v.host_club_id = v_club
    union
    select v.host_club_id from public.reciprocal_visits v where v.home_club_id = v_club
  ),
  rows as (
    select p.pid, c.name,
      (select count(*) from public.reciprocal_visits v
        where v.host_club_id = v_club and v.home_club_id = p.pid and v.played_on between p_from and p_to)::int as vin,
      (select count(*) from public.reciprocal_visits v
        where v.host_club_id = p.pid and v.home_club_id = v_club and v.played_on between p_from and p_to)::int as vout,
      (select coalesce(sum(v.rate_kes), 0) from public.reciprocal_visits v
        where v.host_club_id = v_club and v.home_club_id = p.pid and v.played_on between p_from and p_to)::int as fin,
      (select coalesce(sum(v.rate_kes), 0) from public.reciprocal_visits v
        where v.host_club_id = p.pid and v.home_club_id = v_club and v.played_on between p_from and p_to)::int as fout
    from partners p join public.clubs c on c.id = p.pid
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'partner_club_id', pid,
      'partner_name', name,
      'visits_in', vin,
      'visits_out', vout,
      'fees_in_kes', fin,
      'fees_out_kes', fout,
      'balance', vin - vout
    ) order by name), '[]'::jsonb) into v_out
  from rows;

  return v_out;
end;
$$;

-- Off-platform partners: the host club lists them; members only see them.
create or replace function public.upsert_reciprocal_offplatform_partner(
  p_id uuid, p_name text, p_location text default null, p_notes text default null)
returns public.reciprocal_offplatform_partners
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club uuid := public.reciprocal_admin_club();
  v_row  public.reciprocal_offplatform_partners;
begin
  if v_club is null then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if coalesce(btrim(p_name), '') = '' then
    raise exception 'name_required';
  end if;
  if p_id is null then
    insert into public.reciprocal_offplatform_partners (club_id, name, location, notes)
    values (v_club, btrim(p_name), p_location, p_notes) returning * into v_row;
  else
    update public.reciprocal_offplatform_partners
    set name = btrim(p_name), location = p_location, notes = p_notes
    where id = p_id and club_id = v_club returning * into v_row;
    if v_row.id is null then
      raise exception 'not_allowed' using errcode = '42501';
    end if;
  end if;
  return v_row;
end;
$$;

create or replace function public.delete_reciprocal_offplatform_partner(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.reciprocal_offplatform_partners
  where id = p_id and club_id = public.reciprocal_admin_club();
  if not found then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
end;
$$;

-- ── Job ─────────────────────────────────────────────────────────────────────

create or replace function public.expire_reciprocal_passes()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_passes int;
  v_agrs   int;
begin
  update public.reciprocal_passes set status = 'expired'
  where status in ('approved', 'requested') and play_date < public.reciprocal_today();
  get diagnostics v_passes = row_count;

  update public.reciprocal_agreements set status = 'ended', updated_at = now()
  where status in ('active', 'paused', 'proposed') and ends_on is not null and ends_on < public.reciprocal_today();
  get diagnostics v_agrs = row_count;

  return jsonb_build_object('passes_expired', v_passes, 'agreements_ended', v_agrs);
end;
$$;

-- ── RLS ─────────────────────────────────────────────────────────────────────

alter table public.reciprocal_agreements enable row level security;
alter table public.reciprocal_terms enable row level security;
alter table public.reciprocal_offplatform_partners enable row level security;
alter table public.reciprocal_passes enable row level security;
alter table public.reciprocal_visits enable row level security;

drop policy if exists "reciprocal_agreements_read" on public.reciprocal_agreements;
create policy "reciprocal_agreements_read" on public.reciprocal_agreements for select to authenticated
  using (status = 'active'
         or (select public.reciprocal_admin_club()) in (club_a, club_b)
         or (select public.is_super_admin()));

drop policy if exists "reciprocal_terms_read" on public.reciprocal_terms;
create policy "reciprocal_terms_read" on public.reciprocal_terms for select to authenticated
  using (exists (
    select 1 from public.reciprocal_agreements a
    where a.id = reciprocal_terms.agreement_id
      and (a.status = 'active'
           or (select public.reciprocal_admin_club()) in (a.club_a, a.club_b)
           or (select public.is_super_admin()))));

drop policy if exists "reciprocal_offplatform_read" on public.reciprocal_offplatform_partners;
create policy "reciprocal_offplatform_read" on public.reciprocal_offplatform_partners for select to authenticated
  using (true);

drop policy if exists "reciprocal_passes_read" on public.reciprocal_passes;
create policy "reciprocal_passes_read" on public.reciprocal_passes for select to authenticated
  using (player_id = (select auth.uid())::text
         or (select public.reciprocal_admin_club()) in (home_club_id, host_club_id)
         or (select public.is_super_admin()));

drop policy if exists "reciprocal_visits_read" on public.reciprocal_visits;
create policy "reciprocal_visits_read" on public.reciprocal_visits for select to authenticated
  using (player_id = (select auth.uid())::text
         or (select public.reciprocal_admin_club()) in (home_club_id, host_club_id)
         or (select public.is_super_admin()));

revoke insert, update, delete on public.reciprocal_agreements, public.reciprocal_terms,
  public.reciprocal_offplatform_partners, public.reciprocal_passes, public.reciprocal_visits
  from anon, authenticated;
revoke all on public.reciprocal_agreements, public.reciprocal_terms,
  public.reciprocal_offplatform_partners, public.reciprocal_passes, public.reciprocal_visits
  from anon;
grant select on public.reciprocal_agreements, public.reciprocal_terms,
  public.reciprocal_offplatform_partners, public.reciprocal_passes, public.reciprocal_visits
  to authenticated;

-- ── Function grants ─────────────────────────────────────────────────────────
-- Internal helpers stay private; the API is for signed-in users only.

revoke execute on function
  public.reciprocal_good_standing(text, uuid),
  public.reciprocal_agreement_between(uuid, uuid, date),
  public.reciprocal_visits_used(text, uuid, text, date, uuid),
  public.reciprocal_home_club(text),
  public.reciprocal_new_code(),
  public.reciprocal_notify_club(uuid, text, text, text),
  public.reciprocal_notify_player(text, text, text, jsonb),
  public.expire_reciprocal_passes()
  from public, anon, authenticated;

revoke execute on function
  public.reciprocal_partners(uuid),
  public.reciprocal_eligibility(uuid, date, int),
  public.request_reciprocal_pass(uuid, date, int, uuid),
  public.my_reciprocal_passes(),
  public.cancel_reciprocal_pass(uuid),
  public.decide_reciprocal_pass(uuid, boolean),
  public.set_reciprocal_home_approval(uuid, text),
  public.propose_reciprocal_agreement(uuid),
  public.respond_reciprocal_agreement(uuid, boolean),
  public.set_reciprocal_agreement_status(uuid, text),
  public.upsert_reciprocal_terms(uuid, jsonb),
  public.preview_reciprocal_pass(text),
  public.check_in_reciprocal(uuid),
  public.reciprocal_report(date, date),
  public.upsert_reciprocal_offplatform_partner(uuid, text, text, text),
  public.delete_reciprocal_offplatform_partner(uuid)
  from public, anon;

grant execute on function
  public.reciprocal_partners(uuid),
  public.reciprocal_eligibility(uuid, date, int),
  public.request_reciprocal_pass(uuid, date, int, uuid),
  public.my_reciprocal_passes(),
  public.cancel_reciprocal_pass(uuid),
  public.decide_reciprocal_pass(uuid, boolean),
  public.set_reciprocal_home_approval(uuid, text),
  public.propose_reciprocal_agreement(uuid),
  public.respond_reciprocal_agreement(uuid, boolean),
  public.set_reciprocal_agreement_status(uuid, text),
  public.upsert_reciprocal_terms(uuid, jsonb),
  public.preview_reciprocal_pass(text),
  public.check_in_reciprocal(uuid),
  public.reciprocal_report(date, date),
  public.upsert_reciprocal_offplatform_partner(uuid, text, text, text),
  public.delete_reciprocal_offplatform_partner(uuid),
  public.reciprocal_km_between(numeric, numeric, numeric, numeric),
  public.reciprocal_today(),
  -- The select policies call it as the signed-in user; it only returns the
  -- caller's own club.
  public.reciprocal_admin_club()
  to authenticated;
revoke execute on function public.reciprocal_admin_club() from public, anon;

-- ── Daily job ───────────────────────────────────────────────────────────────
-- 00:15 Nairobi (21:15 UTC). Same pattern as the portals' tee-time reminders
-- cron; skipped where pg_cron isn't installed (local test databases).

do $cron$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron with schema extensions;
    perform cron.unschedule('reciprocal-expire-passes')
      where exists (select 1 from cron.job where jobname = 'reciprocal-expire-passes');
    perform cron.schedule('reciprocal-expire-passes', '15 21 * * *',
      'select public.expire_reciprocal_passes()');
  else
    raise notice 'pg_cron not available: reciprocal-expire-passes not scheduled';
  end if;
end
$cron$;

commit;
