# EPIC-60 — Automations résilientes (cron + recovery + scheduled jobs)

**Statut** : Done P3+ — 2026-09-17

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Gems** | `atlas-supervisor`, `atlas-cli` |

## Périmètre livré

- `CronParser` 5-field
- Missed recovery, phases, failure auto-disable @10
- CLI `atlas cron status|missed`
- **Scheduled jobs** : `ScheduleExpr` (`cron` / `at` / `every`) + `ScheduledJobStore`
- CLI `atlas cron add|list|enable|disable|rm|fire`
- Doc [`docs/automations.md`](../automations.md)
- Specs dédiées

## Hors scope

- Event-stream conditions / webhook alerts avancés
- NL cron compilation (language → expr)
- Timezone IANA (`--tz`)
