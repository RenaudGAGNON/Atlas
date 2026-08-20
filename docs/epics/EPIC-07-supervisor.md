# EPIC-07 — Team Supervisor

**Statut** : Done (M2) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 2 semaines |
| **Dépend de** | [EPIC-03](EPIC-03-agent-os-p0.md), [EPIC-06](EPIC-06-cli.md), [EPIC-14](EPIC-14-teams.md) |
| **Gem** | `atlas-supervisor` |

## Objectif

Orchestrateur unifié pour **tous les types de steps** (tool, agent, human) via le workflow engine, avec profils de rôles EPIC-14, boucle critique BMAD (`on_reject`), budgets stub et dispatch fiber Async.

BMAD n'est plus le cœur : c'est un **sous-graphe** de la Team DEV (`review` + `on_reject`) ou une mission YAML (`oauth.yml`).

## Architecture

```text
Supervisor::RunWorkflow
  → StartWorkflowRun (ou load mission + WorkflowRun)
  → RoleToolRegistry (toolset par rôle)
  → WorkflowExecutor (handlers + RunTurn agent steps)
  → WorkflowRunRepository.save!
  → BudgetTracker (tokens stub)

Supervisor::RunMission
  → StartMission (BMAD oauth.yml)
  → StepDispatcher (Async fiber si dispo)
  → MockProvider / StubLlmProvider par rôle
  → on_reject → reopen developer step
  → Blackboard PG
```

## Role profiles

| Role | Write FS | Shell | Critique |
|------|----------|-------|----------|
| architect | non | non | non |
| developer | oui | oui (approval) | non |
| reviewer | non | non | oui (reject task) |

Filtrage via `RoleToolRegistry#for_role` — le reviewer ne voit pas `write_file` dans le registry LLM.

## Flow critique (on_reject)

```text
reviewer agent step → status: rejected
  → increment reject_count
  → reset implement step (max N from YAML)
  → re-run implement → review → …
```

Identique pour missions BMAD (`reviewer_critique` → `developer_impl`).

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 7.1 | Role toolsets | Reviewer cannot call write_file |
| 7.2 | Dispatch fibers | Async Reactor when parallel runnable steps |
| 7.3 | Critique loop | Reject → dev retry max N (config) |
| 7.4 | Budget inheritance | Task stops if mission budget exhausted (stub) |
| 7.5 | Early stop | YAML threshold on eval score — [EPIC-22](EPIC-22-early-stop-compress.md) |
| 7.6 | Escalate | After N failures → mission failed + checkpoint |

## CLI

```bash
# Workflow complet via supervisor
atlas workflow run --team dev examples/workflows/code_issue.yml \
  --inputs-file inputs.json --checkpoint

# Mission BMAD auto-advance
atlas mission run --file examples/missions/oauth.yml

# Reprise checkpoint + continuation supervisor
atlas mission resume CHECKPOINT_ID --workflow examples/workflows/code_issue.yml
```

## Definition of Done

- [x] E2E spec : oauth mission reviewer reject → retry → success
- [x] E2E spec : code_issue workflow tool + agent stubs, PG roundtrip
- [x] Role toolset denial spec
- [x] Budget tracker stub
- [x] Budget exceeded spec stops cleanly (BudgetGuard + `BudgetExceededError`)
- [x] Human step wait/resume via `waiting_human` + `atlas mission approve`
- [x] Early stop eval score (story 7.5) — [EPIC-22](EPIC-22-early-stop-compress.md)

## Livré vs Restant

**Livré** : `RunWorkflow` / `RunMission`, RoleToolRegistry, critique `on_reject`, BudgetTracker, BudgetGuard, checkpoint CLI, dispatch fibers, step `human` persisté, `atlas mission approve`, early-stop YAML `min_score`.

**Restant** : Swarm multi-hôtes (hors scope) — [index](README.md#reste-à-faire).

## Hors scope

- Swarm discovery / fleet registry (multi-hôtes) — voir [EPIC-20](EPIC-20-swarm-lite-webview.md) pour le slice local
- LLM Planner (dynamic DAG)
- 5+ roles

## Références

- [EPIC-03](EPIC-03-agent-os-p0.md)
- [EPIC-14 Teams](EPIC-14-teams.md)
- [EPIC-09 Eval](EPIC-09-quality.md)
