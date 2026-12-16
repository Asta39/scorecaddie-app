-- ============================================================================
-- Reactions on club posts
--
-- Members react to their club's posts with a small set of emojis, one of
-- each per person (Slack-style). Everyone who can read the post (the club's
-- active members and its admins) sees every reaction on it; each person adds
-- or takes back only their own.
--
-- Safe to re-run.
-- ============================================================================

create table if not exists public.club_post_reactions (
  post_id    uuid        not null references public.club_posts(id) on delete cascade,
  user_id    text        not null default (auth.uid())::text references public."User"(id) on delete cascade,
  emoji      text        not null check (emoji in ('👍', '👏', '❤️', '😂', '🎉', '⛳')),
  created_at timestamptz not null default now(),
  primary key (post_id, user_id, emoji)
);

create index if not exists club_post_reactions_post_idx on public.club_post_reactions (post_id);

alter table public.club_post_reactions enable row level security;

-- True when the caller can read this post: an active member of its club or
-- one of the club's admins. Security definer so the check doesn't depend on
-- the caller's own read rights on club_posts and memberships.
create or replace function public.can_see_club_post(p_post uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from club_posts p
    where p.id = p_post
      and (
        exists (
          select 1 from player_club_memberships m
          where m.club_id = p.club_id
            and m.player_id = (select auth.uid())::text
            and m.status = 'active'
        )
        or exists (
          select 1 from club_admins ca
          where ca.club_id = p.club_id
            and ca.user_id = (select auth.uid())
        )
      )
  );
$$;

revoke execute on function public.can_see_club_post(uuid) from public, anon;
grant execute on function public.can_see_club_post(uuid) to authenticated;

drop policy if exists club_post_reactions_view on public.club_post_reactions;
create policy club_post_reactions_view on public.club_post_reactions
  for select to authenticated
  using (public.can_see_club_post(post_id));

drop policy if exists club_post_reactions_insert on public.club_post_reactions;
create policy club_post_reactions_insert on public.club_post_reactions
  for insert to authenticated
  with check (user_id = (select auth.uid())::text and public.can_see_club_post(post_id));

drop policy if exists club_post_reactions_delete on public.club_post_reactions;
create policy club_post_reactions_delete on public.club_post_reactions
  for delete to authenticated
  using (user_id = (select auth.uid())::text);

revoke all on public.club_post_reactions from anon;
