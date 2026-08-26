# EPIC-30 — Delegation parallel + RunMission réel (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-07](EPIC-07-supervisor.md), [EPIC-13](EPIC-13-workflow-engine.md), [EPIC-01](EPIC-01-runtime.md) |
| **Gems** | `atlas-workflow`, `atlas-supervisor`, `atlas-runtime` |

## Objectif

Corriger les stubs bloquants : `execute_parallel` exécute réellement les arms, `RunMission` utilise `RunTurn` + router + context builder (plus de `StubLlmProvider` / `model: "stub"` par défaut).

## Périmètre livré

- `WorkflowExecutor#execute_parallel` : `Async::Barrier` ou séquentiel, arms réellement dispatchés.
- `RunMission` : refactor via RunTurn, router, budgets, détection `REJECT:` pour on_reject BMAD.
- `RunWorkflow` : agent steps via `run_turn` lambda avec context builder.
- `StubLlmProvider` : support streaming pour compat RunTurn.

## Critères d'acceptation

- Aucun chemin CLI workflow/mission par défaut avec `model: "stub"`.
- `execute_parallel` retourne outputs des arms, pas `{ status: :forked }`.
- Specs e2e supervisor (code_issue, oauth BMAD) verts.

## Hors scope

- Outil Hermes `delegate_task` fire-and-forget.
