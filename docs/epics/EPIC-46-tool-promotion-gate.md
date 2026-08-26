# EPIC-46 — Tool / Plugin Promotion Gate

**Statut** : Done P3-slice — 2026-08-26

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-40](EPIC-40-improvement-loop.md), [EPIC-43](EPIC-43-rsi-self-harness.md), [EPIC-39](EPIC-39-plugin-platform.md), [EPIC-34](EPIC-34-hooks.md) |
| **Gems** | `atlas-supervisor`, `atlas-cli`, `atlas-context`, `atlas-tools` |

## Objectif

Pipeline **stage → validate → review → promote** pour tools Ruby et plugins créés par les agents, sans activation silencieuse du runtime.

## Périmètre livré

### Staging
- `.atlas/staging/` — copies des artefacts en attente
- `ToolStagingStore` — registry JSON + CRUD
- Hook `post_tool_use` sur `write_file` vers `tools/` ou `.atlas/staging/`

### Validation
- `PromotionValidator` — syntaxe Ruby, specs locales, lint qualité, smoke perf, revue déterministe
- Option `ATLAS_PROMOTE_LIVE_BENCH=1` — subset harness live
- Option `ATLAS_AUTO_VALIDATE_STAGING=1` — validation auto post-écriture

### Promotion (apply allowlisté)
- `tool.promote` — copie staging → `tools/`, enregistre dans `.atlas/promoted/registry.yml`
- `plugin.enable` — copie staging → `.atlas/plugins/`, chargeable au prochain boot

### Contexte
- `PromotedToolsCatalog` — slot injecté dans `BuildContext` (tools approuvés)
- `ATLAS_STAGING_TOOLS=1` — liste les items pending (avertissement, non exécutables)

### CLI
```bash
atlas improve list-staging [--status pending]
atlas improve validate-staging STAGING_ID
# puis flux EPIC-43 existant :
atlas improve validate PROPOSAL_ID
ATLAS_IMPROVE_ADVERSARY=1 atlas improve apply PROPOSAL_ID
```

## Garde-fous

- Aucun tool/plugin staging exposé comme approuvé avant `apply`
- `AdversaryGate` recommandé pour `tool.promote` / `plugin.enable`
- Hors scope : enregistrement dynamique de tools LLM natifs (Definition) — scripts shell/ruby via `tools/` uniquement

## Docs

- [docs/improvement-loop.md](../improvement-loop.md)
