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
| 2.4 | Python service on Kubernetes, connected via `-rw` | 5 | Must | Open |
| 2.3 | Failover tests: primary pod deletion and node drain, test protocol | 8 | Must | Open |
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

---

## Sprint Review

---

## Burndown Chart

---

## Retrospective

### 😊 What went well

### 😟 What did not go well

### 🚀 What to change
