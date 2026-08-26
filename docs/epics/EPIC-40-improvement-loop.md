# EPIC-40 — Boucle d'amélioration continue

**Statut** : Done P3-slice — 2026-08-21

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-38](EPIC-38-tracing.md), [EPIC-29](EPIC-29-budget-replay.md), [EPIC-39](EPIC-39-plugin-platform.md) |
| **Gems** | `atlas-runtime`, `atlas-supervisor`, `atlas-context`, `atlas-cli`, `atlas-tools` |

## Objectif

Boucle **observe → analyze → propose → apply borné** sans auto-mutation dangereuse du runtime.

## Périmètre livré

- Spans `agent` / `orchestration` / enrichissement `llm_round` (`model`, `tokens_est`, `tool_call_count`)
- `SessionMetricsAggregator` + `atlas improve metrics`
- `ImprovementAdvisor` (règles déterministes) + table `improvement_proposals`
- `ApplyProposal` allowlisté + `atlas improve list|show|apply|reject|analyze`
- Packing overrides via `.atlas/overrides/packing.yml` (`BuildContext`)
- Handlers `obs.*` → `ObservabilityBridge` (metrics + advisor)

## Hors scope

- OTLP, auto-apply, mutation `policy.yml`, A/B runtime, re-exécution LLM

## Docs

- [docs/improvement-loop.md](../improvement-loop.md)
