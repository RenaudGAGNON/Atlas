# Automations (EPIC-60+)

Atlas schedules work in two ways:

1. **Workflow YAML** with `trigger: 'cron "…"'` (scanned under `examples/workflows`)
2. **Scheduled jobs** persisted in DB (`scheduled_jobs`) — agent prompts or workflows

Cron expressions are 5-field (`min hour dom mon dow`) via `Atlas::Supervisor::CronParser`.

## Behaviour

### Workflow triggers

- First schedule (never fired) is due immediately.
- After fire: 60s debounce, then either cron match or cooldown (14 min / weekly 6.5d).
- Failures increment `failure_count`; auto-disable at 10.
- Phases: `executing` → `completed` | `failed`.
- Boot / CLI: `recover_missed!` catch-up.

### Scheduled jobs

| Kind | Example | Meaning |
|------|---------|---------|
| `cron` | `0 9 * * 1` | Recurring cron |
| `at` | `20m` or ISO8601 | One-shot (auto-disables after run) |
| `every` | `1h` | Fixed interval |

Payloads:

- `agent` — `{ message, agent?, team? }` → isolated `RunTurn`
- `workflow` — `{ workflow_path, inputs? }` → `RunWorkflow`

## CLI

```bash
# Scheduler daemon (workflows + jobs)
atlas cron start

# One-shot reminder in 20 minutes
atlas cron add 20m "Check open PRs"

# Recurring agent task
atlas cron add --cron "0 9 * * 1" --name weekly --agent rex "Write the weekly digest"

# Interval workflow
atlas cron add --every 1h --workflow examples/workflows/gmail_triage.yml

# Generic classify-then-summarize (pass items + questions as inputs)
atlas workflow run examples/workflows/decide_then_summarize.yml

atlas cron list
atlas cron status
atlas cron enable <id>
atlas cron disable <id>
atlas cron fire <id>
atlas cron rm <id>
atlas cron missed
```

## Config

Workflow YAML:

```yaml
workflow:
  trigger: 'cron "0 9 * * 1"'
```
