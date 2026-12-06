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
| 1.9 | Schema import incl. pgvector; `06_tests.sql` passes on the cluster | 5 | Must | Open |
| 1.6 | System design & architecture | 5 | Must | Open |
| 2.2 | Failover test plan | 2 | Must | Open |
| 2.4 | Python service on Kubernetes, connected via `-rw` | 5 | Must | Open |
| 2.3 | Failover tests: primary pod deletion and node drain, test protocol | 8 | Must | Open |
| 2.5 | Convert init scripts to Flyway migrations | 5 | Must | Open |
| 2.6 | PR pipeline: migrations + tests against temporary PostgreSQL + pgvector | 8 | Must | Open |
| 2.9 | Sprint 2 review | 1 | Must | Open |

The stories are listed in the order they are worked on.

---

## Story Outcomes

### 2.1 Sprint 2 Planning & Risk Review

**Starting point:** Sprint 1 ended with 23 of 37 points. 1.6, 1.9 and 1.10 (13 points) were carried over, and the sprint starts one week late on 01.12. Together with the original 39 points, that would be 52 points in less than three weeks.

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

---

## Sprint Review

---

## Burndown Chart

---

## Retrospective

### 😊 What went well

### 😟 What did not go well

### 🚀 What to change
