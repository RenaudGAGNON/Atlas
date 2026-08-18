# EPIC-03 — Agent OS P0 (WorkflowRun, StepRun, Blackboard, Checkpoints)

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 2,5 semaines |
| **Dépend de** | [EPIC-00](EPIC-00-foundation.md), [EPIC-13](EPIC-13-workflow-engine.md) |
| **Bloque** | EPIC-04, EPIC-06, EPIC-07, EPIC-10 |
| **Gem** | `atlas-mission` |

## Objectif

Unité de travail **Mission / WorkflowRun** au-dessus du chat : graphe de steps (DAG), Blackboard typé, checkpoints reprise après crash.

## Principe clé

> Le LLM propose du contenu ; le **moteur** valide le DAG (pas de cycles, budgets, états légaux).

`atlas-mission` **ne dépend pas** de `atlas-runtime`. Le runtime consomme mission via ports (`MissionCoordinator` — EPIC-07).

## Modèle domaine

### Mission (persistée)

Représente une exécution workflow ou legacy BMAD. Champs PG : `id`, `team_id`, `workflow_id`, `objective`, `status`, `constraints`, `inputs`.

### StepRun (ex-TaskNode)

```ruby
# États
:pending | :running | :done | :failed | :skipped | :waiting_human

# Champs PG
mission_id, step_id, step_type, status, attempt, depends_on, payload
```

`TaskNode` reste un alias de `StepRun` pour compatibilité docs BMAD.

Types de step alignés sur [EPIC-13](EPIC-13-workflow-engine.md) : `tool`, `agent`, `human`, `condition`, `parallel`.

### Blackboard sections (générique par team/workflow)

| Section | Writer typique | Reader typique |
|---------|----------------|----------------|
| `task` | Planner / user | all |
| `decisions` | architect | developer, reviewer |
| `artifacts` | developer | reviewer |
| `questions` | developer | architect |
| `risks` | reviewer | all |
| `tests` | developer / CI | reviewer |

Stockage : table `blackboard_entries` JSONB avec `(mission_id, section, key)` unique et **version** pour optimistic locking.

## Deux modes de démarrage

### Workflow-backed (`StartWorkflowRun`)

Charge un YAML [examples/workflows/code_issue.yml](../../examples/workflows/code_issue.yml), valide le DAG via `atlas-workflow`, persiste mission + step_runs, initialise un `Atlas::Workflow::WorkflowRun` in-memory via `WorkflowRunRepository`.

### Legacy BMAD stub (`StartMission`)

Charge [examples/missions/oauth.yml](../../examples/missions/oauth.yml) ; si pas de workflow file, `BmadStubPlanner` crée 3 steps :

```text
architect_design → developer_impl → reviewer_critique
                      ↑__________________|  (retry edge, max 2)
```

## Checkpoints

Table `mission_checkpoints` :

```json
{
  "mission_id": "...",
  "mission_status": "running",
  "step_states": {},
  "blackboard_snapshot": {},
  "runtime_cursor": { "session_ids": {} },
  "cost_tokens": 12345,
  "created_at": "..."
}
```

CLI (EPIC-06) : `atlas mission resume <checkpoint_id>`

## Schéma PG

Migration `db/migrations/003_missions.rb` :

- `missions`
- `step_runs` (remplace concept `task_nodes`)
- `blackboard_entries`
- `mission_checkpoints`

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 3.1 | DAG validation | Cycle détecté → `Failure` avant persist |
| 3.2 | YAML loader | `examples/missions/oauth.yml` parse OK |
| 3.3 | Blackboard CRUD | Optimistic lock ; section typed schema |
| 3.4 | `StartMission` / `StartWorkflowRun` | Persist mission + steps |
| 3.5 | `AdvanceStep` / `CompleteStep` | State machine step run |
| 3.6 | Checkpoint create | Snapshot step states + blackboard |
| 3.7 | `ResumeFromCheckpoint` | Kill -9 then resume → identical blackboard |
| 3.8 | BMAD stub planner | 3 steps created without LLM |

## Use cases (application/)

- `StartMission` — legacy YAML + BMAD stub
- `StartWorkflowRun` — workflow YAML + DAG validation
- `GetMissionStatus`
- `UpdateBlackboard` — optimistic locking
- `AdvanceStep` / `CompleteStep`
- `CreateCheckpoint`
- `ResumeFromCheckpoint`

## Infrastructure

- `SequelBlackboardStore` — port `BlackboardStore`
- `SequelCheckpointStore` — port `CheckpointStore`
- `WorkflowRunRepository` — bridge PG ↔ `Atlas::Workflow::WorkflowRun` (workflow gem reste exécuteur in-memory)

## Definition of Done

- [x] Mission lifecycle spec (start → checkpoint → crash sim → resume)
- [x] Blackboard concurrency spec (optimistic lock conflict)
- [x] DAG cycle rejection spec
- [x] Port `BlackboardStore`, `CheckpointStore` in atlas-ports
- [x] Gem `atlas-mission` + migration `003_missions.rb`
- [x] `bundle exec rspec`, `rubocop`, `architecture:check`

## Hors scope (cet epic)

- Supervisor critique loop (EPIC-07)
- LLM Planner dynamique (P1)
- CLI (EPIC-06)
- Handlers tool réels (EPIC-05)

## Références

- [EPIC-13 Workflow Engine](EPIC-13-workflow-engine.md)
- [EPIC-04 Context Budget](EPIC-04-context-budget.md)
- [EPIC-07 Supervisor](EPIC-07-supervisor.md)
