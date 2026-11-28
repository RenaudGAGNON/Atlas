# EPIC-56 — Memory : provenance, cross-conversation & wiki

**Statut** : Done P3+ — 2026-09-17

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Priorité Atlas** | **P0** |
| **Dépend de** | [EPIC-02](EPIC-02-memory-p0.md), [EPIC-08](EPIC-08-memory-p1.md), [EPIC-23](EPIC-23-qdrant-http.md), [EPIC-45](EPIC-45-session-log-complet.md), [EPIC-48](EPIC-48-memory-retention.md) |
| **Bloque** | [EPIC-59](EPIC-59-shared-sessions.md) |
| **Gems** | `atlas-memory`, `atlas-context`, `atlas-runtime`, `atlas-admin`, `atlas-cli`, `atlas-team` |

## Périmètre livré

- Provenance normalize + auto-recall gate (`untrusted` / `network` / `protected`)
- Agent flag `memory.cross_conversation` (architect = true)
- Multi-scope wiring respectant le flag
- Memory Wiki CLI + `GET /v1/memory/wiki`
- `atlas session rewind|fork`
- Specs provenance / wiki / fork

## Hors scope restant

- Bench harness `memory_cross_recall` métrique dédiée
- Chat SPA panel wiki (API ok)
