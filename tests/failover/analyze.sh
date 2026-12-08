#!/usr/bin/env bash
# Evaluates a failover probe run: downtime and lost confirmed writes.
# Usage: analyze.sh <probe log file>
set -euo pipefail
LOG=$1
URI=$(kubectl get secret pg-shop-app -o jsonpath='{.data.uri}' | base64 -d)

echo "Attempts:  $(wc -l < "$LOG")"
echo "ok:        $(grep -c ' ok$' "$LOG" || true)"
echo "fail:      $(grep -c ' fail' "$LOG" || true)"

# Downtime: last ok before the first fail -> first ok after the last fail
awk '
  function sec(t) { split(t, a, ":"); return a[1]*3600 + a[2]*60 + a[3] }
  $3 == "ok"   { if (failed && !back) { back = $1 } if (!failed) { last_ok = $1 } }
  $3 == "fail" { if (!failed) { failed = 1; first_fail = $1 } back = "" }
  END {
    if (!failed) { print "Downtime:  no failed writes"; exit }
    print "Last ok:   " last_ok
    print "First fail:" first_fail
    print "Back ok:   " back
    if (back != "") printf "Downtime:  %.1f s\n", sec(back) - sec(last_ok)
  }' "$LOG"

# Lost writes: confirmed in the log but missing in the table
grep ' ok$' "$LOG" | awk '{print $2}' | sort > /tmp/probe_confirmed
PRIMARY=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
kubectl exec "$PRIMARY" -c postgres -- psql "$URI" -tAc "SELECT seq FROM failover_probe" | sort > /tmp/probe_stored
echo "Lost confirmed writes: $(comm -23 /tmp/probe_confirmed /tmp/probe_stored | wc -l)"
