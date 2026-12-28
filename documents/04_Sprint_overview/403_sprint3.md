---
layout: default
title: 4.3 Sprint 3
parent: 4. Sprint Overview
nav_order: 3
---

# 4.3 Sprint 3

**Period:** 21.12.2026 – 17.01.2027  
**Story points planned:** 35 (replanned in 2.1, originally 24)

---

## Sprint Goal

Schema changes reach the cluster only through the pipeline, read scaling and point-in-time recovery are proven, documentation is complete (MMP).

---

## Sprint Backlog

| ID | Story | Points | Priority | Status |
|---|---|---|---|---|
| 2.3 | Failover tests: primary pod deletion and node drain, test protocol | 8 | Must | Done |
| 3.1 | Sprint 3 planning & risk review | 2 | Must | Open |
| 1.10 | Self-hosted GitHub Actions runner | 3 | Must | Open |
| 2.7 | Deploy pipeline: migration Job before service rollout; broken-commit test | 5 | Must | Open |
| 3.2 | Scaling 3 → 4 → 3, read path via `-ro` | 5 | Should | Open |
| 3.3 | Object store + Barman Cloud Plugin (WAL archiving, base backups) | 5 | Should | Open |
| 3.4 | Point-in-time recovery into a new cluster, data comparison | 5 | Should | Open |
| 2.8 | Theory: replication, failover, migrations | 3 | Must | Open |
| 3.5 | Installation documentation | 3 | Must | Open |
| 3.6 | Final reflection | 3 | Must | Open |
| 3.7 | Sprint 3 review | 1 | Must | Open |

---

## Story Outcomes

### 2.3 Failover Tests

**Goal:** Measure downtime and lost writes when the primary fails, first with asynchronous and then with synchronous replication (G2). The steps are in the [failover test plan](../03_Project_overview/304_test_concept.md#failover-test-plan).

**Setup:** One script per test in [`tests/failover/`](https://github.com/JJotace/JJotace.github.io/tree/main/tests/failover). Each script waits for 3 ready instances, empties the probe table, starts the probe, causes the failure and analyses the log. The logs of all runs are in `tests/failover/results/`.

```bash
bash tests/failover/t5_delete_primary.sh t5-async-1
bash tests/failover/t6_drain_node.sh t6-async
bash tests/failover/t7_stop_node.sh t7-async-kill kill
bash tests/failover/t8_fence_replicas.sh t8-sync 30
bash tests/failover/t9_service_failover.sh t9-after-fix
```

For the synchronous runs, `k8s/cnpg/cluster.yaml` got the block from the test plan. CNPG applied it without a restart.

```
SHOW synchronous_standby_names;   ANY 1 ("pg-shop-1","pg-shop-3","pg-shop-2")
pg_stat_replication:              pg-shop-3 | quorum
                                  pg-shop-1 | quorum
```

**Results (24.12.):**

| Test | Replication | Runs | Downtime | Lost writes |
|---|---|---|---|---|
| T5 Delete the primary pod | async | 3 | 5.7 / 5.7 / 5.7 s | 0 |
| T5 Delete the primary pod | sync | 3 | 7.0 / 7.3 / 6.5 s | 0 |
| T6 Drain the node of the primary | async | 1 | 5.6 s | 0 |
| T6 Drain the node of the primary | sync | 3 | 13.9 / 13.5 / 8.6 s | 0 |
| T7 `docker stop` of the node | async | 1 | 66.9 s | 0 |
| T7 `docker kill` of the node | async | 1 | 79.2 s | 0 |
| T7 `docker stop`, single operator pod on the same node | sync | 1 | no failover for over 5 min | – |
| T7 `docker stop` of the node | sync | 1 | 56.7 s | 0 |
| T7 `docker kill`, operator leader on the same node | sync | 1 | 82.4 s | 0 |
| T8 Fence both replicas for 30 s | sync | 1 | 32.0 s | 0 |
| T9 Shop service during T5, image 2.4 | sync | 1 | over 60 s, pod restarted | – |
| T9 Shop service during T5, image 1.0 | sync | 1 | 5.2 s | – |

**T5:** Times in UTC. CNPG noticed the deleted primary and promoted a replica within about 1.5 s. The rest of the downtime is the time until `pg-shop-rw` points to the new primary and new connections reach it.

```
23:17:34.643  last ok write
23:17:34.77   operator: Current primary isn't healthy, initiating a failover
23:17:35.02   operator: Failing over from pg-shop-2 to pg-shop-1
23:17:36.11   operator: Setting primary label
23:17:40.313  first ok write
```

**T6:** The drain did not stop the primary at once. CNPG protects it with the PodDisruptionBudget `pg-shop-primary`, so the eviction was refused until the operator had moved the primary to another node. This is a planned switchover, not a failover.

```
error when evicting pods/"pg-shop-1" -n "default" (will retry after 5s): Cannot evict pod as it would violate the pod's disruption budget.
SwitchingOver   Current primary is running on unschedulable node sem04-worker2, switching over from pg-shop-1 to pg-shop-2
```

The evicted instance stayed `Pending` until the node was uncordoned, because its data is on the local disk of that node (R9). After the uncordon it was a replica again within 16 s.

```
0/5 nodes are available: 1 node(s) had untolerated taint(s), 1 node(s) were unschedulable, 3 node(s) didn't match PersistentVolume's node affinity.
```

With synchronous replication, T6 took 8.6–13.9 s instead of 5.6 s, but it still passed. At the end of each outage, one or two writes ran into the 2 s timeout of the probe without an error message and were still stored in the table, so they were probably waiting for a replica to confirm them. Why connections were refused for 5–10 s before that is not clear yet.

**T7:** Times in UTC. Kubernetes marked the stopped node `NotReady` only after about 55 s. CNPG started the failover 4 s later. Almost all of the downtime is the time Kubernetes needs to notice a lost node, so 3 of 4 valid runs are above the 60 s target.

```
23:23:27.0  docker stop sem04-worker3
23:24:22    Node sem04-worker3 status is now: NodeNotReady
23:24:26    Failing over from pg-shop-2 to pg-shop-1
23:24:33.8  first ok write
```

In the first synchronous run, the only operator pod was on the stopped node together with the primary, so no failover started. Kubernetes moves pods away from an unreachable node only after 5 minutes, and for over 5 minutes no write succeeded. The CNPG documentation allows more than one operator replica, because the operator uses leader election ([installation](https://cloudnative-pg.io/docs/1.30/installation_upgrade/)). [`k8s/cnpg/operator-ha-patch.yaml`](https://github.com/JJotace/JJotace.github.io/blob/main/k8s/cnpg/operator-ha-patch.yaml) now runs 2 replicas on different nodes. The rerun with `docker kill` and the operator leader on the node of the primary:

```
12:04:48    docker kill sem04-worker3 (primary pg-shop-2 and operator leader)
12:05:05    second operator pod: Successfully acquired lease
12:05:43    Current primary isn't healthy, initiating a failover
12:06:10.8  first ok write
```

The second operator pod took over after 17 s, before Kubernetes had noticed the lost node, so it added no downtime. From the start of the failover to the first ok write it took 27 s, compared with 8 s in the asynchronous `docker stop` run above. The reason is not clear yet.

**T8:** Times in UTC. Fencing stops PostgreSQL on both replicas while the pods keep running. The primary then had no replica to confirm a commit, so writes did not fail but waited (`wait_event = SyncRep`). After the fencing was lifted, writes continued without manual steps.

```
12:08:04.1  fence pg-shop-2 and pg-shop-3
12:08:14    pg_stat_replication: 0 rows, 5 sessions waiting for SyncRep
12:08:35    15 sessions waiting
12:08:35.6  fencing lifted
12:08:36.3  first ok write
```

The probe gives up after 2 s, so it logged all 15 writes as failed. Afterwards all 15 were in the table, because the primary had already committed them and only the confirmation from a replica was missing. A client cannot tell such a write from one that never happened, so it must be able to repeat a write without creating a duplicate. `analyze.sh` now also counts these writes.

**T9:** Times in UTC. [`service-probe.yaml`](https://github.com/JJotace/JJotace.github.io/blob/main/tests/failover/service-probe.yaml) calls `/health` of the shop service every 0.1 s. `/health` opens a new database connection through `pg-shop-rw`. With image 2.4 the service did not recover by itself:

```
12:09:50.2  HTTP 500             database refuses connections during the failover (expected)
12:09:53.1  timed out            one connection attempt hangs and blocks the single-threaded server
12:10:07.9  Connection refused   readiness probe failed, pod removed from the Service
            Container shop-service failed liveness probe, will be restarted
```

The new primary was ready after a few seconds, but `psycopg2.connect()` had no timeout, and the server handles one request at a time. The fix in `app/main.py` is `connect_timeout: 3` and `ThreadingHTTPServer`. The image was rebuilt as `shop-service:1.0` (build 112 s, `kind load` 32 s). The same test then took 5.2 s without a restart.

**Findings:**
- **Asynchronous replication lost no writes,** even with `docker kill`. This does not prove that it is safe. The probe writes only one row about every 0.13 s, so a crash has to hit the short moment before a write reaches a replica. Under higher load this is more likely.
- **Synchronous replication did not make writes measurably slower** (134–139 ms per write in both modes). Each interval includes the 0.1 s pause and a new connection, so a difference of a few milliseconds is not visible. It made failovers slower, in T6 by 3–8 s.
- **The first measurement was invalid.** It started right after the cluster restart, before the cluster DNS was ready, so the probe table was not emptied. The scripts now wait for the DNS and stop if the table is not empty.
- **`analyze.sh` measured from the first to the last failed write.** In one T5 run there was a second short outage 15 s after the failover, so it reported 21.4 s instead of 5.7 s. It now reports each outage separately, and the downtime is the longest one.

---

## Sprint Review

---

## Burndown Chart

---

## Retrospective

### 😊 What went well

### 😟 What did not go well

### 🚀 What to change
