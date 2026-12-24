---
layout: default
title: 3.4 Test Concept
parent: 3. Project Overview
nav_order: 4
---

# 3.4 Test Concept

Every goal is proven by tests with a defined expected result. Each test is run in the sprint in which the tested part is built, and the result is documented in the story outcome of that sprint. Failed tests stay documented with their cause.

---

## Test Overview

| ID | Goal | Test | Expected result | Story | Result |
|---|---|---|---|---|---|
| T1 | G1 | Pod placement of the 3 instances | Each instance on a different worker node | 1.8 | Passed |
| T2 | G1 | Replication status on the primary (`pg_stat_replication`) | 2 replicas in state `streaming` | 1.8 | Passed |
| T3 | G1 | Schema on the replicas, write on a replica | Same schema on both replicas, write rejected | 1.9 | Passed |
| T4 | G1 | SEM03 tests `06_tests.sql` on the cluster | All tests pass, no test data left behind | 1.9 | Passed |
| T5 | G2 | Delete the primary pod during continuous writes | A replica is promoted, downtime under 60 s, no confirmed write lost | 2.3 | Passed (async and sync) |
| T6 | G2 | Drain the node of the primary during continuous writes | Same as T5 | 2.3 | Passed (async and sync) |
| T7 | G2 | Stop the node container of the primary (sudden node loss) | A replica is promoted, downtime and lost writes are measured | 2.3 | Passed (async and sync), downtime 57–82 s |
| T8 | G2 | Both replicas unavailable, write on the primary | With synchronous replication, writes wait until a replica is back (R5) | 2.3 | Passed, writes waited 32 s |
| T9 | G2 | Python service during T5 | The service reconnects through `pg-shop-rw` without a configuration change | 2.3 | Failed with image 2.4, passed after the fix (image 1.0) |
| T10 | G5 | Pull request with a valid migration | Pipeline runs the migration and the tests and passes | 2.6 | |
| T11 | G5 | Pull request with a broken migration | Pipeline fails, the running database is unchanged | 2.6 | |
| T12 | G5 | Merge to `main` | The migration Job finishes before the Python service is rolled out | 2.7 | |
| T13 | G3 | Scale 3 → 4 → 3 in the Cluster manifest | New replica is built and streaming, then removed cleanly | 1.8, 3.2 | Partly passed (1.8) |
| T14 | G3 | Semantic search and purchase through the service | Reads go to `pg-shop-ro`, writes to `pg-shop-rw` | 3.2 | |
| T15 | G4 | Object store after one day | WAL files and a base backup are present | 3.3 | |
| T16 | G4 | Point-in-time recovery into a new cluster | Data matches the original at the chosen time | 3.4 | |

T13 is partly passed because the scaling itself was tested in 1.8. The check that the new replica is streaming and serves reads through `pg-shop-ro` follows in 3.2.

---

## Failover Test Plan

Story 2.2. The tests T5–T9 are run in 2.3.

### Measuring Downtime and Data Loss

A probe pod inside the cluster writes a numbered row into the table `failover_probe` every 0.1 s through `pg-shop-rw`. Each write opens a new connection, like a client that reconnects after an error, and is logged as `ok` or `fail`. The files are in [`tests/failover/`](https://github.com/JJotace/JJotace.github.io/tree/main/tests/failover).

- **Downtime** is the time between the last `ok` before a run of failed writes and the first `ok` after it. If a test has more than one such outage, the longest one counts.
- **Lost writes** are rows that the log shows as `ok`, but that are missing in the table on the new primary. An `ok` means the database confirmed the commit.

One write takes about 0.13 s, so downtime is measured to about 0.13 s.

The probe was tested before the failover tests. Without a failover it wrote 119 rows in 15 s, all `ok`, with no lost writes. The analysis was checked with a made-up log containing a gap and a row that does not exist in the table. It reported 5.5 s downtime and 1 lost write, which is correct.

### Asynchronous and Synchronous Replication

The cluster uses asynchronous replication by default. T5–T7 are run twice, first asynchronous, then synchronous, to compare downtime and lost writes. For the synchronous run, the Cluster manifest gets this block:

```yaml
postgresql:
  synchronous:
    method: any
    number: 1
    dataDurability: required
```

With `method: any` and `number: 1`, every commit waits until at least one of the two replicas has confirmed it. With `dataDurability: required`, writes pause when no replica can confirm, which is tested in T8 (R5).

### Test Steps

| ID | Steps | Measured |
|---|---|---|
| T5 | Start the probe. Delete the primary pod with `kubectl delete pod`. Wait until a new primary is ready, stop the probe after 30 s. | Downtime, lost writes, new primary |
| T6 | Start the probe. Drain the node of the primary with `kubectl drain`. Wait until a new primary is ready, stop the probe, uncordon the node. | Downtime, lost writes, where the drained instance goes (R9) |
| T7 | Start the probe. Stop the node container of the primary with `docker stop`. Wait until a new primary is ready, stop the probe, start the container again. | Downtime, lost writes, how the old primary rejoins |
| T8 | Synchronous replication only. Start the probe. Fence both replicas with the annotation `cnpg.io/fencedInstances`, which stops PostgreSQL on them while the pods keep running. Lift the fencing after 30 s. | How long writes wait, whether they continue without manual steps |
| T9 | Run T5 again with the service probe, which calls `/health` of the Python service, instead of the write probe. | Whether the service recovers without a restart or a configuration change |

Each run starts with an empty probe table and a healthy cluster with 3 ready instances. The result of each run is documented in a test protocol in 2.3.
