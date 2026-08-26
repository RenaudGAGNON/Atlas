# EPIC-31 — Cron scheduler + MissionQueue (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-07](EPIC-07-supervisor.md), [EPIC-13](EPIC-13-workflow-engine.md), [EPIC-06](EPIC-06-cli.md) |
| **Gems** | `atlas-supervisor`, `atlas-cli` |

## Objectif

Limiter les missions concurrentes avec file FIFO persistée et déclencher les workflows `trigger: cron` via un scheduler fiber.

## Périmètre livré

- `MissionQueue` : table `mission_queue`, `Async::Semaphore`, config `ATLAS_MAX_CONCURRENT_MISSIONS` (défaut 2).
- Intégration `RunWorkflow` / `RunMission` / CLI mission & workflow.
- `CronScheduler` : tick fiber 60s, scan workflows YAML avec trigger cron, enqueue RunWorkflow.
- CLI : `atlas cron start`.
- `config/atlas.yml` : `max_concurrent_missions: 2`.

## Critères d'acceptation

- Saturation queue → message « queued position N ».
- Gateway Discord partage la même queue (pas de milliers de fibers LLM bloquants).
- Specs supervisor verts.

## Hors scope

- NL cron compilation (`atlas cron add` → YAML) — future.
- Priorité queue — future.
