# EPIC-57 — SecretRef + approvals request-bound

**Statut** : Done P3+ — 2026-09-17

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Priorité Atlas** | **P1** |
| **Gems** | `atlas-types`, `atlas-tools`, `atlas-supervisor`, `atlas-cli` |

## Périmètre livré

- `Atlas::Types::SecretRef` opaque placeholder
- `SecretRefResolver` in `DispatchPipeline` (pre-exec)
- EnvBroker mint returns `secret_ref`
- Audit mint → session log `secrets:mint`
- DurableHumanApproval : digest bound to actor/session/args ; `verify_execution!` drift checks

## Périmètre CLI

- `atlas secrets refs` / `atlas secrets mint SCOPE`

## Hors scope restant

- Provider clients wrapping SecretRef end-to-end
- Discord approval buttons
