#!/usr/bin/env bash
# Capture app screens for the website from the demo build on the iOS Simulator.
# Usage: tool/site_shots/capture.sh <player|coach> <simulator-udid> [name ...]
# Opens each manifest route as a scorecaddie:// link and saves a full-resolution
# screenshot to design/screenshots/2026-12/<role>-<name>.png. Entries without a
# route are skipped (navigate by hand, then: capture.sh <role> <udid> --here <name>).
# iOS asks "Open in Score Caddie?" for every link opened this way: tap Open
# before the screenshot is taken (or use --open <name>, tap Open, then --here <name>).
# Never uninstalls the app: that signs the demo account out.
set -euo pipefail
cd "$(dirname "$0")/../.."
role=$1; udid=$2; shift 2
out=design/screenshots/2026-12; mkdir -p "$out"
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState discharging --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiMode active --wifiBars 3 --dataNetwork wifi

if [ "${1:-}" = "--open" ]; then
  route=$(python3 -c "import json,sys;print(next(s['route'] for s in json.load(open('tool/site_shots/shots.json')) if s['role']==sys.argv[1] and s['name']==sys.argv[2]))" "$role" "$2")
  xcrun simctl openurl "$udid" "scorecaddie:///${route#/}"; echo "opened $route"; exit 0
fi

if [ "${1:-}" = "--here" ]; then
  xcrun simctl io "$udid" screenshot --type=png "$out/$role-$2.png" >/dev/null
  echo "$role-$2"; exit 0
fi

python3 - "$role" "$@" <<'PY' | while IFS=$'\t' read -r name route; do
import json, sys
role, only = sys.argv[1], set(sys.argv[2:])
for s in json.load(open('tool/site_shots/shots.json')):
    if s['role'] == role and s.get('route') and (not only or s['name'] in only):
        print(f"{s['name']}\t{s['route']}")
PY
  xcrun simctl openurl "$udid" "scorecaddie:///${route#/}"
  sleep 6
  xcrun simctl io "$udid" screenshot --type=png "$out/$role-$name.png" >/dev/null
  echo "$role-$name"
done
