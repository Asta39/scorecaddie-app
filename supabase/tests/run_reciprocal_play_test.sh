#!/usr/bin/env bash
# Runs the reciprocal play SQL tests, and the check of
# supabase/migrations/20261218235900_club_id_reference_clubs.sql, on a throwaway local Postgres.
# Never touches the linked Supabase project. Needs Homebrew postgresql@17.
#   supabase/tests/run_reciprocal_play_test.sh [work-dir]
set -euo pipefail
export LC_ALL="${LC_ALL:-en_US.UTF-8}" LANG="${LANG:-en_US.UTF-8}"

here="$(cd "$(dirname "$0")" && pwd)"
migrations="$here/../migrations"
work="${1:-$(mktemp -d)}"
port=54329
bin="$(brew --prefix postgresql@17)/bin"
data="$work/pgdata"
log="$work/postgres.log"

"$bin/initdb" -D "$data" -U postgres --auth=trust >/dev/null
"$bin/pg_ctl" -D "$data" -o "-p $port -k $work -c listen_addresses=''" -l "$log" -w start >/dev/null
trap '"$bin/pg_ctl" -D "$data" -m fast -w stop >/dev/null' EXIT

psql() { "$bin/psql" -h "$work" -p "$port" -U postgres -X -v ON_ERROR_STOP=1 "$@"; }
# Pass 1: club_id columns as the repo creates them (text).
psql -q -c 'create database reciprocal_test' postgres
db=(-d reciprocal_test)

export PGOPTIONS="-c client_min_messages=warning"
psql "${db[@]}" -q -f "$here/reciprocal_play_stubs.sql"
psql "${db[@]}" -q -f "$migrations/20261219000000_reciprocal_play.sql"
# Apply twice: the migration must be safe to re-run.
psql "${db[@]}" -q -f "$migrations/20261219000000_reciprocal_play.sql"
export PGOPTIONS="-c client_min_messages=notice"
psql "${db[@]}" -f "$here/reciprocal_play_test.sql" 2>&1 | sed -E "s/^psql:[^ ]+ NOTICE:  //"; test "${PIPESTATUS[0]}" -eq 0
(cd "$here/../.." && psql "${db[@]}" -f "$here/memberships_reference_clubs_test.sql" 2>&1 | sed -E "s/^psql:[^ ]+ NOTICE:  //"; test "${PIPESTATUS[0]}" -eq 0)
(cd "$here/../.." && psql "${db[@]}" -v uuid_tables=false -f "$here/club_id_reference_clubs_test.sql" 2>&1 | sed -E "s/^psql:[^ ]+ NOTICE:  //"; test "${PIPESTATUS[0]}" -eq 0)

# Pass 2: production's layout, as read on 2026-12-18. Memberships,
# competitions and club posts are uuid referencing clubs; admin_notifications
# is text referencing "Course". The club_id draft goes in first, as it must
# there, then reciprocal play.
echo "--- again with production's layout"
psql -q -c 'create database reciprocal_test_uuid' postgres
db=(-d reciprocal_test_uuid)
export PGOPTIONS="-c client_min_messages=warning"
psql "${db[@]}" -q -f "$here/reciprocal_play_stubs.sql"
psql "${db[@]}" -q -c 'alter table public.player_club_memberships alter column club_id type uuid using club_id::uuid;
                       alter table public.player_club_memberships add foreign key (club_id) references public.clubs(id) on delete cascade;
                       alter table public.admin_notifications add foreign key (club_id) references public."Course"(id) on delete cascade;'
psql "${db[@]}" -q -f "$migrations/20261218235900_club_id_reference_clubs.sql"
psql "${db[@]}" -q -f "$migrations/20261219000000_reciprocal_play.sql"
psql "${db[@]}" -q -f "$migrations/20261219000100_memberships_reference_clubs.sql"
export PGOPTIONS="-c client_min_messages=notice"
psql "${db[@]}" -f "$here/reciprocal_play_test.sql" 2>&1 | sed -E "s/^psql:[^ ]+ NOTICE:  //"; test "${PIPESTATUS[0]}" -eq 0
(cd "$here/../.." && psql "${db[@]}" -v uuid_tables=true -f "$here/club_id_reference_clubs_test.sql" 2>&1 | sed -E "s/^psql:[^ ]+ NOTICE:  //"; test "${PIPESTATUS[0]}" -eq 0)
# The production check must run as it is, in a read-only session.
psql "${db[@]}" -q -c "create schema supabase_migrations;
  create table supabase_migrations.schema_migrations (version text primary key, name text);
  insert into supabase_migrations.schema_migrations values ('20260921153418', 'security_hardening');"
PGOPTIONS="-c default_transaction_read_only=on" psql "${db[@]}" -q -f "$here/../checks/club_id_forms.sql" > "$work/club_id_forms.out"
grep -q 'values *| admin_notifications' "$work/club_id_forms.out" && grep -q '20260921153418' "$work/club_id_forms.out"
echo "club_id_forms check: ran read-only ($work/club_id_forms.out)"
psql "${db[@]}" -q -t -c "select 'production layout: memberships still reference clubs: ' || exists (select 1 from pg_constraint where conrelid = 'public.player_club_memberships'::regclass and contype = 'f' and confrelid = 'public.clubs'::regclass)"
echo "postgres log: $log"
