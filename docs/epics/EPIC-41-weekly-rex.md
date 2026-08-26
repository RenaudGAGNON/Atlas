# EPIC-41 — Weekly REX agent → rapport → PR

**Statut** : Done P3-slice — 2026-08-21

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-40](EPIC-40-improvement-loop.md), [EPIC-31](EPIC-31-cron-queue.md), [EPIC-14](EPIC-14-teams.md) |
| **Gems** | `atlas-supervisor`, `atlas-runtime`, `atlas-cli`, `atlas-tools`, `atlas-team` |

## Objectif

Chaque semaine, un **agent REX** produit un **postmortem / retour d’expérience** sur l’activité Atlas (coûts, automatisation, anticipation), puis ouvre une **PR** de propositions d’amélioration de l’outil — revue humaine, pas de merge auto.

Ce n’est **pas** `atlas improve metrics SESSION_ID` (couche données session). EPIC-40 reste le backend d’agrégation ; EPIC-41 est le produit « rapport hebdo → PR ».

## Flux

```text
atlas rex weekly  (ou cron Monday)
  → WeeklyActivityDigest (7j de runtime_events)
  → RexReportBuilder (MD : contexte / automation / anticipation)
  → agent rôle `rex` (polish LLM optionnel)
  → écrit docs/rex/YYYY-Www.md
  → RexPrPublisher : branche + commit + `gh pr create`
```

## Périmètre livré

- `WeeklyActivityDigest` — sessions distinctes sur fenêtre `occurred_at`
- `RexReportBuilder` — template MD 3 axes + suggestions liées aux metrics
- Rôle `config/roles/rex.yml` + soul `rex.md`
- Workflow `examples/workflows/weekly_rex.yml` (`trigger: cron "0 9 * * 1"`)
- Handlers `rex.digest` / `rex.write_report` / `rex.open_pr`
- `RexPrPublisher` (dry-run sans réseau ; `gh pr create` si dispo)
- CLI `atlas rex weekly [--days N] [--dry-run] [--no-pr] [--no-llm]`
- Cron : cooldown par workflow pour ne pas re-tirer chaque tick

## Axes du rapport

1. **Contexte / coûts** — packing, tokens, slots volatiles
2. **Automatisation** — outils répétitifs, moins d’appels LLM
3. **Anticipation** — questions / demandes follow-up pour itérations plus complètes

## Hors scope

- Merge automatique de PR
- Mutation `policy.yml` sans review
- OTLP

## Docs

- [docs/weekly-rex.md](../weekly-rex.md)
