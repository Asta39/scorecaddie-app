-- Launch-day email list for the ScoreCaddie website (scorecaddie-portals/apps/website).
-- Stores only what the site's privacy page says: email, optional role, which form, when.
create table if not exists public.launch_signups (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  role text check (role in ('golfer', 'coach', 'caddie', 'club')),
  source text,
  created_at timestamptz not null default now()
);

create unique index if not exists launch_signups_email_key on public.launch_signups (lower(email));

alter table public.launch_signups enable row level security;
-- No policies on purpose: anon and authenticated can neither read nor write.
-- Only the website's server (service role) inserts. Delete the whole list
-- within 3 months of launch (see the website's privacy page).
revoke all on public.launch_signups from anon, authenticated;
