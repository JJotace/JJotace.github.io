#!/usr/bin/env bash
# T5: delete the primary pod during continuous writes.
# Usage: t5_delete_primary.sh <run name, e.g. t5-async>
RUN=${1:-t5}
OUT=results/$RUN.log
cd "$(dirname "$0")"
URI=$(kubectl get secret pg-shop-app -o jsonpath='{.data.uri}' | base64 -d)
ts() { date +%T.%3N; }
echo "== Wait for cluster DNS and 3 ready instances"
kubectl -n kube-system rollout status deployment/coredns --timeout=120s
for i in $(seq 1 60); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
echo "== Before"
kubectl get cluster pg-shop
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
OLD=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
echo "synchronous: $(kubectl get cluster pg-shop -o jsonpath='{.spec.postgresql.synchronous}')"
kubectl exec "$OLD" -c postgres -- psql -d smart_db -tAc "SELECT application_name, sync_state FROM pg_stat_replication"
echo "== Start probe"
# A deleted probe pod can keep writing for up to 30 s, so remove it before emptying the table.
kubectl delete pod failover-probe --ignore-not-found --wait=true >/dev/null
kubectl exec "$OLD" -c postgres -- psql "$URI" -qc "TRUNCATE failover_probe" || { echo "TRUNCATE failed, stop"; exit 1; }
ROWS=$(kubectl exec "$OLD" -c postgres -- psql "$URI" -tAc "SELECT count(*) FROM failover_probe")
[ "$ROWS" = "0" ] || { echo "table not empty ($ROWS rows), stop"; exit 1; }
echo "probe table empty"
kubectl apply -f probe.yaml
kubectl wait --for=condition=Ready pod/failover-probe --timeout=180s
sleep 10
echo "== $(ts) delete primary $OLD"
kubectl delete pod "$OLD" --wait=false
NEW=$OLD
while [ "$NEW" = "$OLD" ] || [ -z "$NEW" ]; do
  sleep 0.2
  NEW=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
done
echo "== $(ts) operator reports new primary $NEW"
sleep 30
kubectl logs failover-probe > "$OUT"
kubectl delete pod failover-probe --wait=false
echo "== Failed writes in the log"
grep ' fail' "$OUT" | head -3; echo "..."; grep ' fail' "$OUT" | tail -2
echo "== Analysis"
bash analyze.sh "$OUT"
echo "== Wait until 3 instances are ready again"
for i in $(seq 1 60); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
echo "$(ts)"
kubectl get cluster pg-shop
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
