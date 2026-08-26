# EPIC-38 — Tracing minimum

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-29](EPIC-29-budget-replay.md), [EPIC-01](EPIC-01-runtime.md) |
| **Gems** | `atlas-runtime`, `atlas-cli` |

## Objectif

Spans légers réutilisant `runtime_events` (pas d'SDK OpenTelemetry).

## Périmètre livré

- `SpanContext` thread-local (trace_id, parent_span_id, team, role, kind)
- Fusion des champs span dans le payload `SequelEventStore`
- Event `SpanRecorded` + CLI `atlas trace session SESSION_ID`

## Hors scope

- Export Jaeger / Datadog / OTel SDK
