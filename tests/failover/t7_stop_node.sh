#!/usr/bin/env bash
# T7: stop the node container of the primary (sudden node loss).
# Usage: t7_stop_node.sh <run name> [stop|kill]
RUN=${1:-t7}
HOW=${2:-stop}   # stop = SIGTERM, then SIGKILL after 10 s; kill = SIGKILL at once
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
NODE=$(kubectl get pod "$OLD" -o jsonpath='{.spec.nodeName}'); echo "== $(ts) docker $HOW $NODE (primary $OLD)"
docker "$HOW" "$NODE" >/dev/null; echo "== $(ts) $NODE $HOW done"
NEW=$OLD
for i in $(seq 1 900); do [ -n "$NEW" ] && [ "$NEW" != "$OLD" ] && break
  sleep 0.2
  NEW=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
done
echo "== $(ts) operator reports primary $NEW"
sleep 30
kubectl logs failover-probe > "$OUT"
kubectl delete pod failover-probe --wait=false
echo "== Failed writes in the log"
grep ' fail' "$OUT" | head -3; echo "..."; grep ' fail' "$OUT" | tail -2
echo "== Analysis"
bash analyze.sh "$OUT"
echo "== While $NODE is down"; kubectl get nodes; kubectl get cluster pg-shop; kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
echo "== $(ts) docker start $NODE"; docker start "$NODE" >/dev/null
echo "== Wait until 3 instances are ready again"
for i in $(seq 1 120); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
echo "$(ts)"
kubectl get cluster pg-shop
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
echo "== Old primary log: rejoin / rewind"
kubectl logs "$OLD" -c postgres 2>/dev/null | grep -iE "rewind|timeline|starting|ready to accept|demot" | cut -c1-220 | tail -8
