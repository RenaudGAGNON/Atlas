# EPIC-58 — Skills Workshop & Skill Cards

**Statut** : Done P3+ — 2026-09-17

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Priorité Atlas** | **P2** |
| **Gems** | `atlas-supervisor`, `atlas-cli`, `atlas-admin`, `atlas-context` |

## Périmètre livré

- `ToolStagingStore#stage_skill!` / `promote_skill!` + `skill.card.yml`
- `skill.promote` in ApplyProposal
- CLI `atlas skill list|stage|promote|cards`
- Operator `GET /v1/skills`
- Applied history `.atlas/skills/applied_history.jsonl`

## Hors scope restant

- VirusTotal / scanner HTTP adapters
- Marketplace hub distant
- Full Operator SPA cards UI
