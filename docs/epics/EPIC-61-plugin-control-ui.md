# EPIC-61 — Plugin Control UI (browse / install / toggle)

**Statut** : Done P3+ — 2026-09-17

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Gems** | `atlas-admin`, `atlas-supervisor` |

## Périmètre livré

- `POST /v1/plugins/:id/enable|disable`
- `POST /v1/plugins/install` → staging
- Plugin `enabled` flag in inventory (`.atlas/plugins/state.yml`)
- Operator Plugins : Enable/Disable buttons
- Audit trail

## Hors scope restant

- Hot Boot.for reload après toggle (restart process)
