# EPIC-29 — Budget objet + replay + bench fibers (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-01](EPIC-01-runtime.md), [EPIC-07](EPIC-07-supervisor.md), [EPIC-09](EPIC-09-quality.md) |
| **Gems** | `atlas-types`, `atlas-supervisor`, `atlas-runtime`, `atlas-cli` |

## Objectif

Budget unifié comme objet `Data`, journal enrichi pour replay debug, et bench 50 streams concurrents.

## Périmètre livré

- `Atlas::Types::Budget` + `BudgetLimits` : tokens, usd_cents, wall_ms, tool_calls, iterations.
- `BudgetTracker` : budget objet, wall clock, `from_config` legacy.
- `ReplaySession` : rejouer états FSM depuis `runtime_events`.
- CLI : `atlas replay session SESSION_ID`.
- `benchmarks/fiber_stream_bench.rb` + `rake bench:fibers` : 50 RunTurn MockProvider + delta_sleep.

## Critères d'acceptation

- BudgetGuard + BudgetTracker cohérents sur RunTurn / Supervisor.
- Bench runnable et documenté.
- Specs eval + run_turn context verts.

## Hors scope

- CI gate strict `ATLAS_STRICT_FIBER_BENCH=1` (warn non-gating par défaut).
