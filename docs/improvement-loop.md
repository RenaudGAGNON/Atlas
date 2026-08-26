# Improvement loop (EPIC-40 + EPIC-43)

Boucle **observe → analyze → propose → validate → apply** pour optimiser Atlas sans mute silencieux du runtime.

## Flux

1. **Observe** — spans `session` / `agent` / `turn` / `llm_round` / `tool` / `subagent` / `orchestration`
2. **Analyze** — `SessionMetricsAggregator` + `CompositeImprovementAdvisor` (règles + weakness mining)
3. **Propose** — rows `improvement_proposals` (`proposed`)
4. **Validate** — `atlas improve validate ID` (benchmark projection via `ImprovementBridge`)
5. **Apply** — `atlas improve apply ID` (allowlist + adversary gate optionnelle)

Shadow : `ATLAS_IMPROVE_SHADOW=1` calcule l'apply sans écrire.

## CLI

```bash
atlas improve metrics SESSION_ID
atlas improve analyze SESSION_ID
atlas improve cluster SESSION_ID [--bench-run RUN_ID]
atlas improve validate PROPOSAL_ID
atlas improve list [--status proposed]
atlas improve show PROPOSAL_ID
atlas improve apply PROPOSAL_ID [--skip-adversary]
atlas improve reject PROPOSAL_ID
```

### Variables d'environnement

| Variable | Effet |
|----------|--------|
| `ATLAS_IMPROVE_SHADOW=1` | Apply simulé sans écriture config |
| `ATLAS_IMPROVE_LLM=1` | Enrichissement clusters / advisor via LLM |
| `ATLAS_IMPROVE_ADVERSARY=1` | Gate adversarial requise avant apply |

## Kinds allowlistés (apply)

| kind | Effet |
|------|--------|
| `router.downshift` | `config/router.yml` → `default_model` plus cheap |
| `packing.tighten_volatile` | `.atlas/overrides/packing.yml` (lu par `BuildContext`) |
| `org.reduce_subagent_depth` | `config/org.yml` → `max_subagent_depth` |
| `workflow.raise_early_stop` | `config/teams/improvement.yml` early_stop |
| `memory.promote_failure` | `FailureMemoryPipeline#promote_to_procedural` |
| `tool.promote` | Copie staging → `tools/`, registry `.atlas/promoted/registry.yml` |
| `plugin.enable` | Copie staging → `.atlas/plugins/` (boot suivant) |

`info.*` = informatif seulement (pas d'apply).

## Tool / Plugin Promotion (EPIC-46)

### Flux automatique (hook)

`write_file` vers `tools/` ou `.atlas/plugins/` → hook `post_tool_use` :
1. Copie en `.atlas/staging/`
2. Crée proposal `tool.promote` ou `plugin.enable`
3. Si `ATLAS_AUTO_VALIDATE_STAGING=1` → lance `PromotionValidator` immédiatement

### Validation locale (`PromotionValidator`)

| Check | Description |
|-------|-------------|
| syntax | `ruby -c` |
| spec | `spec.rb` / `rspec` si présent |
| quality | patterns interdits (`eval`, `system`, …) |
| performance | smoke `--help` si exécutable |
| review | revue déterministe (frozen_string, taille, …) |
| harness_projection | si `ATLAS_PROMOTE_LIVE_BENCH=1` |

### CLI staging

```bash
atlas improve list-staging [--status pending]
atlas improve validate-staging STAGING_ID
atlas improve validate PROPOSAL_ID   # tool.promote / plugin.enable
ATLAS_IMPROVE_ADVERSARY=1 atlas improve apply PROPOSAL_ID
```

### Variables

| Variable | Effet |
|----------|--------|
| `ATLAS_AUTO_VALIDATE_STAGING=1` | Validation auto post-écriture |
| `ATLAS_PROMOTE_LIVE_BENCH=1` | Projection harness live |
| `ATLAS_STAGING_TOOLS=1` | Affiche items pending dans le contexte (avertissement) |

Slot `skills` dans `BuildContext` — append les tools/plugins **promus** via `PromotedToolsCatalog`.

## Reflexion (EPIC-43)

Hook `session_end` (`config/hooks.yml`) écrit `.atlas/reflections/{role}/{session_id}.md`.
Le slot `reflections` de `BuildContext` injecte les 3 dernières notes du rôle courant.

## Validation benchmark

Baseline : [`benchmarks/agent_harness/baseline/scorecard.json`](../benchmarks/agent_harness/baseline/scorecard.json).

`validate` projette l'impact du proposal kind sur les métriques baseline et rejette si :
- `task_success` baisse > 1%
- tokens +20% sans gain qualité

## Règles advisor (seuils défaut)

- `cost_per_turn_est` ≥ 8000 et eval ≥ 0.7 → `router.downshift`
- `llm_tokens_est` ≥ 12000 → `packing.tighten_volatile`
- `subagent_count` ≥ 3 et eval < 0.85 → `org.reduce_subagent_depth`
- `tool_deny_rate` ≥ 0.3 → `info.high_tool_deny_rate`

## Workflow improvement

Handlers `obs.ingest_*` / `obs.aggregate_token_costs` appellent `ObservabilityBridge` quand le supervisor est chargé (RunWorkflow pose `Thread.current[:atlas_event_store]` / `:atlas_improve_db`).

Pour un **REX hebdomadaire → PR**, voir [weekly-rex.md](weekly-rex.md) (`atlas rex weekly`) — EPIC-41.
