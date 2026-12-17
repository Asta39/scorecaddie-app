#!/usr/bin/env bash
# Runs the reciprocal play SQL test on a throwaway local Postgres cluster.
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
echo "postgres log: $log"
