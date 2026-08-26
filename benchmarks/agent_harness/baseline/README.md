# RSI baseline scorecard

Reference metrics before EPIC-43 (bounded Self-Harness). Used by `ImprovementBridge` for proposal validation projections.

## Source

- Protocol run: `20260824T202239Z`
- Report: [`../results/20260824T202239Z_report.md`](../results/20260824T202239Z_report.md)
- Machine-readable: [`scorecard.json`](scorecard.json)

## Atlas wave A (pre-EPIC-43)

| Metric | Value |
|--------|-------|
| mean_success | 0.869 |
| mean_tokens | 56,785 |
| mean_composite | 9.86 |
| protocol_winner | hermes |

## Refresh

After a full protocol run:

```bash
bundle exec ruby benchmarks/agent_harness/protocol.rb --model openai/gpt-4o
cp benchmarks/agent_harness/results/{RUN_ID}/{RUN_ID}_report.json benchmarks/agent_harness/baseline/scorecard.json
```

Or extract `by_source` from the report into `scorecard.json` manually.
