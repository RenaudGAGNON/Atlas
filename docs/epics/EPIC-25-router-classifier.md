# EPIC-25 — Classifier LLM opt-in (router)

**Statut** : Done P3-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-10](EPIC-10-router.md) |
| **Gems** | `atlas-router`, `atlas-supervisor` |

## Objectif

Classifier LLM **opt-in** quand aucun `task_role` / `task_type` n'est fourni. Le défaut reste les règles YAML (story 10.4 : zéro appel LLM en CI).

## Livré

Config (`config/router.yml`) :

```yaml
classifier:
  enabled: false
  model: openai/gpt-4o-mini
```

Aussi `ATLAS_ROUTER_CLASSIFIER=1`.

- `LlmTaskClassifier` : proc `complete:`, prompt fermé (rôles/types des rules), JSON `{task_role}` / `{task_type}`, re-match YAML.
- Échec classifier → default mission / global.
- Supervisor n'injecte le classifier que si enabled + provider.
- CI : classifier off, zéro appel.

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 25.1 | Off = YAML only | `classifier_enabled?` false par défaut |
| 25.2 | On + mock | rôle classifié → règle YAML |
| 25.3 | Échec | fallback default_model |
| 25.4 | CI sans LLM | pas d'appel si pas injecté |

## Hors scope

Cost prediction ML, billing per-token, classifier sur le hot path par défaut.
