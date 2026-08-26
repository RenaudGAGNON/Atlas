# EPIC-43 — Recursive Self-Improvement (bounded)

**Statut** : Done P3-slice — 2026-08-25

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-40](EPIC-40-improvement-loop.md), [EPIC-38](EPIC-38-tracing.md), [EPIC-28](EPIC-28-skills-context.md), [EPIC-34](EPIC-34-hooks.md), [EPIC-41](EPIC-41-weekly-rex.md) |
| **Gems** | `atlas-supervisor`, `atlas-cli`, `atlas-context`, `atlas-memory`, `atlas-runtime` |

## Objectif

Étendre EPIC-40 vers un **Self-Harness mesurable** : weakness mining sur traces, validation benchmark avant apply, réflexion post-session (Reflexion), gate adversarial — tout en restant **borné** et human-in-the-loop.

## Périmètre livré

### Phase 0 — Câblage
- `SessionEvalLoader` — charge eval depuis trajectories JSONL
- `analyze` / `ObservabilityBridge` passent `eval_report` + `failure_candidates`
- `ApplyProposal` reçoit `FailureMemoryPipeline` via CLI

### Phase 1 — Self-Harness
- `FailureClusterer` — clusters déterministes (+ LLM optionnel `ATLAS_IMPROVE_LLM=1`)
- `LlmWeaknessAdvisor` + `CompositeImprovementAdvisor`
- `AtlasAgentHarness::ImprovementBridge` — validation projetée avant apply
- CLI : `atlas improve cluster`, `atlas improve validate`
- Baseline RSI : `benchmarks/agent_harness/baseline/scorecard.json`

### Phase 2 — Reflexion
- Hook `session_end` → `.atlas/reflections/{role}/{session_id}.md`
- Slot `reflections` dans `BuildContext`
- Tâche harness `reflection_reuse`

### Phase 3 — Adversary gate
- Rôle `adversary` (read-only)
- `AdversaryGate` — `ATLAS_IMPROVE_ADVERSARY=1` avant apply
- `WeeklyActivityDigest` enrichi (clusters, proposals appliqués)

### Phase 4 — Observabilité RSI
- Métriques `rsi` dans rapport harness (`self_improve_efficiency`, `proposal_validation_rate`, `reflection_hit_rate`)

## CLI

```bash
atlas improve analyze SESSION_ID
atlas improve cluster SESSION_ID [--bench-run RUN_ID]
atlas improve validate PROPOSAL_ID
ATLAS_IMPROVE_ADVERSARY=1 atlas improve apply PROPOSAL_ID
ATLAS_IMPROVE_LLM=1 atlas improve analyze SESSION_ID
```

## Hors scope

- Auto-apply sans validation humaine
- Mutation `policy.yml` par le loop
- Self-play / fine-tuning modèle
- Open-ended RSI

## Docs

- [docs/improvement-loop.md](../improvement-loop.md)
- [benchmarks/agent_harness/baseline/README.md](../../benchmarks/agent_harness/baseline/README.md)
