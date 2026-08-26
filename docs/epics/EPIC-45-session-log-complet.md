# EPIC-45 — Session log complet (trajectory source of truth)

**Statut** : Done P3-slice — 2026-08-26

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-16](EPIC-16-adapters-export.md), [EPIC-29](EPIC-29-budget-replay.md), [EPIC-38](EPIC-38-tracing.md), [EPIC-28](EPIC-28-skills-context.md), [EPIC-42](EPIC-42-privacy.md) |
| **Gems** | `atlas-runtime`, `atlas-eval`, `atlas-admin`, `atlas-cli`, `atlas-tools`, `atlas-gateway` |

## Objectif

Passer d’un tracing **léger** (spans `runtime_events`) à un **session log append-only complet** : tout ce que le modèle voit et produit est enregistré, inspectable par source, rejouable. Aligné sur la Trajectory view DeepSeek Harness (« every run is traceable »).

## Périmètre livré

### Store
- Event Dry::Struct `Events::SessionLogRecorded` dans `runtime_events` (pas de table séparée)
- Champs : `session_id`, `seq`, `source`, `payload` (redacté), `turn_id`, `parent_span_id`
- `SessionLogRecorder` : redact EPIC-42 avant append ; hot-flush SSE
- `SessionLogQuery` : filtre `--source` + projection `derive_messages`

### Sources émises
| Source | Émetteur |
|--------|----------|
| `user` / `system_prompt` / `assistant` / `usage` / `reasoning` | `RunTurn` |
| `privacy:redaction` | `PreLlmRedaction` hook |
| `tool:<name>` (input + output) | `DispatchPipeline` |
| `skill:<name>` | tool `skill` réussi |
| `mcp:<server>:<tool>` | tool avec `details.mcp` |
| `llm_tool_calls` | round multi-tool (EPIC-44) |

### Surfaces
```bash
atlas session log SESSION_ID
atlas session log SESSION_ID --source tool: --jsonl
atlas session log SESSION_ID --derive
atlas export session-log -s SESSION_ID
```
- Operator : `GET /v1/sessions/:id/log?source=` + timeline Trajectory dans Executions
- Export : `ExportTrajectory.from_session_log` ; `obs.export_trajectory_dataset` préfère le log
- Improvement : `FailureClusterer` mine les échecs `tool:*` du log
- Wiring `event_store` : CLI `chat`, Gateway Discord, Admin ChatBridge

## Hors scope
- Export OpenTelemetry / Jaeger
- Marketplace plugins / Cordis
- UI Web DSH clone pixel-perfect
- Full-text search index dédié (filtre source + JSONL suffisent pour MVP)

## Critères d'acceptation

- [x] Session chat → JSONL/DB avec system, tool E+S, skill (si applicable), réponse, usage
- [x] `atlas session log` filtre par `source`
- [x] Specs : redaction privacy sur payloads sensibles
- [x] Harness / improvement consomment le log (export + FailureClusterer)

## Références

- DeepSeek Harness Trajectory view
- `gems/atlas-runtime/lib/atlas/runtime/application/session_log_recorder.rb`
- [EPIC-38](EPIC-38-tracing.md), [EPIC-42](EPIC-42-privacy.md), [EPIC-44](EPIC-44-multi-tool-round.md)
