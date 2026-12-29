---
layout: default
title: 3.3 Timeline
parent: 3. Project Overview
nav_order: 3
---

# 3.3 Timeline

## Gantt Chart (Planned)

```mermaid
gantt
    title HA PostgreSQL on Kubernetes (26.10.2026 - 27.01.2027)
    dateFormat  YYYY-MM-DD
    tickInterval 1week

    section Sprint 1
    1.1 Repository & Pages             :done, a1, 2026-10-26, 3d
    1.2 Requirements & backlog         :done, a2, 2026-11-11, 1d
    1.3 Timeline                       :done, a3, 2026-11-11, 1d
    1.4 Risk analysis                  :done, a4, 2026-11-11, 1d
    1.5 Evaluation                     :done, a5, 2026-11-11, 2d
    1.7 kind cluster                   :done, a7, 2026-11-11, 2d
    1.8 CNPG cluster                   :done, a8, 2026-11-14, 1d
    Feedback session 1                 :milestone, 2026-11-16, 0d
    1.11 Sprint 1 review               :done, milestone, 2026-11-22, 0d

    section Sprint 2
    2.1 Planning & risk review         :done, b0, 2026-12-01, 1d
    1.9 Schema import & tests          :done, a9, 2026-12-06, 1d
    1.6 System design                  :done, a6, 2026-12-06, 1d
    2.2 Failover test plan             :done, b1, 2026-12-06, 1d
    2.4 Python service on Kubernetes   :done, b3, 2026-12-12, 1d
    Feedback session 2                 :done, milestone, 2026-12-16, 0d
    2.9 Sprint 2 review                :done, milestone, 2026-12-27, 0d

    section Sprint 3
    2.3 Failover tests                 :done, b2, 2026-12-24, 1d
    2.5 Flyway migrations              :done, b4, 2026-12-27, 1d
    3.1 Planning & risk review         :done, c0, 2026-12-29, 1d
    2.6 PR pipeline                    :b5, 2026-12-30, 3d
    1.10 Self-hosted runner            :a10, after b5, 1d
    2.7 Deploy pipeline                :b6, after a10, 2d
    2.8 Theory                         :b7, after b6, 2d
    3.2 Read path via -ro              :c1, after b7, 2d
    3.3 Backups                        :c2, after c1, 2d
    3.4 PITR                           :c3, after c2, 1d
    3.5 Installation docs              :c4, 2027-01-12, 2d
    3.6 Final reflection               :c5, after c4, 2d
    Buffer                             :c6, after c5, 1d
    3.7 Sprint 3 review                :milestone, 2027-01-17, 0d

    section Closure
    Feedback session 3                 :milestone, 2027-01-22, 0d
    C.1 Incorporate feedback           :d1, 2027-01-22, 3d
    C.2 Presentation & demo            :d2, 2027-01-18, 9d
    Submission & presentation          :milestone, 2027-01-27, 0d
```

## Story Points per Sprint

| Phase | Planned | Replanned | Actual |
|---|---|---|---|
| Sprint 1 | 37 | 37 | 24 |
| Sprint 2 | 39 | 41 | 20 |
| Sprint 3 | 24 | 56 | |
| Closure | 5 | 5 | |

Sprint 3 was planned lighter because it includes the Christmas holidays (R8). In the Sprint 2 planning, 1.6 and 1.9 moved to Sprint 2, and 1.10, 2.7 and 2.8 moved to Sprint 3 (R12). In the Sprint 3 planning, 2.3, 2.5 and 2.6 were added from Sprint 2.
