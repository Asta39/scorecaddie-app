-- DRAFT. NOT A MIGRATION YET. UNVERIFIED AGAINST PRODUCTION.
--
-- Moves every club_id that the app migrations declared as "Course"(id) onto
-- clubs(id), which is what the club portal writes and what club_admins,
-- reciprocal play and the security_hardening policies compare against.
--
-- Before it becomes a migration:
--   1. Run supabase/checks/club_id_forms.sql against production.
--   2. Every "values" row must read "0 Course ids ..., 0 other". Rows that
--      hold a Course id can be repointed with the query at the end of this
--      file, once someone has looked at them.
--   3. 20261219000000_reciprocal_play.sql and
--      20261219000100_memberships_reference_clubs.sql go first.
--   4. Move this file to supabase/migrations/ with a timestamp after
--      20261219000100, and ship the app change that drops the
--      Course:club_id(...) embeds in the same release (a PostgREST embed needs
--      the foreign key this file removes).
-- See docs/club-id-reconcile.md.
--
-- Works whether a table's club_id is text (as the repo creates it) or uuid
-- (as the portal creates club_posts, and as production's policies imply for
-- competitions and club_posts):
--   text: drops the "Course" foreign key, adds a uuid check and a trigger that
--         requires a clubs row, and deletes the rows when their club is
--         deleted (the old reference cascaded).
--   uuid: drops a "Course" key if any, and adds a clubs foreign key with
--         on delete cascade if it has none.

-- ── 1. Stop on rows that are not clubs ids ──────────────────────────────────
do $$
declare
  t text;
  bad boolean;
begin
  foreach t in array array['competitions', 'club_posts', 'admin_notifications'] loop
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
-- The home club view and helper name the club from clubs, not "Course".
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

-- Competition scoring looked the holes up with club_id as the Course id.
-- Unchanged from 20260620180000 apart from the lookup after the first select.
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
