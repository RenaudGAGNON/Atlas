# EPIC-27 — Policy gate + durable approval (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-05](EPIC-05-tools-response.md), [EPIC-07](EPIC-07-supervisor.md) |
| **Gems** | `atlas-tools`, `atlas-supervisor`, `atlas-cli` |

## Objectif

Gouvernance unifiée **action-bound, fail-closed** : chaque tool call passe par `PolicyGate` (`allow` | `deny` | `require_approval`) avec digest stable et approval durable en DB.

## Périmètre livré

- `config/policy.yml` + `PolicyGate` (shadow mode `ATLAS_POLICY_SHADOW=1`).
- `CapabilityContext` : `{ surface, role, profile, caps[] }` pour CLI / gateway / workflow / MCP.
- `DurableHumanApproval` : table `approval_requests`, survive restart.
- `ToolRegistry#dispatch` : évaluation policy avant exécution ; shell non auto-approuvé par défaut (`DenyAll`, sauf `ATLAS_AUTO_APPROVE=1` ou test).
- CLI : `atlas approve list`, `atlas approve resolve`.

## Critères d'acceptation

- Shell `require_approval` en prod profile sans policy explicite.
- Digest action-bound stable pour revalidation post-approval.
- Specs registry + shell approval verts.

## Hors scope

- Approval Discord boutons (gateway) — préparé via `CapabilityContext` surface gateway.
