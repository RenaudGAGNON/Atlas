# Weekly REX (EPIC-41)

Postmortem / retour d’expérience **hebdomadaire** : un agent résume l’activité Atlas et ouvre une PR d’amélioration.

## Pourquoi pas `atlas improve *` ?

| EPIC-40 `improve` | EPIC-41 `rex` |
|-------------------|---------------|
| 1 session | fenêtre 7 jours |
| règles déterministes | rapport narratif + suggestions |
| apply YAML local | **PR GitHub** (revue humaine) |

EPIC-40 alimente le digest ; EPIC-41 est le livrable produit.

## CLI

```bash
# Dry-run : digest + rapport MD, pas de git/PR
atlas rex weekly --dry-run

# Rapport + branche + PR (nécessite gh + remote)
atlas rex weekly

# Fenêtre custom, sans LLM, sans PR
atlas rex weekly --days 14 --no-llm --no-pr
```

## Sorties

- Rapport : `docs/rex/YYYY-Www.md` (ou `$ATLAS_HOME/rex/` en dry-run hors repo)
- PR : titre `REX weekly YYYY-Www` — body = résumé + checklist suggestions

## Cron

Workflow [`examples/workflows/weekly_rex.yml`](../examples/workflows/weekly_rex.yml) :

```yaml
trigger: 'cron "0 9 * * 1"'
```

`atlas cron start` découvre ce fichier ; cooldown ~6,5 j par path pour éviter un tir à chaque tick.

## Axes du rapport

1. Meilleure construction de contexte (réduire les coûts)
2. Automatisation de tâches (moins d’appels LLM)
3. Anticipation de questions / demandes (itérations plus complètes)
