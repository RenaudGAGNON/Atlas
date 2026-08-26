# EPIC-36 — Hiérarchie org + routing Discord

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-35](EPIC-35-subagents.md), [EPIC-11](EPIC-11-discord.md), [EPIC-14](EPIC-14-teams.md) |
| **Gems** | `atlas-team`, `atlas-gateway`, `atlas-cli` |

## Objectif

Adresser une team (Discord / CLI). L'orchestrateur route vers un sibling ou escalade vers un autre service.

## Périmètre livré

- `config/org.yml` + `OrgRegistry` / `ServiceDefinition`
- Rôles : `orchestrator`, `delegates_to`, souls markdown (`config/roles/*.md`)
- Gateway : channel → service, slash `/team`, `SessionRegistry` owner
- CLI : `atlas chat --team dev --as architect`

Clarify / plan / reviewer restent dans les souls, pas une gem dédiée.
