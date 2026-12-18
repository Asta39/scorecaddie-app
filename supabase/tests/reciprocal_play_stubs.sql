-- Minimal stand-ins for the Supabase schema that reciprocal play builds on,
-- for a throwaway local Postgres only. Never run against a real project.

-- Roles are cluster-wide, so a second test database finds them already made.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end
$$;

create schema auth;
create table auth.users (id uuid primary key);

-- auth.uid() reads the test's chosen user, as PostgREST's JWT claim would.
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'authenticated');
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
-- Supabase grants new public tables to the API roles by default.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
create schema extensions;

create table public."Course" (
  id text primary key,
  name text not null,
  location text,
  latitude numeric,
  longitude numeric,
  caddie_fee numeric default 1000
);

create table public.clubs (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  location text,
  logo_url text,
  course_id text references public."Course"(id),
  status text default 'active',
  created_at timestamptz default now()
);

create table public."User" (
  id text primary key,
  name text,
  role text default 'player',
  "avatarUrl" text,
  "handicapIndex" numeric
);

create table public.player_club_memberships (
  id uuid primary key default gen_random_uuid(),
  player_id text not null references public."User"(id) on delete cascade,
  club_id text not null,
  membership_type text not null default 'full',
  is_home_club boolean not null default false,
  status text not null default 'active',
  renewal_date date,
  created_at timestamptz default now(),
  unique (player_id, club_id)
);

create table public.club_admins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  club_id uuid not null references public.clubs(id) on delete cascade,
  is_active boolean default true,
  created_at timestamptz default now(),
  unique (user_id)
);

create table public.casual_tee_time_bookings (
  id uuid primary key default gen_random_uuid(),
  course_id text references public."Course"(id),
  player_id text references public."User"(id),
  booking_date date not null,
  tee_time time not null,
  status text default 'CONFIRMED',
  created_at timestamptz default now()
);

create table public.admin_notifications (
  id uuid primary key default gen_random_uuid(),
  club_id text not null,
  title text not null,
  message text not null,
  is_read boolean default false not null,
  link text,
  created_at timestamptz default now() not null
);

create table public."Notification" (
  id uuid primary key default gen_random_uuid(),
  "userId" text not null,
  title text not null,
  body text not null,
  "dataJson" text,
  "isRead" boolean default false,
  "createdAt" timestamptz default now()
);

create function public.is_super_admin() returns boolean language sql stable security definer
set search_path = public as $$
  select exists (select 1 from public."User" u where u.id = auth.uid()::text and u.role = 'super_admin');
$$;

grant select, insert, update, delete on all tables in schema public to authenticated;
grant all on all tables in schema public to service_role;
