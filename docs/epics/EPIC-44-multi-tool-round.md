# EPIC-44 — Multiples tools dans un même round LLM

**Statut** : Done P3-slice — 2026-08-26

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-01](EPIC-01-runtime.md), [EPIC-05](EPIC-05-tools-response.md), [EPIC-38](EPIC-38-tracing.md) |
| **Gems** | `atlas-runtime`, `atlas-tools`, `atlas-cli` |

## Objectif

Traiter **N tool calls dans un seul round** LLM comme capacité produit de premier plan : le modèle peut demander plusieurs outils en une réponse ; Atlas les exécute (parallèle via `ExecuteTools`) et journalise le round de façon inspectable.

## Périmètre livré

### Provider & parsing
- `OpenaiProvider` / OpenRouter envoie `parallel_tool_calls: true` dès que des tools sont présents
- `SseToolCallParser` agrège plusieurs `tool_calls` par `index` (specs ≥ 2 slots)
- Specs : mock ≥ 2 tool calls → 1 `llm_round` + 1 `tool_round` + N spans `tool`

### Exécution
- Concurrency configurable : `config/atlas.yml` `tools.concurrency`, `ATLAS_TOOLS_CONCURRENCY`, `ATLAS_TOOLS_SEQUENTIAL=1`
- Ordre de résultats stable (`sort_by index`)
- Policy `parallel_tools.deny_capabilities` (défaut : `shell:exec`) force l’exécution séquentielle du round

### Observabilité
- Span `tool_round` : `tool_call_count`, `tool_names`, `tool_successes` / `tool_failures`
- Spans `tool` rattachés au même `parent_span_id` (`tool_round`)
- `SessionMetricsAggregator` : `tools_per_round_mean` / `p95` / `max`, `multi_tool_rounds`
- CLI : `atlas trace session SESSION_ID` affiche `tools=N names=… ok=/fail=`

### Harness
- Axe `multi_tool_round` + métriques `tools_per_round_*`
- Tâche `multi_tool_round` (check `min_tools_per_round`)

## Hors scope
- **Code Mode** (programme TS qui orchestre N tools) — epic séparé si retenu
- Changement du modèle d’orchestration Teams / workflows YAML
- Session log complet E/S (→ [EPIC-45](EPIC-45-session-log-complet.md))

## Critères d'acceptation

- [x] Round avec 2+ tools : exécution correcte + events liés au même parent
- [x] CLI `atlas trace session` affiche le round multi-tool
- [x] Specs runtime + tâche `benchmarks/agent_harness` qui score `multi_tool_round`

## Références

- DeepSeek Harness : multi-step tool orchestration / Code Mode
- `gems/atlas-runtime/lib/atlas/runtime/application/execute_tools.rb`
- [EPIC-45](EPIC-45-session-log-complet.md) — journal complet requis pour valider les E/S
