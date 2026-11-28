# EPIC-63 — Doctor repair & resilient updates

**Statut** : Done P3+ — 2026-09-17

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Gems** | `atlas-cli` |

## Périmètre livré

- `atlas doctor --repair [--dry-run]`
- Backup notes sous `~/.atlas/backups/`
- `atlas update check` (doctor + migrations inventory)
- Operator Settings → Repair dry-run (`/v1/system/doctor/repair`)
- Doctor check `desktop`
- Specs repair dry-run

## Hors scope restant

- Auto-apply destructive repairs
