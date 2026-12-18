-- Reciprocal play: walk every path of 20261219000000_reciprocal_play.sql on a
-- throwaway local Postgres (see run_reciprocal_play_test.sh). Never run this
-- against a real project: it creates and deletes rows freely.
--
-- "Today" is pinned with the test.today setting so weekday and cap checks
-- don't depend on when the test runs. 2026-12-18 is a Friday.

\set ON_ERROR_STOP on
\set QUIET on
set client_min_messages = notice;

-- ── Test helpers ────────────────────────────────────────────────────────────

create or replace function public.reciprocal_today() returns date language sql stable
set search_path = public as $$
  select coalesce(nullif(current_setting('test.today', true), '')::date,
                  (now() at time zone 'Africa/Nairobi')::date);
$$;

create table public.t_people (name text primary key, id uuid not null);
grant select on public.t_people to authenticated;

create function public.t_id(p_name text) returns uuid language sql stable as $$
  select id from public.t_people where name = p_name;
$$;
create function public.t_club(p_name text) returns uuid language sql stable as $$
  select id from public.clubs where name = p_name;
$$;
create function public.t_as(p_name text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', coalesce(public.t_id(p_name)::text, ''), false);
$$;
create function public.t_ok(p_cond boolean, p_label text) returns void language plpgsql as $$
begin
  if p_cond is distinct from true then
    raise exception 'FAIL: %', p_label;
  end if;
  raise notice 'ok  %', p_label;
end;
$$;
-- Runs a statement and returns its error message, or null if it succeeded.
create function public.t_err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return null;
exception when others then
  return sqlerrm;
end;
$$;
grant execute on function public.t_id(text), public.t_club(text), public.t_as(text),
  public.t_ok(boolean, text), public.t_err(text) to authenticated;

-- ── Seed ────────────────────────────────────────────────────────────────────

insert into public."Course" (id, name, location, latitude, longitude) values
  ('karen-cc', 'Karen Country Club', 'Nairobi', -1.3533, 36.7117),
  ('sigona-gc', 'Sigona Golf Club', 'Kikuyu', -1.2333, 36.6500),
  ('muthaiga-gc', 'Muthaiga Golf Club', 'Nairobi', -1.2483, 36.8333),
  ('limuru-cc', 'Limuru Country Club', 'Limuru', -1.1167, 36.6333),
  ('nyali-gc', 'Nyali Golf & Country Club', 'Mombasa', -4.0333, 39.7167);

insert into public.clubs (id, name, location, course_id) values
  ('00000000-0000-0000-0000-0000000000c1', 'Karen Country Club', 'Nairobi', 'karen-cc'),
  ('00000000-0000-0000-0000-0000000000c2', 'Sigona Golf Club', 'Kikuyu', 'sigona-gc'),
  ('00000000-0000-0000-0000-0000000000c3', 'Muthaiga Golf Club', 'Nairobi', 'muthaiga-gc'),
  ('00000000-0000-0000-0000-0000000000c4', 'Limuru Country Club', 'Limuru', 'limuru-cc'),
  ('00000000-0000-0000-0000-0000000000c5', 'Nyali Golf & Country Club', 'Mombasa', 'nyali-gc');

insert into public.t_people values
  ('wanjiru',  '00000000-0000-0000-0000-0000000000a1'),  -- Karen, full, good standing
  ('otieno',   '00000000-0000-0000-0000-0000000000a2'),  -- Karen, social member
  ('kamau',    '00000000-0000-0000-0000-0000000000a3'),  -- Karen, renewal lapsed
  ('nobody',   '00000000-0000-0000-0000-0000000000a4'),  -- no membership
  ('achieng',  '00000000-0000-0000-0000-0000000000a5'),  -- Nyali only
  ('mwangi',   '00000000-0000-0000-0000-0000000000a6'),  -- Sigona, full
  ('karen_admin',    '00000000-0000-0000-0000-0000000000b1'),
  ('sigona_admin',   '00000000-0000-0000-0000-0000000000b2'),
  ('muthaiga_admin', '00000000-0000-0000-0000-0000000000b3'),
  ('limuru_admin',   '00000000-0000-0000-0000-0000000000b4');

insert into auth.users (id) select id from public.t_people;
insert into public."User" (id, name, "handicapIndex")
  select id::text, initcap(name), case name when 'wanjiru' then 12.4 when 'mwangi' then 8.1 end from public.t_people;

insert into public.player_club_memberships (player_id, club_id, membership_type, is_home_club, status, renewal_date) values
  (t_id('wanjiru')::text, t_club('Karen Country Club'), 'full', true, 'active', '2027-03-31'),
  (t_id('otieno')::text,  t_club('Karen Country Club'), 'social', true, 'active', null),
  (t_id('kamau')::text,   t_club('Karen Country Club'), 'full', true, 'active', '2026-11-30'),
  (t_id('achieng')::text, t_club('Nyali Golf & Country Club'), 'full', true, 'active', null),
  (t_id('mwangi')::text,  t_club('Sigona Golf Club'), 'full', true, 'active', null);

insert into public.club_admins (user_id, club_id) values
  (t_id('karen_admin'), t_club('Karen Country Club')),
  (t_id('sigona_admin'), t_club('Sigona Golf Club')),
  (t_id('muthaiga_admin'), t_club('Muthaiga Golf Club')),
  (t_id('limuru_admin'), t_club('Limuru Country Club'));

insert into public.casual_tee_time_bookings (id, course_id, player_id, booking_date, tee_time) values
  ('00000000-0000-0000-0000-0000000000d1', 'muthaiga-gc', t_id('wanjiru')::text, '2026-12-21', '07:30'),
  ('00000000-0000-0000-0000-0000000000d2', 'karen-cc',    t_id('wanjiru')::text, '2026-12-22', '08:00'),
  ('00000000-0000-0000-0000-0000000000d3', 'sigona-gc',   t_id('wanjiru')::text, '2026-12-18', '09:10');

set test.today = '2026-12-18';
set role authenticated;

-- ── Agreements (portal) ─────────────────────────────────────────────────────

do $$
declare a public.reciprocal_agreements; t public.reciprocal_terms; e text;
begin
  -- Sigona proposes to Karen; Karen accepts.
  perform t_as('sigona_admin');
  a := propose_reciprocal_agreement(t_club('Karen Country Club'));
  perform t_ok(a.status = 'proposed', 'propose: Sigona → Karen is proposed');
  perform t_ok(a.distance_km between 10 and 20, 'propose: distance from Course coordinates (' || a.distance_km || ' km)');
  perform t_ok((select count(*) from reciprocal_terms where agreement_id = a.id) = 2, 'propose: default terms for both directions');
  perform t_ok(exists (select 1 from admin_notifications where club_id::text = t_club('Karen Country Club')::text
                       and title = 'Reciprocal agreement proposed'), 'propose: Karen admins notified');
  perform t_ok(t_err(format('select propose_reciprocal_agreement(%L)', t_club('Karen Country Club'))) = 'agreement_exists',
               'propose: a second proposal for the pair is refused');
  perform t_ok(t_err(format('select respond_reciprocal_agreement(%L, true)', a.id)) = 'not_allowed',
               'respond: the proposing club cannot accept its own proposal');

  perform t_as('karen_admin');
  a := respond_reciprocal_agreement(a.id, true);
  perform t_ok(a.status = 'active' and a.starts_on = '2026-12-18', 'respond: Karen accepts, active from today');

  -- Sigona sets its terms for Karen visitors.
  perform t_as('sigona_admin');
  t := upsert_reciprocal_terms(a.id, '{"fee_kes_18":1500,"fee_kes_9":900,"visits_per_period":2,"period":"month",
        "eligible_types":["full"],"blocked_weekdays":[3],"certificate_required":"weekends","advance_days":14,
        "home_approval":"manual"}');
  perform t_ok(t.host_club_id = t_club('Sigona Golf Club') and t.fee_kes_18 = 1500 and t.blocked_weekdays = '{3}',
               'terms: Sigona sets the rate for Karen visitors');
  perform t_ok(t.home_approval = 'auto', 'terms: the host cannot set home_approval');
  perform t_ok(t_err(format('select set_reciprocal_home_approval(%L, %L)', t.id, 'manual')) = 'not_allowed',
               'home approval: the host club cannot set it');

  -- Karen sets its own terms for Sigona visitors.
  perform t_as('karen_admin');
  t := upsert_reciprocal_terms(a.id, '{"fee_kes_18":2000}');
  perform t_ok(t.host_club_id = t_club('Karen Country Club') and t.fee_kes_18 = 2000, 'terms: Karen sets its rate');

  -- Muthaiga ↔ Karen: manual approval by Karen, no 9-hole rate.
  perform t_as('muthaiga_admin');
  a := propose_reciprocal_agreement(t_club('Karen Country Club'));
  t := upsert_reciprocal_terms(a.id, '{"fee_kes_18":2500,"visits_per_period":2}');
  perform t_as('karen_admin');
  perform respond_reciprocal_agreement(a.id, true);
  t := set_reciprocal_home_approval(t.id, 'manual');
  perform t_ok(t.home_approval = 'manual', 'home approval: Karen sets Muthaiga passes to manual');
  perform t_ok(t_err(format('select set_reciprocal_home_approval(%L, %L)', t.id, 'sometimes')) = 'invalid_mode',
               'home approval: unknown mode refused');

  -- Limuru proposes and waits.
  perform t_as('limuru_admin');
  a := propose_reciprocal_agreement(t_club('Karen Country Club'));
  perform t_ok(a.status = 'proposed', 'propose: Limuru → Karen waits for Karen');

  -- Off-platform partner.
  perform t_as('karen_admin');
  perform upsert_reciprocal_offplatform_partner(null, 'Arusha Gymkhana', 'Arusha, Tanzania', 'Show your member card');
  perform t_ok(t_err('select upsert_reciprocal_offplatform_partner(null, '' '')') = 'name_required',
               'off-platform: a name is required');

  perform t_as('wanjiru');
  perform t_ok(t_err(format('select propose_reciprocal_agreement(%L)', t_club('Nyali Golf & Country Club'))) = 'not_allowed',
               'propose: a player is not a club admin');
end $$;

-- ── Partners and eligibility (app) ──────────────────────────────────────────

do $$
declare p jsonb; e jsonb;
begin
  perform t_as('wanjiru');
  p := reciprocal_partners();
  perform t_ok(jsonb_array_length(p) = 3, 'partners: Sigona, Muthaiga and Arusha (Limuru is only proposed)');
  perform t_ok(exists (select 1 from jsonb_array_elements(p) x
                       where x->>'name' = 'Sigona Golf Club' and (x->'terms_as_visitor'->>'fee_kes_18')::int = 1500
                         and x->>'course_id' = 'sigona-gc'),
               'partners: Sigona with its rate for Karen members');
  perform t_ok(exists (select 1 from jsonb_array_elements(p) x
                       where x->>'name' = 'Arusha Gymkhana' and (x->>'on_platform')::boolean = false),
               'partners: Arusha listed as off-platform');
  perform t_ok(jsonb_array_length(reciprocal_partners(t_club('Sigona Golf Club'))) = 1,
               'partners: another club''s partners by id');

  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-21', 18);
  perform t_ok((e->>'eligible')::boolean and (e->>'fee_kes')::int = 1500 and (e->>'visits_used')::int = 0
               and (e->>'visits_cap')::int = 2 and e->>'home_club_name' = 'Karen Country Club'
               and e->>'certificate_required' = 'weekends',
               'eligibility: Sigona on Monday, KSh 1,500, 0 of 2 used');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-21', 9);
  perform t_ok((e->>'eligible')::boolean and (e->>'fee_kes')::int = 900, 'eligibility: 9 holes at KSh 900');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-23', 18);
  perform t_ok(e->>'reason' = 'blocked_day' and (e->>'fee_kes')::int = 1500, 'eligibility: Wednesday is blocked_day, rate still shown');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2027-01-05', 18);
  perform t_ok(e->>'reason' = 'too_far_ahead', 'eligibility: 18 days out is too_far_ahead');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-17', 18);
  perform t_ok(e->>'reason' = 'past_date', 'eligibility: yesterday is past_date');
  e := reciprocal_eligibility(t_club('Muthaiga Golf Club'), '2026-12-21', 9);
  perform t_ok(e->>'reason' = 'holes_not_offered', 'eligibility: Muthaiga has no 9-hole rate');
  e := reciprocal_eligibility(t_club('Limuru Country Club'), '2026-12-21', 18);
  perform t_ok(e->>'reason' = 'no_agreement', 'eligibility: Limuru is only proposed → no_agreement');

  perform t_as('otieno');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-21', 18);
  perform t_ok(e->>'reason' = 'type_not_eligible', 'eligibility: social member → type_not_eligible');
  perform t_as('kamau');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-21', 18);
  perform t_ok(e->>'reason' = 'not_good_standing', 'eligibility: lapsed renewal → not_good_standing');
  perform t_as('nobody');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-21', 18);
  perform t_ok(e->>'reason' = 'not_member', 'eligibility: no membership → not_member');
  perform t_ok(reciprocal_partners() = '[]'::jsonb, 'partners: no home club → empty list');
  perform t_as('achieng');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-21', 18);
  perform t_ok(e->>'reason' = 'no_agreement', 'eligibility: Nyali member at Sigona → no_agreement');
end $$;

-- ── Pass requests ───────────────────────────────────────────────────────────

do $$
declare p public.reciprocal_passes; e jsonb; b record;
begin
  perform t_as('wanjiru');

  -- Auto approval, with a booking.
  p := request_reciprocal_pass(t_club('Sigona Golf Club'), '2026-12-18', 18, '00000000-0000-0000-0000-0000000000d3');
  perform t_ok(p.status = 'approved' and p.fee_kes = 1500 and p.decided_at is not null,
               'request: Sigona is auto-approved at KSh 1,500');
  perform t_ok(length(p.token) >= 32 and p.code ~ '^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$',
               'request: token and six-character code (' || p.code || ')');
  perform t_ok(p.handicap_index = 12.4 and p.handicap_as_of is not null, 'request: handicap index snapshotted');
  select * into b from casual_tee_time_bookings where id = '00000000-0000-0000-0000-0000000000d3';
  perform t_ok(b.rate_type = 'reciprocal' and b.fee_kes = 1500 and b.pass_id = p.id, 'request: booking gets the reciprocal rate and pass');
  perform t_ok(t_err(format('select request_reciprocal_pass(%L, %L, 18, %L)', t_club('Sigona Golf Club'), '2026-12-18',
                            '00000000-0000-0000-0000-0000000000d3')) = 'booking_has_pass',
               'request: a booking holds one pass');

  -- Second pass this month, without a booking; then the cap.
  p := request_reciprocal_pass(t_club('Sigona Golf Club'), '2026-12-21', 9);
  perform t_ok(p.status = 'approved' and p.fee_kes = 900, 'request: second Sigona pass, 9 holes');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-22', 18);
  perform t_ok(e->>'reason' = 'cap_reached' and (e->>'visits_used')::int = 2, 'eligibility: 2 of 2 used → cap_reached');
  perform t_ok(t_err(format('select request_reciprocal_pass(%L, %L)', t_club('Sigona Golf Club'), '2026-12-22')) = 'cap_reached',
               'request: refused with the reason code');
  perform t_ok(t_err(format('select request_reciprocal_pass(%L, %L)', t_club('Sigona Golf Club'), '2026-12-23')) = 'cap_reached',
               'request: cap is checked before the weekday');

  -- Booking checks.
  perform t_ok(t_err(format('select request_reciprocal_pass(%L, %L, 18, %L)', t_club('Muthaiga Golf Club'), '2026-12-22',
                            '00000000-0000-0000-0000-0000000000d2')) = 'booking_mismatch',
               'request: booking at another course is refused');

  -- Manual approval.
  p := request_reciprocal_pass(t_club('Muthaiga Golf Club'), '2026-12-21', 18, '00000000-0000-0000-0000-0000000000d1');
  perform t_ok(p.status = 'requested' and p.fee_kes = 2500 and p.decided_at is null,
               'request: Muthaiga waits for Karen');
  perform t_ok((select count(*) from admin_notifications
                where club_id::text = t_club('Karen Country Club')::text and title = 'Reciprocal pass request') = 1,
               'request: Karen admins notified');
  p := request_reciprocal_pass(t_club('Muthaiga Golf Club'), '2026-12-22', 18);
  perform t_ok(p.status = 'requested', 'request: second Muthaiga request');

  -- Cancelling frees a visit: Wanjiru cancels Monday's Sigona pass and books the Tuesday instead.
  p := (select x from reciprocal_passes x where x.play_date = '2026-12-21' and x.host_club_id = t_club('Sigona Golf Club'));
  p := cancel_reciprocal_pass(p.id);
  perform t_ok(p.status = 'revoked', 'cancel: the player cancels their own pass');
  perform t_ok(t_err(format('select cancel_reciprocal_pass(%L)', p.id)) = 'not_cancellable', 'cancel: only once');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-22', 18);
  perform t_ok((e->>'eligible')::boolean and (e->>'visits_used')::int = 1, 'cancel: the visit is free again');
  p := request_reciprocal_pass(t_club('Sigona Golf Club'), '2026-12-21', 9);
  perform t_ok(p.status = 'approved', 'cancel: Monday rebooked');
  perform t_as('mwangi');
  perform t_ok(t_err(format('select cancel_reciprocal_pass(%L)', p.id)) = 'not_allowed', 'cancel: not someone else''s pass');
  perform t_as('wanjiru');

  perform t_ok(jsonb_array_length(my_reciprocal_passes()) = 5, 'my passes: five passes, one cancelled');
  perform t_ok((my_reciprocal_passes()->0->>'qr_payload') like 'scorecaddie://pass/%'
               and my_reciprocal_passes()->0->>'host_club_name' is not null, 'my passes: QR payload and host name');

  perform t_as('nobody');
  perform t_ok(t_err(format('select request_reciprocal_pass(%L, %L)', t_club('Sigona Golf Club'), '2026-12-21')) = 'not_member',
               'request: non-member refused');
  perform t_ok(jsonb_array_length(my_reciprocal_passes()) = 0, 'my passes: another player sees none');
  perform t_ok(t_err(format('select request_reciprocal_pass(%L, %L, 18, %L)', t_club('Sigona Golf Club'), '2026-12-21',
                            '00000000-0000-0000-0000-0000000000d1')) = 'not_member',
               'request: eligibility runs before the booking check');
end $$;

-- ── Decide (home club) ──────────────────────────────────────────────────────

do $$
declare p1 uuid; p2 uuid; p public.reciprocal_passes; v jsonb;
begin
  perform t_as('karen_admin');
  select id into p1 from reciprocal_passes where play_date = '2026-12-21' and fee_kes = 2500;
  select id into p2 from reciprocal_passes where play_date = '2026-12-22' and fee_kes = 2500;

  -- The host can see the request but can't decide it.
  perform t_as('muthaiga_admin');
  v := preview_reciprocal_pass((select code from reciprocal_passes where id = p2));
  perform t_ok(v->>'problem' = 'not_approved', 'preview: a requested pass is not_approved');
  perform t_ok(t_err(format('select decide_reciprocal_pass(%L, true)', p1)) = 'not_allowed', 'decide: host club cannot decide');

  perform t_as('karen_admin');
  p := decide_reciprocal_pass(p1, true);
  perform t_ok(p.status = 'approved' and p.decided_by = t_id('karen_admin')::text, 'decide: Karen approves');
  perform t_ok(exists (select 1 from "Notification" where "userId" = t_id('wanjiru')::text
                       and title = 'Reciprocal pass approved' and "dataJson"::jsonb->>'type' = 'reciprocalPass'),
               'decide: player notified');
  perform t_ok(t_err(format('select decide_reciprocal_pass(%L, false)', p1)) = 'not_requested', 'decide: only once');
  p := decide_reciprocal_pass(p2, false);
  perform t_ok(p.status = 'declined', 'decide: Karen declines the second');
end $$;

-- ── Preview and check-in (host club) ────────────────────────────────────────

do $$
declare today_pass public.reciprocal_passes; monday_pass public.reciprocal_passes; v jsonb; visit public.reciprocal_visits;
begin
  select * into today_pass from reciprocal_passes where play_date = '2026-12-18';
  select * into monday_pass from reciprocal_passes where play_date = '2026-12-21' and host_club_id = t_club('Sigona Golf Club') and status = 'approved';

  perform t_as('sigona_admin');
  v := preview_reciprocal_pass('scorecaddie://pass/' || today_pass.token);
  perform t_ok(v->>'problem' is null and v->>'player_name' = 'Wanjiru' and (v->>'good_standing')::boolean
               and v->>'home_club_name' = 'Karen Country Club' and (v->>'handicap_index')::numeric = 12.4
               and v->>'membership_type' = 'full' and (v->>'visits_cap')::int = 2,
               'preview: scanned QR shows the player, no problem');
  v := preview_reciprocal_pass(lower(today_pass.code));
  perform t_ok((v->>'pass_id')::uuid = today_pass.id, 'preview: typed code, any case');
  v := preview_reciprocal_pass(monday_pass.code);
  perform t_ok(v->>'problem' = 'wrong_date', 'preview: Monday''s pass on Friday is wrong_date');
  perform t_ok(t_err('select preview_reciprocal_pass(''ZZZZZZ'')') = 'pass_not_found', 'preview: unknown code');
  perform t_ok(t_err(format('select check_in_reciprocal(%L)', monday_pass.id)) = 'wrong_date', 'check-in: refused on the wrong day');

  perform t_as('muthaiga_admin');
  v := preview_reciprocal_pass(today_pass.code);
  perform t_ok(v->>'problem' = 'wrong_club' and v->>'pass_id' is null and v->>'player_name' is null,
               'preview: another club sees wrong_club and no player details');
  perform t_ok(t_err(format('select check_in_reciprocal(%L)', today_pass.id)) = 'not_allowed', 'check-in: another club refused');

  perform t_as('wanjiru');
  perform t_ok(t_err(format('select preview_reciprocal_pass(%L)', today_pass.code)) = 'not_allowed', 'preview: players cannot preview');

  perform t_as('sigona_admin');
  visit := check_in_reciprocal(today_pass.id);
  perform t_ok(visit.rate_kes = 1500 and visit.played_on = '2026-12-18' and visit.payment = 'at_shop',
               'check-in: visit written at KSh 1,500, paid at the shop');
  perform t_ok((select status from reciprocal_passes where id = today_pass.id) = 'used', 'check-in: pass is used');
  v := preview_reciprocal_pass(today_pass.code);
  perform t_ok(v->>'problem' = 'already_used' and (v->>'visits_used')::int = 1, 'preview: already_used, 1 visit this month');
  perform t_ok(t_err(format('select check_in_reciprocal(%L)', today_pass.id)) = 'already_used', 'check-in: not twice');

  -- Cap at the gate: Sigona lowers the cap to 1, then Monday's pass is scanned on Monday.
  perform upsert_reciprocal_terms(
    (select agreement_id from reciprocal_terms where id = today_pass.terms_id), '{"visits_per_period":1}');
  perform set_config('test.today', '2026-12-21', false);
  v := preview_reciprocal_pass(monday_pass.code);
  perform t_ok(v->>'problem' is null, 'preview: Monday''s pass on Monday is fine');
  perform t_ok(t_err(format('select check_in_reciprocal(%L)', monday_pass.id)) = 'cap_reached', 'check-in: the cap is re-checked');
  perform upsert_reciprocal_terms(
    (select agreement_id from reciprocal_terms where id = today_pass.terms_id), '{"visits_per_period":2}');

  -- Standing is re-checked at the gate.
  perform t_as('muthaiga_admin');
  update player_club_memberships set status = 'suspended' where player_id = t_id('wanjiru')::text;
  v := preview_reciprocal_pass((select code from reciprocal_passes where play_date = '2026-12-21' and fee_kes = 2500));
  perform t_ok(v->>'problem' = 'not_good_standing' and not (v->>'good_standing')::boolean,
               'preview: suspended member → not_good_standing');
  update player_club_memberships set status = 'active' where player_id = t_id('wanjiru')::text;
  visit := check_in_reciprocal((select id from reciprocal_passes where play_date = '2026-12-21' and fee_kes = 2500));
  perform t_ok(visit.rate_kes = 2500, 'check-in: Muthaiga visit');

  -- A Sigona member visits Karen, so the report has both directions.
  perform t_as('mwangi');
  perform set_config('test.today', '2026-12-18', false);
  perform t_as('karen_admin');
  perform t_ok(t_err(format('select check_in_reciprocal(%L)', today_pass.id)) = 'not_allowed', 'check-in: home club is not the host');
  perform t_as('mwangi');
  perform request_reciprocal_pass(t_club('Karen Country Club'), '2026-12-18');
  perform t_as('karen_admin');
  visit := check_in_reciprocal((select id from reciprocal_passes where player_id = t_id('mwangi')::text));
  perform t_ok(visit.rate_kes = 2000, 'check-in: Sigona member at Karen, KSh 2,000');
end $$;

-- ── RLS ─────────────────────────────────────────────────────────────────────

do $$
begin
  perform t_as('wanjiru');
  perform t_ok((select count(*) from reciprocal_passes) = 5, 'rls: a player reads only their own passes');
  perform t_ok((select count(*) from reciprocal_visits) = 2, 'rls: a player reads only their own visits');
  perform t_ok((select count(*) from reciprocal_agreements) = 2, 'rls: players read active agreements only');
  perform t_ok((select count(*) from reciprocal_terms) = 4, 'rls: players read the terms of active agreements');
  perform t_ok(t_err('insert into reciprocal_passes (token, code, player_id, home_club_id, host_club_id, play_date)
                      values (repeat(''x'', 40), ''AAAAAA'', ''me'', gen_random_uuid(), gen_random_uuid(), current_date)')
               like 'permission denied%', 'rls: no direct inserts');
  perform t_ok(t_err('update reciprocal_passes set fee_kes = 0') like 'permission denied%', 'rls: no direct updates');
  perform t_ok(t_err('delete from reciprocal_visits') like 'permission denied%', 'rls: no direct deletes');

  perform t_as('mwangi');
  perform t_ok((select count(*) from reciprocal_passes) = 1, 'rls: another player reads one pass');

  perform t_as('sigona_admin');
  perform t_ok((select count(*) from reciprocal_passes) = 4, 'rls: Sigona admin reads passes where Sigona is a party');
  perform t_as('limuru_admin');
  perform t_ok((select count(*) from reciprocal_passes) = 0, 'rls: Limuru admin reads none');
  perform t_ok((select count(*) from reciprocal_agreements) = 3, 'rls: Limuru admin reads active agreements and its own proposal');
  perform t_as('karen_admin');
  perform t_ok((select count(*) from reciprocal_passes) = 6, 'rls: Karen admin reads all six');
end $$;

reset role;
do $$
begin
  perform t_ok(not has_function_privilege('anon', 'public.reciprocal_eligibility(uuid, date, int)', 'execute'),
               'grants: anon cannot call the API');
  perform t_ok(not has_function_privilege('authenticated', 'public.expire_reciprocal_passes()', 'execute'),
               'grants: only the job runs expiry');
  perform t_ok(not has_table_privilege('anon', 'public.reciprocal_passes', 'select'), 'grants: anon cannot read passes');
end $$;
set role authenticated;

-- ── Report ──────────────────────────────────────────────────────────────────

do $$
declare r jsonb; s jsonb;
begin
  perform t_as('karen_admin');
  r := reciprocal_report('2026-12-01', '2026-12-31');
  select x into s from jsonb_array_elements(r) x where x->>'partner_name' = 'Sigona Golf Club';
  perform t_ok((s->>'visits_in')::int = 1 and (s->>'visits_out')::int = 1 and (s->>'fees_in_kes')::int = 2000
               and (s->>'balance')::int = 0, 'report: Karen ↔ Sigona one each way, balance 0');
  select x into s from jsonb_array_elements(r) x where x->>'partner_name' = 'Muthaiga Golf Club';
  perform t_ok((s->>'visits_out')::int = 1 and (s->>'balance')::int = -1, 'report: Karen sent one to Muthaiga');
  perform t_ok(jsonb_array_length(r) = 3, 'report: Sigona, Muthaiga and the proposed Limuru');
  r := reciprocal_report('2026-11-01', '2026-11-30');
  perform t_ok(not exists (select 1 from jsonb_array_elements(r) x where (x->>'visits_in')::int + (x->>'visits_out')::int > 0),
               'report: nothing in November');
  perform t_as('wanjiru');
  perform t_ok(t_err('select reciprocal_report(''2026-12-01'', ''2026-12-31'')') = 'not_allowed', 'report: admins only');
end $$;

-- ── Agreement status and expiry ─────────────────────────────────────────────

do $$
declare a public.reciprocal_agreements; e jsonb; p public.reciprocal_passes; j jsonb;
begin
  select * into a from reciprocal_agreements where club_a = least(t_club('Karen Country Club'), t_club('Sigona Golf Club'))
    and club_b = greatest(t_club('Karen Country Club'), t_club('Sigona Golf Club'));

  perform t_as('limuru_admin');
  perform t_ok(t_err(format('select set_reciprocal_agreement_status(%L, %L)', a.id, 'paused')) = 'not_allowed',
               'status: a third club cannot pause it');

  perform t_as('karen_admin');
  perform t_ok(t_err(format('select set_reciprocal_agreement_status(%L, %L)', a.id, 'active')) = 'invalid_transition',
               'status: active only from paused');
  a := set_reciprocal_agreement_status(a.id, 'paused');
  perform t_as('wanjiru');
  e := reciprocal_eligibility(t_club('Sigona Golf Club'), '2026-12-28');
  perform t_ok(e->>'reason' = 'no_agreement', 'status: paused → no_agreement');
  perform t_as('sigona_admin');
  a := set_reciprocal_agreement_status(a.id, 'active');
  perform t_ok(a.status = 'active', 'status: Sigona resumes it');

  -- Limuru: Karen declines.
  perform t_as('karen_admin');
  a := respond_reciprocal_agreement((select id from reciprocal_agreements where status = 'proposed'), false);
  perform t_ok(a.status = 'ended', 'respond: Karen declines Limuru → ended');
  perform t_as('limuru_admin');
  a := propose_reciprocal_agreement(t_club('Karen Country Club'));
  perform t_ok(a.status = 'proposed', 'propose: an ended pair can be proposed again');

  -- End Sigona: Wanjiru's Monday pass (still approved) is revoked.
  perform t_as('sigona_admin');
  a := set_reciprocal_agreement_status(
    (select id from reciprocal_agreements where club_a = least(t_club('Karen Country Club'), t_club('Sigona Golf Club'))
       and club_b = greatest(t_club('Karen Country Club'), t_club('Sigona Golf Club'))), 'ended');
  perform t_ok(a.status = 'ended' and a.ends_on = '2026-12-18', 'status: Sigona ends it today');
  select * into p from reciprocal_passes where play_date = '2026-12-21' and host_club_id = t_club('Sigona Golf Club') order by created_at desc limit 1;
  perform t_ok(p.status = 'revoked', 'status: future passes are revoked');
  perform t_ok(preview_reciprocal_pass(p.code)->>'problem' = 'revoked', 'preview: revoked');
end $$;

reset role;
do $$
declare j jsonb; p public.reciprocal_passes;
begin
  -- An approved Muthaiga pass for 22 Dec and an agreement with an end date.
  update reciprocal_passes set status = 'approved' where play_date = '2026-12-22' and fee_kes = 2500;
  update reciprocal_agreements set ends_on = '2026-12-24'
  where club_a = least(t_club('Karen Country Club'), t_club('Muthaiga Golf Club'))
    and club_b = greatest(t_club('Karen Country Club'), t_club('Muthaiga Golf Club'));
  perform set_config('test.today', '2026-12-29', false);
  j := expire_reciprocal_passes();
  perform t_ok((j->>'passes_expired')::int = 1 and (j->>'agreements_ended')::int = 1,
               'expire: past passes expired, lapsed agreement ended (' || j::text || ')');
  select * into p from reciprocal_passes where play_date = '2026-12-22' and fee_kes = 2500;
  perform t_ok(p.status = 'expired', 'expire: the pass is expired');
end $$;
set role authenticated;
do $$
begin
  perform t_as('muthaiga_admin');
  perform t_ok(preview_reciprocal_pass((select code from reciprocal_passes where play_date = '2026-12-22' and fee_kes = 2500))->>'problem'
               = 'expired', 'preview: expired');
  perform t_ok(reciprocal_km_between(-1.3533, 36.7117, -1.2333, 36.65) between 14 and 16, 'helper: Haversine Karen–Sigona ≈ 15 km');
  perform t_ok(reciprocal_km_between(null, 1, 2, 3) is null, 'helper: missing coordinates → null');
end $$;
reset role;

-- Only where admin_notifications.club_id is text, and not yet held to clubs
-- ids by the club_id draft, can it reference "Course".
select (c.data_type = 'text'
        and not exists (select 1 from pg_trigger
                        where tgrelid = 'public.admin_notifications'::regclass
                          and tgname = 'club_id_names_club')) as notices_course
from information_schema.columns c
where c.table_schema = 'public' and c.table_name = 'admin_notifications' and c.column_name = 'club_id' \gset
\if :notices_course
-- If production's admin_notifications.club_id still references "Course"(id),
-- club notices fall back to the course id, and nothing ever fails a pass.
alter table public.admin_notifications
  add constraint t_admin_notifications_course_fk foreign key (club_id) references public."Course"(id) not valid;
do $$
declare n int;
begin
  perform reciprocal_notify_club(t_club('Karen Country Club'), 'FK check', 'body', null);
  perform t_ok(exists (select 1 from admin_notifications
                       where title = 'FK check'
                         and club_id = (select course_id from clubs where id = t_club('Karen Country Club'))),
               'notify: with a Course reference, the notice uses the club''s course id');
  update clubs set course_id = null where id = t_club('Limuru Country Club');
  select count(*) into n from admin_notifications;
  perform reciprocal_notify_club(t_club('Limuru Country Club'), 'FK check 2', 'body', null);
  perform t_ok((select count(*) from admin_notifications) = n,
               'notify: a club with no course is skipped without an error');
end $$;
alter table public.admin_notifications drop constraint t_admin_notifications_course_fk;
\endif

\echo 'reciprocal_play_test: all checks passed'
