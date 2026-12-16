---
layout: default
title: 4.1 Sprint 1
parent: 4. Sprint Overview
nav_order: 1
---

# 4.1 Sprint 1

**Period:** 26.10. – 22.11.2026  
**Story points planned:** 37

---

## Sprint Goal

Project planned and evaluated; the SEM03 database runs on a 3-instance CNPG cluster and all schema tests pass (MVP).

---

## Sprint Backlog

| ID | Story | Points | Priority | Status |
|---|---|---|---|---|
| 1.1 | Repository & GitHub Pages setup, SEM03 archived | 2 | Must | Done |
| 1.2 | Requirements, scope & backlog | 3 | Must | Done |
| 1.3 | Timeline (Gantt) | 2 | Must | Done |
| 1.4 | Risk analysis | 3 | Must | Done |
| 1.5 | Evaluation: Kubernetes distribution, operator, migration tool, object store | 5 | Must | Done |
| 1.6 | System design & architecture | 5 | Must | Carried over |
| 1.7 | kind cluster with 3 worker nodes | 3 | Must | Done |
| 1.8 | CNPG operator + Cluster manifest (1 primary, 2 replicas, anti-affinity) | 5 | Must | Done |
| 1.9 | Schema import incl. pgvector; `06_tests.sql` passes on the cluster | 5 | Must | Carried over |
| 1.10 | Self-hosted GitHub Actions runner | 3 | Must | Carried over |
| 1.11 | Sprint 1 review | 1 | Must | Done |

---

## Story Outcomes

### 1.1 Repository & GitHub Pages Setup

SEM03 repository archived as `SEM03_archived`; new repository and documentation structure set up.

### 1.2 – 1.4 Requirements, Backlog, Timeline, Risks

Results: [3.1 Project Management](../03_Project_overview/301_project_management.md), [3.3 Timeline](../03_Project_overview/303_timeline.md).

### 1.5 Evaluation

Results: [3.2 Evaluation & Architecture](../03_Project_overview/302_architecture_design.md#evaluation). The evaluation confirmed R1, lowered R4 and added R11.

### 1.7 kind Cluster

**Goal:** A local Kubernetes cluster with 1 control plane and 3 worker nodes as the base for G1.

**Setup:** kind and kubectl are installed in WSL2 Ubuntu with [`scripts/install_kind_kubectl.sh`](https://github.com/JJotace/JJotace.github.io/blob/main/scripts/install_kind_kubectl.sh). The cluster is defined in [`k8s/kind/cluster.yaml`](https://github.com/JJotace/JJotace.github.io/blob/main/k8s/kind/cluster.yaml).

```bash
kind create cluster --config k8s/kind/cluster.yaml
kubectl wait --for=condition=Ready nodes --all --timeout=180s
kubectl get nodes
```

```
NAME                  STATUS   ROLES           AGE   VERSION
sem04-control-plane   Ready    control-plane   31s   v1.37.0
sem04-worker          Ready    <none>          14s   v1.37.0
sem04-worker2         Ready    <none>          14s   v1.37.0
sem04-worker3         Ready    <none>          14s   v1.37.0
```

**Findings:**
- Volumes use the `local-path` storage class and stay on the node where they were created (R9).
- The empty cluster uses about 1 GB of memory, so resources are not a problem (R3).

### 1.8 CNPG Cluster

**Goal:** A PostgreSQL cluster with 1 primary and 2 replicas, each on its own worker node.

**Setup:** The CNPG operator is installed from the official release manifest and the cluster is defined in [`k8s/cnpg/cluster.yaml`](https://github.com/JJotace/JJotace.github.io/blob/main/k8s/cnpg/cluster.yaml). It uses PostgreSQL 16 with pgvector and the same database and user as SEM03.

```bash
kubectl apply --server-side -f https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.30/releases/cnpg-1.30.1.yaml
kubectl apply -f k8s/cnpg/cluster.yaml
kubectl wait --for=condition=Ready cluster/pg-shop --timeout=600s
```

The cluster was ready after about 2 minutes. CNPG starts the primary first and then copies it to each replica.

**Pod placement:** Each instance runs on a different node.

```bash
kubectl get pods -l cnpg.io/cluster=pg-shop -L role -o wide
```

```
NAME        READY   STATUS    IP           NODE            ROLE
pg-shop-1   1/1     Running   10.244.4.4   sem04-worker2   primary
pg-shop-2   1/1     Running   10.244.2.5   sem04-worker    replica
pg-shop-3   1/1     Running   10.244.1.4   sem04-worker3   replica
```

**Replication:** Both replicas are connected to the primary and receive changes.

```bash
kubectl exec pg-shop-1 -c postgres -- psql -c "SELECT application_name, client_addr, state, sync_state FROM pg_stat_replication;"
```

```
 application_name | client_addr |   state   | sync_state
------------------+-------------+-----------+------------
 pg-shop-2        | 10.244.2.5  | streaming | async
 pg-shop-3        | 10.244.1.4  | streaming | async
```

**Services:** CNPG creates three services for the cluster.

| Service | Points to | Used for |
|---|---|---|
| `pg-shop-rw` | primary | writes and migrations (G2, G5) |
| `pg-shop-ro` | replicas | search reads (G3) |
| `pg-shop-r` | all instances | not needed |

**Findings:**
- Replication is asynchronous by default. For G2 (no data loss) it has to be synchronous. This is planned for Sprint 2.
- Pod IPs change when a pod is recreated, the service names stay the same. After a failover the application reconnects to `pg-shop-rw` without changes.
- With 3 workers there is no free node for a 4th instance (G3), because the control plane does not run database pods. A test with `instances: 4` confirmed this. The 4th pod stayed `Pending` with the message `0/4 nodes are available: 1 node(s) had untolerated taint(s), 3 node(s) didn't match pod anti-affinity rules`. The kind cluster was therefore recreated with a 4th worker. After that, scaling from 3 to 4 instances took 43 s and back to 3 took 3 s.
- Each instance stores its data on its own node (R9).
- When the cluster was recreated, the first `kubectl apply` of the cluster manifest failed with `failed calling webhook "mcluster.cnpg.io" ... connection refused`. The operator pod was already running, but its webhook was not ready yet. Applying again 10 s later worked. The installation documentation (3.5) needs a wait after the operator install.

---

## Sprint Review

**Points committed:** 37 / **Points completed:** 24

The planning, the evaluation and the CNPG cluster are done. The sprint goal was not fully reached, because the schema is not yet imported into the cluster (1.9). In the second half of the sprint I was absent and could not continue working on the project until the end of the sprint. I told the PM expert about this in advance, in feedback session 1 (16.11.).

The stories 1.6, 1.9 and 1.10 (13 points) are carried over to Sprint 2. The review (1.11) was held on 01.12., after the sprint end, and is counted in the 24 points.

The tests in this sprint already changed the plan. The cluster needs a 4th worker for G3, and replication has to be switched to synchronous for G2. Both go into the Sprint 2 planning.

---

## Burndown Chart

```mermaid
xychart-beta
    title "Sprint 1 Burndown – Actual vs Ideal"
    x-axis ["26.10.", "28.10.", "11.11.", "14.11.", "22.11.", "01.12."]
    y-axis "Story Points Remaining" 0 --> 37
    line [37, 35, 19, 14, 14, 13]
    line [37, 34, 15, 11, 0, 0]
```

*Purple line: actual – Grey line: ideal*

---

## Retrospective

During the last semester project, I separated everything into three sprints, one for planning, one for executing and testing, and one for documenting and preparing the presentation. This time I changed things around, and every sprint includes planning, testing and documenting. This has helped me a lot while working, because I can now tell when something is not working before I am so deep into the project that any change stresses me out.

### 😊 What went well

**Testing early**

Testing kind and CNPG helped me see a few problems that, otherwise, would have only come up in later sprints, and given me less time to adapt and change the project or system design on time. Scaling to 4 instances does not work with 3 workers, and the default replication is asynchronous, which is not what I want. I found out about both pretty early on, and they were easy to plan around.

**Evaluation before building**

Checking every tool and comparing a few options did save me a bit of time later on. I got to find out that apparently pgvector needs superuser rights in order to work, and that MinIO, the object store I was initially considering for the backups, is no longer maintained, so it would not be a wise addition to the project. Once again, during my last semester project I really did not look for many different options or take a lot of time to consider why something else could be worth looking into or not, I kind of just made up my mind right away on what tools I wanted to use and just went for them. Here I tried to take another approach.

**Errors written down with their message**

The webhook error and the `Pending` 4th pod were recorded with the exact message and the fix. They became notes for the installation guide and input for the Sprint 2 planning.

**A working base at the end**

When I stopped on 14.11., the cluster was running with 3 instances on separate nodes and both replicas streaming. Sprint 2 could start from a working setup, even though the schema import was still missing.

### 😟 What did not go well

**Little working time in the sprint**

I tend to work in a few long sessions, instead of small, more frequent ones, which, considering I had an absence during the sprint, delayed my output by quite a bit, making me have to carry over 13 points to Sprint 2, which was already packed full enough before.

**The sprint was planned too full**

I planned 37 points for a sprint in which I knew I would be absent, without planning a buffer or taking it into serious consideration.

**Progress not visible**

Between 28.10. and 11.11. nothing was pushed. The planning documents were committed together on 11.11., leaving the experts a bit in the dark, without any updates to follow during this time.

**Late review delayed Sprint 2**

The review and the Sprint 2 planning were held on 01.12., more than a week after the sprint end. Work on Sprint 2 started one week late, and the delay carried on into Sprint 2.

### 🚀 What to change

**Plan absences and buffers**

Absences have to be part of the sprint planning, and each sprint needs some buffer. Florian, the PM expert, gave me the same advice in feedback session 1.

**Build early in the sprint**

Start the technical stories in the first week and write the documents alongside them, not before.

**Commit in small steps**

One story per commit, on the day it is done, so the progress is visible on the site.

**Review on the last day**

Hold the review and the next planning at the sprint end, so the next sprint starts on time.
