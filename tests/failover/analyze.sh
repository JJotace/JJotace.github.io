#!/usr/bin/env bash
# Evaluates a failover probe run: downtime and lost confirmed writes.
# Usage: analyze.sh <probe log file> [service]
set -euo pipefail
LOG=$1
URI=$(kubectl get secret pg-shop-app -o jsonpath='{.data.uri}' | base64 -d)

echo "Attempts:  $(wc -l < "$LOG")"
echo "ok:        $(grep -c ' ok$' "$LOG" || true)"
echo "fail:      $(grep -c ' fail' "$LOG" || true)"

# Outages: each run of failed writes, from the last ok before it to the first ok after it.
# Downtime is the longest outage.
awk '
  function sec(t) { split(t, a, ":"); return a[1]*3600 + a[2]*60 + a[3] }
  $3 == "ok" {
    if (in_out && last_ok == "") { print "Failed writes before the first ok (probe start), ignored"; in_out = 0 }
    if (in_out) {
      d = sec($1) - sec(last_ok); n++
      printf "Outage %d:  %s -> %s, %d failed attempts, %.1f s\n", n, last_ok, $1, fails, d
      if (d > max) max = d
      in_out = 0
    }
    last_ok = $1
  }
  $3 == "fail" { if (!in_out) { in_out = 1; fails = 0 } fails++ }
  END {
    if (in_out) print "Outage not over at the end of the log (since " last_ok ")"
    if (n == 0 && !in_out) print "Downtime:  no failed writes"
    else if (n > 0) printf "Downtime:  %.1f s (longest outage)\n", max
  }' "$LOG"

# The service probe (T9) writes nothing, so there is nothing to compare.
[ "${2:-}" = "service" ] && exit 0

# Lost writes: confirmed in the log but missing in the table
grep ' ok$' "$LOG" | awk '{print $2}' | sort > /tmp/probe_confirmed
PRIMARY=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
kubectl exec "$PRIMARY" -c postgres -- psql "$URI" -tAc "SELECT seq FROM failover_probe" | sort > /tmp/probe_stored
echo "Lost confirmed writes: $(comm -23 /tmp/probe_confirmed /tmp/probe_stored | wc -l)"

# Failed writes that are in the table anyway: committed, but the client got no confirmation
grep ' fail' "$LOG" | awk '{print $2}' | sort > /tmp/probe_failed
echo "Failed writes stored anyway: $(comm -12 /tmp/probe_failed /tmp/probe_stored | wc -l)"
