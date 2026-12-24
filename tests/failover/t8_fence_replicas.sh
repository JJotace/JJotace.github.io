#!/usr/bin/env bash
# T8: fence both replicas, so no replica can confirm a synchronous commit.
# Usage: t8_fence_replicas.sh <run name> [seconds fenced, default 30]
RUN=${1:-t8}
HOLD=${2:-30}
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
PRIMARY=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
REPLICAS=$(kubectl get pods -l cnpg.io/cluster=pg-shop,role=replica -o jsonpath='{.items[*].metadata.name}')
echo "synchronous: $(kubectl get cluster pg-shop -o jsonpath='{.spec.postgresql.synchronous}')"
kubectl exec "$PRIMARY" -c postgres -- psql -d smart_db -tAc "SELECT application_name, sync_state FROM pg_stat_replication"
echo "== Start probe"
# A deleted probe pod can keep writing for up to 30 s, so remove it before emptying the table.
kubectl delete pod failover-probe --ignore-not-found --wait=true >/dev/null
kubectl exec "$PRIMARY" -c postgres -- psql "$URI" -qc "TRUNCATE failover_probe" || { echo "TRUNCATE failed, stop"; exit 1; }
ROWS=$(kubectl exec "$PRIMARY" -c postgres -- psql "$URI" -tAc "SELECT count(*) FROM failover_probe")
[ "$ROWS" = "0" ] || { echo "table not empty ($ROWS rows), stop"; exit 1; }
echo "probe table empty"
kubectl apply -f probe.yaml
kubectl wait --for=condition=Ready pod/failover-probe --timeout=180s
sleep 10
LIST=$(printf '"%s",' $REPLICAS); LIST="[${LIST%,}]"
echo "== $(ts) fence $LIST"
kubectl annotate cluster pg-shop "cnpg.io/fencedInstances=$LIST" --overwrite
for i in $(seq 1 $((HOLD / 10))); do
  sleep 10
  echo "== $(ts) while fenced"
  kubectl get pods -l cnpg.io/cluster=pg-shop -L role
  kubectl exec "$PRIMARY" -c postgres -- psql -d smart_db -tAc "SELECT 'replication: ' || count(*) FROM pg_stat_replication"
  kubectl exec "$PRIMARY" -c postgres -- psql -d smart_db -tAc "SELECT 'waiting for sync rep: ' || count(*) FROM pg_stat_activity WHERE wait_event = 'SyncRep'"
done
echo "== $(ts) lift fencing"
kubectl annotate cluster pg-shop cnpg.io/fencedInstances-
for i in $(seq 1 600); do tail -1 <(kubectl logs failover-probe 2>/dev/null) | grep -q ' ok$' && break; sleep 0.2; done
echo "== $(ts) probe writes ok again"
sleep 20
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
kubectl exec "$PRIMARY" -c postgres -- psql -d smart_db -tAc "SELECT application_name, sync_state FROM pg_stat_replication"
echo "== Primary log: synchronous replication warnings"
kubectl logs "$PRIMARY" -c postgres 2>/dev/null | grep -iE "synchronous|canceling wait" | cut -c1-260 | tail -4
