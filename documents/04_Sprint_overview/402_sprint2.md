---
layout: default
title: 4.2 Sprint 2
parent: 4. Sprint Overview
nav_order: 2
---

# 4.2 Sprint 2

**Period:** 23.11. – 20.12.2026  
**Story points planned:** 41 (replanned in 2.1, originally 39)

---

## Sprint Goal

The SEM03 database runs on the cluster, failover is proven and migrations are tested in the PR pipeline (MLP).

---

## Sprint Backlog

| ID | Story | Points | Priority | Status |
|---|---|---|---|---|
| 2.1 | Sprint 2 planning & risk review | 2 | Must | Done |
| 1.9 | Schema import incl. pgvector; `06_tests.sql` passes on the cluster | 5 | Must | Done |
| 1.6 | System design & architecture | 5 | Must | Done |
| 2.2 | Failover test plan | 2 | Must | Done |
| 2.4 | Python service on Kubernetes, connected via `-rw` | 5 | Must | Done |
| 2.3 | Failover tests: primary pod deletion and node drain, test protocol | 8 | Must | Done |
| 2.5 | Convert init scripts to Flyway migrations | 5 | Must | Open |
| 2.6 | PR pipeline: migrations + tests against temporary PostgreSQL + pgvector | 8 | Must | Open |
| 2.9 | Sprint 2 review | 1 | Must | Open |

The stories are listed in the order they are worked on.

---

## Story Outcomes

### 2.1 Sprint 2 Planning & Risk Review

**Starting point:** Sprint 1 ended with 24 of 37 points. 1.6, 1.9 and 1.10 (13 points) were carried over, and work on the sprint starts one week late, on 01.12. Together with the original 39 points, that would be 52 points in less than three weeks.

**Planning:** 1.9 comes first because everything else in this sprint needs the schema on the cluster. 1.6 follows, so the system design is based on the results of Sprint 1. The runner (1.10) is only needed for the deploy pipeline (2.7), so both move to Sprint 3. The theory (2.8) also moves to Sprint 3. Work is planned until 16.12., and 17.–19.12. is kept as a buffer. If the sprint is behind at feedback session 2 (14.12.), the PR pipeline (2.6) moves to Sprint 3 as well.

**Findings from Sprint 1 that go into this sprint:**
- Replication is asynchronous by default. The failover test plan (2.2) includes switching to synchronous replication and measuring both.
- pgvector needs superuser rights (R1). This is tested in 1.9.

**Risk review:**

| ID | Change |
|---|---|
| R1 | Still open, tested in 1.9. |
| R2 | The runner moves to Sprint 3 together with the deploy pipeline. The PR pipeline in this sprint runs on GitHub-hosted runners and is not affected. |
| R8 | Higher, because Sprint 3 now has 35 points over the holidays. G3 and G4 are reduced first. Scaling was already tested in 1.8, which makes 3.2 smaller. |
| R12 | New. The delay from Sprint 1 leaves less time for Sprint 2 and 3. |

### 1.9 Schema Import

**Goal:** The SEM03 schema runs on the cluster with pgvector, and the SEM03 tests pass.

**pgvector as app user (R1):** Before installing anything, `CREATE EXTENSION vector` was run as `smart_user`, the user the application and later Flyway connect with. The connection details come from the secret `pg-shop-app` that CNPG creates.

```bash
URI=$(kubectl get secret pg-shop-app -o jsonpath='{.data.uri}' | base64 -d)
kubectl exec pg-shop-1 -c postgres -- psql "$URI" -c "SELECT current_user, usesuper FROM pg_user WHERE usename = current_user;"
kubectl exec pg-shop-1 -c postgres -- psql "$URI" -c "CREATE EXTENSION vector;"
```

```
 current_user | usesuper
--------------+----------
 smart_user   | f

ERROR:  permission denied to create extension "vector"
HINT:  Must be superuser to create this extension.
```

In `pg_available_extension_versions`, pgvector is listed with `trusted = f` and `superuser = t`. Only a superuser can install it, so a Flyway migration cannot do it.

**Setup:** The operator installs pgvector with a `Database` resource, defined in [`k8s/cnpg/database.yaml`](https://github.com/JJotace/JJotace.github.io/blob/main/k8s/cnpg/database.yaml). The SEM03 scripts are copied unchanged to [`db/sem03/`](https://github.com/JJotace/JJotace.github.io/tree/main/db/sem03) and imported as `smart_user` in this order: schema, triggers, stored procedures, views, `image_url` column.

```bash
kubectl apply -f k8s/cnpg/database.yaml
kubectl exec -i pg-shop-1 -c postgres -- psql "$URI" -v ON_ERROR_STOP=1 -f - < db/sem03/02_schema.sql
# same for 03_triggers.sql, 04_stored_procedures.sql, 07_views.sql, 08_add_image_url.sql
```

The `Database` resource was applied after about one second, and `smart_user` can use the `vector` type afterwards. All scripts ran without errors.

**Note:** The card data and the inventory seed (`05_seed_inventory.sql`) are imported together with the Python service in 2.4, because the card import also computes the embeddings.

**Comparison with SEM03:**

| Object | Defined in the SEM03 scripts | On the cluster |
|---|---|---|
| Tables | 9 | 9 |
| Views | 6 | 6 |
| Triggers | 5 | 5 |
| Functions and procedures | 7 | 7 |

**Tests:** `06_tests.sql` runs in its own transaction and ends with `ROLLBACK`, so no test data stays in the database.

```bash
kubectl exec -i pg-shop-1 -c postgres -- psql "$URI" -f - < db/sem03/06_tests.sql
```

```
NOTICE:  TEST 1 PASSED: updated_at was updated
NOTICE:  TEST 2 PASSED: price change logged correctly (45.00 -> 59.99, derived old_price matches)
NOTICE:  TEST 3 PASSED: no price_history row for non-price update
NOTICE:  TEST 4 PASSED: order 1 confirmed after payment
NOTICE:  TEST 5 PASSED: purchase created order 2, inventory now 8
NOTICE:  TEST 6 PASSED: purchase rejected, inventory unchanged at 1
NOTICE:  TEST 7 PASSED: order 3 cancelled, stock restored to 10
NOTICE:  TEST 8 PASSED: quantity 10 -> 15, no duplicate row
NOTICE:  TEST 9 PASSED: bulk update applied to 2 entries (75.00 , 55.00), each logged once
NOTICE:  TEST 10 PASSED: invalid entry rejected, both rows unchanged (20.00 , 30.00)
```

Afterwards `sets`, `cards` and `orders` contain 0 rows.

**Replicas:** Both replicas have the same 9 tables without any extra step. A write on a replica is rejected.

```bash
kubectl exec pg-shop-2 -c postgres -- psql -d smart_db -c "INSERT INTO sets (id, name, release_date) VALUES (999, 'x', now());"
```

```
ERROR:  cannot execute INSERT in a read-only transaction
```

**Findings:**
- R1 is confirmed by the test. Extensions are managed by CNPG, and the Flyway migrations (2.5) must not contain `CREATE EXTENSION`. This also replaces `01_extensions.sql`.
- In SEM03, `08_add_image_url.sql` was run by hand after the setup. Here it is part of the import order, and in 2.5 the order becomes the Flyway versions.
- Replicas only accept reads, so the service has to write through `pg-shop-rw` and can only read through `pg-shop-ro` (G3).
- After restarting Docker, all pods got new IP addresses and `pg-shop-1` stayed the primary. The cluster came back without any manual step.

### 1.6 System Design

Results: [3.2 System Design](../03_Project_overview/302_architecture_design.md#system-design). The design is based on the results of 1.7–1.9, for example the 4th worker for G3 and pgvector through the `Database` resource (R1).

### 2.2 Failover Test Plan

Results: [3.4 Test Concept](../03_Project_overview/304_test_concept.md). The test concept lists all tests T1–T16, with the results of T1–T4 from Sprint 1. The failover test plan defines the steps for T5–T9 and how downtime and lost writes are measured.

The measuring probe was tested before the failover tests. Without a failover it wrote 119 rows in 15 s with no failed or lost writes. A made-up log with a gap and a missing row was analysed correctly (5.5 s downtime, 1 lost write).

**Findings:**
- One write including the new connection takes about 0.13 s. This is the resolution of the downtime measurement.
- Deleting a replica pod does not keep it down, because Kubernetes recreates it. For T8 the replicas are fenced instead, which stops PostgreSQL but keeps the pods.

### 2.4 Python Service on Kubernetes

**Goal:** The SEM03 Python service runs in Kubernetes and writes through `pg-shop-rw`. The shop has its cards, embeddings and inventory.

**Setup:** The service is copied from SEM03 to [`app/`](https://github.com/JJotace/JJotace.github.io/tree/main/app), together with the card data. `sync_prices.py` is left out because no goal needs it. Two changes in the Dockerfile:
- PyTorch is installed as the CPU-only build. The default build includes CUDA and is several GB larger.
- The embedding model is downloaded during the build, so a pod starts without internet access.

The image is built in WSL and loaded into the kind nodes, because kind nodes cannot see images on the host.

```bash
docker build -t shop-service:2.4 app/
kind load docker-image shop-service:2.4 --name sem04
```

Two manifests in [`k8s/app/`](https://github.com/JJotace/JJotace.github.io/tree/main/k8s/app):
- `import-job.yaml` is a Job that imports the sets and cards and computes the embeddings.
- `deployment.yaml` runs the service with one replica and a Service on port 8000.

Both read the connection details from the secret `pg-shop-app`, so no password is in a manifest. The host in the secret is `pg-shop-rw`.

```bash
kubectl apply -f k8s/app/import-job.yaml
kubectl exec -i pg-shop-1 -c postgres -- psql "$URI" -v ON_ERROR_STOP=1 -f - < db/sem03/05_seed_inventory.sql
kubectl apply -f k8s/app/deployment.yaml
```

| Step | Result |
|---|---|
| Image build | 98 s, 2.26 GB (537 MB compressed). PyTorch is 983 MB, the model 94 MB |
| Load into kind | 30 s, image on all 4 workers |
| Card import Job | 8 s, 5 sets and 242 cards, all with a 384-dimension embedding |
| Inventory seed | 424 rows, 1449 items. Both replicas have the same 424 rows |
| Deployment | Ready after 7 s, 343 MB RAM |

**Health checks:** `/health` opens a database connection. It is the readiness probe, so during a failover the pod only leaves the Service and is not restarted. The liveness probe only checks that port 8000 is open, so a database outage never restarts the service.

**Tests:** The service was opened with `kubectl port-forward svc/shop-service 8000:8000`, and a test customer was created.

```
/search?q=fire dragon
  71  Mega Charizard X ex  109/094  Ultra Rare                 distance 1.0742
  62  Zacian               100/094  Illustration Rare          distance 1.0759
  87  Mega Charizard X ex  125/094  Special Illustration Rare  distance 1.0767

POST /purchase  quantity 1     {"status": "ok", "order_id": 4}
POST /purchase  quantity 9999  {"error": "Insufficient stock: requested 9999, available 6 ..."}
```

- The semantic search finds Charizard for "fire dragon", although the words are not in the card name.
- The purchase ran through `process_purchase`, the stock dropped from 7 to 6, and the order reached both replicas.
- The second purchase was rejected by the stored procedure, and the stock stayed at 6.

**Findings:**
- **Slow pod stop.** Deleting the pod took 32.9 s. In a container, `python main.py` runs as process 1, and Linux does not apply the default action of `SIGTERM` to process 1. Kubernetes waited the full grace period of 30 s and then killed it. With a `SIGTERM` handler in `main.py`, the pod stops in 1.7 s, so every rollout is about 30 s faster.
- **Placement.** The scheduler placed the service on `worker4`, the only node without a PostgreSQL instance. No resource requests are set, so a 4th instance (3.2) can still be placed there.
- **Reconnect.** `main.py` opens a new connection for each request, so it should reach a new primary after a failover without changes. This is tested in T9 (2.3).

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
