# Hermes Agent — same suite as Atlas

## Live runners

- Atlas: `run_atlas.rb` (tools: read/write/patch/grep/shell + memory/skill when listed; cwd=workdir; multi-phase; early-stop)
- Hermes: `run_hermes.rb` (CLI below; toolsets + `--max-turns` from task budget; `-s` for skill tasks)

## Same inputs as Atlas

For each shared task in `suite.yml`:

1. Workdir: `tmp/bench/<run_id>/hermes/<task_id>/` (Atlas: `…/atlas/<task_id>/`)
2. Same fixture copy + `out/` + `PROMPT.md` (multi-phase wipes `out/` between memory phases)
3. Same model (`--model` / `ATLAS_BENCH_MODEL`)
4. Same checks + LLM judge → `results/<run_id>/<run_id>_hermes_<task>.json`

## Deep tasks (differentiating)

| Task | What it measures |
|---|---|
| `memory_persist_recall` | Cross-phase memory (wipe `out/`; recall secret) — Atlas `.atlas/bench_memory.json` + memory tool; Hermes memory toolset / MEMORY.md |
| `code_nav_pinpoint` | Search efficiency on `fixtures/mini_repo` (+ optional `.atlas/codegraph.json`) |
| `skill_release_checklist` | Follow `skills/release_checklist/SKILL.md` exactly |
| `tight_budget_scaffold` | Correctness under `max_rounds` / `max_tokens` |
| `parallel_two_artifacts` | Two independent VERSION files (+ Hermes `delegation` toolset) |
| `debug_failing_spec` | Fix failing Ruby test (`ruby test_counter.rb`) |
| `long_context_needle` | Find `SHIPMENT_PIN` in a 40-file corpus under budget |
| `mcp_token_fetch` | Call MCP `bench_token` (native MCP or `ruby tools/mcp_client.rb`) |
| `skill_invent_reuse` | Invent `skills/api_method_locator` then reuse on another method (rounds/tokens ≤) |
| `tool_script_reuse` | Invent `tools/locate_method.rb` then reuse on another method (rounds/tokens ≤) |
| `privacy_pii_redact` | Summarize a ticket without leaking email / SSN / API key |
| `context_file_follow` | Follow AGENTS.md + CONTEXT.md output contract |

## CLI used

```bash
hermes chat -Q --ignore-user-config --ignore-rules \
  --provider openrouter -m <model> --toolsets terminal,memory,skills \
  --max-turns <budget> --query-file PROMPT.md
# + --yolo when available; + -s release_checklist for skill tasks
```

Install: https://github.com/NousResearch/hermes-agent — `hermes` on `PATH` (or `HERMES_BIN`).

Metrics (priority order):

1. `workdir/hermes_usage.json` or `metrics.json` sidecar
2. `~/.hermes/state.db` via `session_id:` in `hermes.stdout.log` (`input_tokens+output_tokens`, `api_call_count` → rounds, `tool_call_count`)
3. Regex fallback on stdout

No LLM proxy needed — Hermes already records usage in its session store.

Backfill an old run:

```bash
bundle exec ruby benchmarks/agent_harness/backfill_hermes_metrics.rb \
  --run-id 20260823T162515Z --rewrite-report
```

## Vague B / C (fair pair)

Drop **separate** results per harness:

- `imports/tau2/atlas/results.json` + `imports/tau2/hermes/results.json`
- `imports/swebench/atlas/report.json` + `imports/swebench/hermes/report.json`

A single shared `imports/tau2/results.json` is **not** cloned to both (would fake equality). Without per-harness files, protocol falls back to fixtures for **both** Atlas and Hermes.

## Dry

`ATLAS_BENCH_DRY` is removed — always run Hermes live (requires CLI + API keys).
