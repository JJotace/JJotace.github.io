#!/usr/bin/env bash
# T6: drain the node of the primary during continuous writes.
# Usage: t6_drain_node.sh <run name, e.g. t6-async>
RUN=${1:-t6}
cd "$(dirname "$0")"
OUT=results/$RUN.log
URI=$(kubectl get secret pg-shop-app -o jsonpath='{.data.uri}' | base64 -d)
ts() { date +%T.%3N; }
echo "== Wait for cluster DNS and 3 ready instances"
kubectl -n kube-system rollout status deployment/coredns --timeout=120s
for i in $(seq 1 60); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
echo "== Before"
kubectl get cluster pg-shop
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
kubectl get pdb
OLD=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
NODE=$(kubectl get pod "$OLD" -o jsonpath='{.spec.nodeName}')
echo "primary $OLD on $NODE"
echo "== Start probe"
kubectl delete pod failover-probe --ignore-not-found --wait=true >/dev/null
kubectl exec "$OLD" -c postgres -- psql "$URI" -qc "TRUNCATE failover_probe" || { echo "TRUNCATE failed, stop"; exit 1; }
ROWS=$(kubectl exec "$OLD" -c postgres -- psql "$URI" -tAc "SELECT count(*) FROM failover_probe")
[ "$ROWS" = "0" ] || { echo "table not empty ($ROWS rows), stop"; exit 1; }
kubectl apply -f probe.yaml
kubectl wait --for=condition=Ready pod/failover-probe --timeout=180s
sleep 10
echo "== $(ts) drain $NODE"
timeout 300 kubectl drain "$NODE" --ignore-daemonsets --delete-emptydir-data > results/$RUN-drain.txt 2>&1 &
DRAIN=$!
NEW=$OLD
for i in $(seq 1 600); do
  NEW=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
  [ -n "$NEW" ] && [ "$NEW" != "$OLD" ] && break
  sleep 0.2
done
echo "== $(ts) operator reports primary $NEW"
wait $DRAIN; echo "== $(ts) drain finished, exit code $?"
sed 's/^/   /' results/$RUN-drain.txt | tail -12
sleep 20
kubectl logs failover-probe > "$OUT"
kubectl delete pod failover-probe --wait=false
echo "== Analysis"
bash analyze.sh "$OUT"
echo "== While $NODE is cordoned"
kubectl get cluster pg-shop
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
kubectl describe pod "$OLD" 2>/dev/null | sed -n '/^Events:/,$p' | tail -5
echo "== $(ts) uncordon $NODE"
kubectl uncordon "$NODE"
for i in $(seq 1 60); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
echo "== $(ts) after uncordon"
kubectl get cluster pg-shop
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
