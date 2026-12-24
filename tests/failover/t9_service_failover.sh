#!/usr/bin/env bash
# T9: T5 (delete the primary pod) while the service probe calls the shop service.
# Usage: t9_service_failover.sh <run name>
RUN=${1:-t9}
OUT=results/$RUN.log
cd "$(dirname "$0")"
ts() { date +%T.%3N; }
echo "== Wait for cluster DNS, 3 ready instances and the shop service"
kubectl -n kube-system rollout status deployment/coredns --timeout=120s
for i in $(seq 1 60); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
kubectl rollout status deployment/shop-service --timeout=180s
echo "== Before"
kubectl get cluster pg-shop
kubectl get pods -o wide -L role
APP=$(kubectl get pods -l app=shop-service -o jsonpath='{.items[0].metadata.name}')
RESTARTS=$(kubectl get pod "$APP" -o jsonpath='{.status.containerStatuses[0].restartCount}')
echo "shop service pod $APP, restarts: $RESTARTS"
echo "== Start service probe"
kubectl delete pod service-probe --ignore-not-found --wait=true >/dev/null
kubectl apply -f service-probe.yaml
kubectl wait --for=condition=Ready pod/service-probe --timeout=180s
sleep 10
OLD=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
echo "== $(ts) delete primary $OLD"
kubectl delete pod "$OLD" --wait=false
NEW=$OLD
for i in $(seq 1 300); do [ -n "$NEW" ] && [ "$NEW" != "$OLD" ] && break
  sleep 0.2
  NEW=$(kubectl get cluster pg-shop -o jsonpath='{.status.currentPrimary}')
done
echo "== $(ts) operator reports primary $NEW"
sleep 60
kubectl logs service-probe > "$OUT"
kubectl delete pod service-probe --wait=false
echo "== Failed requests in the log"
grep ' fail' "$OUT" | head -3; echo "..."; grep ' fail' "$OUT" | tail -2
echo "== Analysis"
bash analyze.sh "$OUT" service
echo "== Shop service after the test"
kubectl get pod "$APP" -o wide
echo "restarts: $RESTARTS -> $(kubectl get pod "$APP" -o jsonpath='{.status.containerStatuses[0].restartCount}')"
kubectl get events --field-selector involvedObject.name="$APP" --sort-by=.lastTimestamp | tail -8
echo "== Wait until 3 instances are ready again"
for i in $(seq 1 60); do [ "$(kubectl get cluster pg-shop -o jsonpath='{.status.readyInstances}')" = "3" ] && break; sleep 5; done
kubectl get cluster pg-shop
