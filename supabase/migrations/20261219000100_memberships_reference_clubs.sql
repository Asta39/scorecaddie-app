-- UNVERIFIED AGAINST PRODUCTION. Check the live schema before applying.
--
-- player_club_memberships was created referencing public."Course"(id), but in
-- practice club_id holds clubs.id (a uuid) as text, and several tables around
-- it were created outside these migrations. This repoints the foreign key to
-- public.clubs(id). Before applying, check on the live database:
--   1. the real name of the existing club_id foreign key (it may not be
--      player_club_memberships_club_id_fkey, or may already be gone);
--   2. that every club_id is a uuid naming a clubs row. Rows that hold a
--      Course id (for example 'karen-cc') are listed by the first query below
--      and make this migration fail rather than be lost;
--   3. whatever reads club_id as a Course id (the player_home_club view and
--      get_user_home_club() join "Course" on it) and update them with it.
--
-- Rows to fix first:
--   select id, player_id, club_id from public.player_club_memberships
--   where club_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
--      or not exists (select 1 from public.clubs c where c.id::text = club_id);

do $$
begin
  if exists (
    select 1 from public.player_club_memberships m
    where m.club_id::text !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or not exists (select 1 from public.clubs c where c.id::text = m.club_id::text)
  ) then
    raise exception 'player_club_memberships has club_id values that are not clubs ids; fix them first (see the header query)';
  end if;
end
$$;

-- Drop any foreign key from club_id to "Course", whatever it is called. A key
-- to clubs (if production has club_id as uuid) is left alone.
do $$
declare r record;
begin
  for r in
    select c.conname from pg_constraint c
    where c.conrelid = 'public.player_club_memberships'::regclass
      and c.contype = 'f'
      and c.confrelid = 'public."Course"'::regclass
  loop
    execute format('alter table public.player_club_memberships drop constraint %I', r.conname);
  end loop;
end
$$;

-- club_id keeps whatever type it has (text in the repo, perhaps uuid in
-- production); the uuid cast in the check makes Postgres reject non-uuid text.
alter table public.player_club_memberships
  drop constraint if exists player_club_memberships_club_id_is_uuid;
alter table public.player_club_memberships
  add constraint player_club_memberships_club_id_is_uuid
  check (club_id::uuid is not null);

-- A foreign key needs matching types, so the reference is enforced by trigger.
create or replace function public.player_club_memberships_club_exists()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if not exists (select 1 from public.clubs c where c.id = new.club_id::uuid) then
    raise exception 'player_club_memberships.club_id % is not a clubs id', new.club_id
      using errcode = '23503';
  end if;
  return new;
end;
$$;

drop trigger if exists player_club_memberships_club_exists on public.player_club_memberships;
create trigger player_club_memberships_club_exists
  before insert or update of club_id on public.player_club_memberships
  for each row execute function public.player_club_memberships_club_exists();

-- Deleting a club removes its memberships, as the old Course reference did.
create or replace function public.clubs_delete_memberships()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.player_club_memberships where club_id::text = old.id::text;
  return old;
end;
$$;

drop trigger if exists clubs_delete_memberships on public.clubs;
create trigger clubs_delete_memberships
  after delete on public.clubs
  for each row execute function public.clubs_delete_memberships();
