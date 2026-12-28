---
layout: default
title: 3.2 Evaluation & Architecture
parent: 3. Project Overview
nav_order: 2
---

# 3.2 Evaluation & Architecture

## Evaluation

Story 1.5. Each component is compared against criteria derived from the goals.

### Local Kubernetes Distribution

| Criterion | kind | minikube | k3d |
|---|---|---|---|
| Several worker nodes on one device | Yes, each node is a Docker container | Yes (`--nodes`) | Yes, each node is a Docker container |
| Kubernetes flavour | Upstream Kubernetes | Upstream Kubernetes | k3s (reduced distribution) |
| Node drain for G2 | Yes | Yes | Yes |

**Decision: kind.** It runs standard Kubernetes, so test results are not influenced by a reduced distribution like k3s. Its nodes are lightweight Docker containers.

### PostgreSQL Operator

| Criterion | CloudNativePG | Zalando Postgres Operator | Crunchy PGO |
|---|---|---|---|
| Failover | Operator itself, via the Kubernetes API | Patroni inside the pods | Patroni inside the pods |
| `-rw` / `-ro` services | Built in | Master / replica services | Primary / replica services |
| Backup to object store | Barman Cloud Plugin | WAL-G / WAL-E | pgBackRest |
| pgvector | Included in the `standard` image | Not verified | Not verified |
| Licence | Apache 2.0 | MIT | Apache 2.0 code; images under Crunchy Developer Program terms |

**Decision: CloudNativePG.** The operator handles failover itself through Kubernetes, without an extra tool like Patroni, so every step can be followed with `kubectl`. Its standard image already includes pgvector. Because pgvector needs superuser rights to install, CNPG creates the extension instead of a migration (R1).

### Schema Migration Tool

| Criterion | Flyway | Liquibase | Sqitch |
|---|---|---|---|
| Plain SQL migrations (reuse SEM03 scripts) | Yes, versioned `V<n>__name.sql` files | Possible ("formatted SQL"), XML/YAML is the default | Yes |
| Rollback | Undo only in paid editions | Rollback available | Revert scripts per change |
| Licence | Apache 2.0 (open source edition) | Functional Source License (not open source) | MIT |

**Decision: Flyway.** The SEM03 SQL scripts can be reused as versioned migration files almost unchanged. The free edition has no undo, which is acceptable because mistakes are fixed with a new migration.

### Object Store

| Criterion | MinIO | RustFS | Garage | SeaweedFS |
|---|---|---|---|---|
| Maintained | No | Yes | Yes | Yes |
| Documented for the Barman Cloud Plugin | No | Yes, with example configuration | No | No |
| Licence | AGPLv3 | Apache 2.0 | AGPLv3 | Apache 2.0 |

**Decision: RustFS, with Garage as fallback.** MinIO is no longer maintained. RustFS is the only alternative documented for the CNPG backup plugin; since it is still young, Garage is kept as a fallback.

### CI Runner

GitHub-hosted runners cannot reach the local cluster (R2).

| Criterion | Self-hosted runner on my own device | Actions Runner Controller (runner pods in the cluster) | Manual migration Job |
|---|---|---|---|
| Reaches the cluster | Yes, via kubeconfig | Yes, from inside | Yes |
| Automated after merge | Yes | Yes | No |
| Setup effort | Low | Higher (controller, scale sets) | None |

**Decision: self-hosted runner on my own device.** It reaches the cluster with the least setup effort. Because the repository is public, it only runs after a merge to `main`, never on pull requests from others (R11).

### Summary

| Component | Choice | Reason |
|---|---|---|
| Local Kubernetes | kind | Upstream Kubernetes, nodes as lightweight containers |
| PostgreSQL operator | CloudNativePG | Failover through the Kubernetes API, pgvector included, Apache 2.0 |
| Schema migrations | Flyway | SEM03 scripts reusable as versioned SQL files |
| Object store | RustFS (fallback: Garage) | Only candidate documented for the Barman Cloud Plugin; MinIO no longer maintained |
| CI runner | Self-hosted runner, pushes to `main` only | Reaches the local cluster; public repository stays protected |

---

## System Design

The design is based on the goals G1–G5 and on the results so far (1.7–1.9, 2.4). Parts that are not built yet are marked as planned and drawn with dashed lines.

### Architecture

```mermaid
flowchart LR
    dev[Developer] -->|pull request| gh[GitHub]
    gh -.->|PR checks| hosted[GitHub-hosted runner<br/>temporary PostgreSQL + pgvector]
    gh -.->|after merge to main| runner[Self-hosted runner<br/>on my own device]
    user[Browser] -->|port-forward :8000| app

    subgraph kind[kind cluster]
        op[CNPG operator]
        job[Flyway migration Job]
        imp[Card import Job]
        app[Python service]
        rw([pg-shop-rw])
        ro([pg-shop-ro])
        p[(Primary)]
        r1[(Replica)]
        r2[(Replica)]
    end

    runner -.->|1. migration| job
    runner -.->|2. rollout| app
    job -.-> rw
    imp -->|cards + embeddings| rw
    app -->|writes, procedures, search| rw
    app -.->|semantic search| ro
    rw --> p
    ro --> r1
    ro --> r2
    p -->|streaming replication| r1
    p -->|streaming replication| r2
    op -->|manages| p
    p -.->|WAL + base backups| s3[(RustFS<br/>object store)]
```

### Node Layout

```mermaid
flowchart TB
    subgraph cp[sem04-control-plane]
        api[Kubernetes API, etcd, scheduler]
    end
    subgraph w1[worker]
        a[pg-shop instance]
    end
    subgraph w2[worker2]
        b[pg-shop instance]
    end
    subgraph w3[worker3]
        c[pg-shop instance]
    end
    subgraph w4[worker4]
        d[Python service]
        e[free for a 4th instance]
    end
```

Each PostgreSQL instance runs on its own worker node (required pod anti-affinity). The control plane does not run database pods. The 4th worker is needed to scale to 4 instances (G3), which was found in the test in 1.8.

The anti-affinity only applies between PostgreSQL instances. The scheduler placed the Python service on worker4 because it was the emptiest node, so a 4th instance would share the node with the service. No resource requests are set, so the scheduler does not check memory. On a real cluster the application would be kept away from the database nodes.

The instance roles are not fixed to a node. After a failover another node holds the primary.

### Components

| Component | Purpose | Goal | Status |
|---|---|---|---|
| kind cluster | 1 control plane and 4 workers as Docker containers | G1 | Built (1.7, 1.8) |
| CNPG operator | Creates and watches the PostgreSQL instances, promotes a replica on failover | G1, G2 | Built (1.8) |
| `pg-shop` cluster | 1 primary and 2 replicas, PostgreSQL 16 with pgvector | G1 | Built (1.8) |
| `Database` resource | Creates `smart_db` and the pgvector extension as superuser | G1 | Built (1.9) |
| SEM03 schema | Tables, triggers, procedures and views from Semester 3 | G1 | Built (1.9), Flyway migrations (2.5) |
| Python service | Shop API and semantic search from Semester 3, 1 replica | G2, G3 | Built (2.4) |
| Card import Job | Loads sets and cards from CSV and computes the embeddings | G2 | Built (2.4) |
| Flyway migration Job | Runs the migrations against the primary before the service is rolled out | G5 | Built (2.5), pipeline in 2.7 |
| PR pipeline | Runs migrations and tests on a temporary database for every pull request | G5 | Planned (2.6) |
| Self-hosted runner | Runs the deploy pipeline against the local cluster after a merge | G5 | Planned (1.10) |
| Barman Cloud Plugin + RustFS | WAL archiving and base backups in an S3-compatible object store | G4 | Planned (3.3) |

### Interfaces

| From | To | Connection | Used for |
|---|---|---|---|
| Browser | Python service | HTTP, port 8000, through `kubectl port-forward` | Shop frontend, search and purchases |
| Python service | `pg-shop-rw` | PostgreSQL, port 5432, as `smart_user` | Writes, stored procedures and, for now, the search |
| Python service | `pg-shop-ro` | PostgreSQL, port 5432, as `smart_user` | Semantic search (planned, 3.2) |
| Card import Job | `pg-shop-rw` | PostgreSQL, port 5432, as `smart_user` | Sets, cards and embeddings |
| Flyway Job | `pg-shop-rw` | PostgreSQL, port 5432, as `smart_user` | Schema migrations (2.5) |
| Primary | Replicas | Streaming replication | Copy every change to the replicas |
| Primary | RustFS | S3 API through the Barman Cloud Plugin | WAL archive and base backups |
| Self-hosted runner | Kubernetes API | kubectl with the `kind-sem04` context | Start the migration Job and the rollout |
| Applications | Secret `pg-shop-app` | Kubernetes secret | User, password and connection URL, generated by CNPG |

### Design Decisions

- **Clients only use services.** Pod IPs change after every restart, the service names stay the same. After a failover, `pg-shop-rw` points to the new primary and the application only reconnects (G2).
- **Writes through `-rw`, reads through `-ro`.** Replicas reject writes, as tested in 1.9. Search queries can run on the replicas and take load off the primary (G3). For now the service sends everything through `-rw`; the second connection for reads follows in 3.2.
- **Health checks without restarts on failover.** The readiness probe calls `/health`, which opens a database connection, so the service gets no traffic while the database is unreachable. The liveness probe only checks the port, so a failover does not restart the service (G2).
- **Extensions are managed by CNPG.** pgvector needs superuser rights (R1), so migrations only contain schema changes and run as `smart_user`.
- **Migration before rollout.** The deploy pipeline first migrates the schema and only then rolls out the new service version. A failing migration stops the pipeline before the service changes (G5).
- **Synchronous replication is planned.** The default is asynchronous, which can lose confirmed transactions on failover. The switch was planned in 2.2 and is measured in 2.3 (G2, R5).
- **Local storage on each node.** Each instance keeps its data on its own node. If a node is lost, CNPG rebuilds the replica from the primary instead of moving the data (R9).

---

## Database Schema

The schema is taken over from Semester 3 (9 tables, triggers, stored procedures, views, pgvector embeddings). Design and normalisation are documented in the [SEM03 repository](https://github.com/JJotace/SEM03_archived). In this project the schema moves from init scripts to versioned Flyway migrations (Story 2.5).

---

## Sources

- [kind releases](https://github.com/kubernetes-sigs/kind/releases)
- [CloudNativePG releases](https://github.com/cloudnative-pg/cloudnative-pg/releases)
- [CloudNativePG container images](https://github.com/cloudnative-pg/postgres-containers)
- [CloudNativePG Image Volume Extensions](https://cloudnative-pg.io/docs/1.30/imagevolume_extensions)
- [Barman Cloud Plugin installation](https://cloudnative-pg.io/plugin-barman-cloud/docs/installation/) and [object stores](https://cloudnative-pg.io/plugin-barman-cloud/docs/object_stores/)
- [Zalando Postgres Operator releases](https://github.com/zalando/postgres-operator/releases)
- [Crunchy Postgres Operator](https://github.com/CrunchyData/postgres-operator)
- [Flyway repository](https://github.com/flyway/flyway) and [Flyway Community undo support](https://forum.red-gate.com/discussion/89862/does-flyway-community-edition-supports-undo)
- [Liquibase Community moves to FSL](https://www.liquibase.com/blog/liquibase-community-for-the-future-fsl)
- [MinIO community edition archived](https://vegardit.com/en/blog/minio-alternatives/)
- [RustFS releases](https://github.com/rustfs/rustfs/releases)
