-- Lets the static website (GitHub Pages, no server) add an email to the launch list from the browser.
-- The public key can call this function and nothing else: launch_signups stays closed to anon and
-- authenticated (no policies, all privileges revoked), so the list can't be read back.
-- A repeat address is ignored without an error, so the reply never says whether an email is listed.
create or replace function public.join_launch_list(p_email text, p_role text default null, p_source text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if length(v_email) > 254 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid email' using errcode = '22023';
  end if;

  insert into public.launch_signups (email, role, source)
  values (
    v_email,
    case when p_role in ('golfer', 'coach', 'caddie', 'club') then p_role end,
    coalesce(left(nullif(btrim(coalesce(p_source, '')), ''), 40), 'unknown')
  )
  on conflict (lower(email)) do nothing;
end;
$$;

revoke all on function public.join_launch_list(text, text, text) from public;
grant execute on function public.join_launch_list(text, text, text) to anon, authenticated;
