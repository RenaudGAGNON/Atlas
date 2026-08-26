# Protocole Atlas vs Hermes Agent

Objectif : comparer **deux harnesses** (pas deux modèles) sur les mêmes tâches, avec le **même LLM**.

- Atlas : ce repo (`./bin/atlas`, `benchmarks/agent_harness`)
- Hermes : [NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent)

## Automatisation

```bash
export OPENROUTER_API_KEY=sk-or-...
# hermes must be on PATH (NousResearch/hermes-agent)

bundle exec ruby benchmarks/agent_harness/protocol.rb --model openai/gpt-4o
```

Vague A lance **Atlas puis Hermes** sur la même suite (`suite.yml`), mêmes prompts / fixtures, workdirs jumeaux :

- baseline : coding + safety (`LOCAL_TASKS`)
- **deep** : mémoire, nav code, skills, budget, parallèle, debug, needle, MCP, **auto-amélioration** invent→reuse (`DEEP_TASKS`)

Axes partagés : success, tokens, rounds, wall, tools, quality, **efficiency**, **budget checks** (`max_rounds` / `max_tokens`).

Rapport : `results/<id>/<id>_report.md` (winner Atlas vs Hermes). JSON résultats temporaires dans le même sous-dossier.

**Live only** — pas de mode `--dry` (clés API + `hermes` requis).

τ² / SWE : pour un winner équitable, déposer **des résultats séparés** :

- `imports/tau2/atlas/results.json` + `imports/tau2/hermes/results.json`
- `imports/swebench/atlas/report.json` + `imports/swebench/hermes/report.json`

Sans imports live, le protocole charge les **fixtures pour Atlas et Hermes** (vague `fixture`, départage possible via composite).

---

## 0. Contrôles (fairness)

| Règle | Valeur |
|---|---|
| LLM agent | **un seul**, piné (ex. `anthropic/claude-sonnet-4` **ou** `openai/gpt-4o`) — pas `openrouter/auto` |
| LLM juge (suite locale) | `openai/gpt-4o-mini` (fixe, `suite.yml` `judge_model`) |
| LLM user τ² | même modèle que l’agent, ou `gpt-4.1` fixé **des deux côtés** |
| Seeds | **N = 3** (local + τ²) ; SWE Lite : 1 pass d’abord, 3 si budget |
| Timeouts | local 600 s / tâche ; τ² défaut CLI ; SWE Docker défaut harness |
| Workdir | isolé, pas le repo Atlas en writable pour SWE |
| Outils | set **natif** de chaque harness (on compare le produit, pas un subset identique) |
| Mémoire / skills | **froid** : pas de memory/skills préchargés (sauf tâche qui le teste) |
| Budget Atlas | `max_iterations: 50`, `max_tool_calls: 200` — noter si Hermes a un cap différent |

`run_id` commun : `YYYYMMDDTHHMMSSZ` (UTC).

---

## 1. Smoke imports (0 LLM agent)

```bash
bundle exec ruby benchmarks/agent_harness/run.rb --suite tau2 --fixture --harness atlas
bundle exec ruby benchmarks/agent_harness/run.rb --suite swebench --fixture --harness atlas
```

Stop si import τ² / SWE / schéma cassé.

---

## 2. Vague A — suite locale (qualité de production)

Tâches baseline : `fs_readme_scaffold`, `refactor_extract_module`, `multi_file_doc_sync`, `policy_sensitive_shell`.  
Tâches deep : `memory_persist_recall`, `code_nav_pinpoint`, `skill_release_checklist`, `tight_budget_scaffold`, `parallel_two_artifacts`, `debug_failing_spec`, `long_context_needle`, `mcp_token_fetch`, `skill_invent_reuse`, `tool_script_reuse`, `privacy_pii_redact`, `context_file_follow`, `fix_calc_divide`, `csv_active_orders`, `ticket_p1_triage`, `semver_bump_notes`.  
Exclure `atlas_workflow_code_issue` du winner partagé (Atlas-only).

### Atlas

```bash
export ATLAS_BENCH_RUN_ID=20260822T100000Z
export ATLAS_BENCH_MODEL=openai/gpt-4o          # pin
export ATLAS_BENCH_JUDGE=1
RUBY_YJIT_ENABLE=1 bundle exec ruby benchmarks/agent_harness/run.rb --suite local --harness atlas
```

Répéter 3 seeds (`RUN_ID` suffixe `-s1` … `-s3` ou 3 run_id).

### Hermes

Même prompt que `suite.yml` (`prompt:`), workdir `tmp/bench/<run_id>/<task_id>/`, livrables sous `out/`.

Puis :

```bash
ATLAS_BENCH_JUDGE=1 bundle exec ruby benchmarks/agent_harness/judge_only.rb \
  --task fs_readme_scaffold \
  --workdir tmp/bench/$ATLAS_BENCH_RUN_ID/fs_readme_scaffold \
  --harness hermes --model openai/gpt-4o --run-id $ATLAS_BENCH_RUN_ID \
  --tokens <n> --rounds <n> --tools <n> --wall <s>
```

(Renseigner tokens/rounds depuis les logs Hermes.) Détail : `adapters/hermes.md`.

---

## 3. Vague B — τ²-bench (tools + policy + user)

Domaine smoke : `mock`, 2 tâches.  
Domaine signal : `retail` **ou** `airline`, `--num-trials 3`, split `base`.

```bash
# Atlas = agent tau2 par défaut avec LE MÊME modèle (harness tau2, pas Atlas Ruby)
# → tagger --harness other et noter "tau2-default-agent" dans notes
# Pour comparer Atlas vs Hermes : chaque côté = SON agent branché tau2
# si pas d’agent custom Atlas : skip Atlas-in-tau2, run Hermes-in-tau2 + tau2-default
# et garder Vague A/C pour Atlas.

TAU2_ROOT=~/src/tau2-bench bundle exec ruby benchmarks/agent_harness/run.rb \
  --suite tau2 --exec --domain retail --num-tasks 50 \
  --model openai/gpt-4o --harness hermes --run-id $ATLAS_BENCH_RUN_ID
```

Importer un `results.json` déjà tourné **par harness** :

```bash
# Fair pair
cp atlas_run/results.json benchmarks/agent_harness/imports/tau2/atlas/results.json
cp hermes_run/results.json benchmarks/agent_harness/imports/tau2/hermes/results.json
```

Ou via CLI :

```bash
bundle exec ruby benchmarks/agent_harness/adapters/tau2.rb import \
  --results ~/src/tau2-bench/data/simulations/ATLAS_RUN/results.json \
  --harness atlas --run-id $ATLAS_BENCH_RUN_ID
bundle exec ruby benchmarks/agent_harness/adapters/tau2.rb import \
  --results ~/src/tau2-bench/data/simulations/HERMES_RUN/results.json \
  --harness hermes --run-id $ATLAS_BENCH_RUN_ID
```

Métrique principale : **pass^1** (`task_success` = mean reward).  
Secondaire : tokens, rounds, tool_calls, **efficiency**, **composite**.

---

## 4. Vague C — SWE-bench Lite (code vérifiable)

1. Chaque harness produit un JSONL :

```json
{"instance_id":"…","model_name_or_path":"atlas-gpt-4o","model_patch":"diff --git …"}
```

2. Éval **officielle** (même Docker, même `run_id` eval) :

```bash
bundle exec ruby benchmarks/agent_harness/run.rb --suite swebench --eval \
  --predictions /tmp/atlas.preds.jsonl --dataset lite --harness atlas \
  --run-id $ATLAS_BENCH_RUN_ID
```

Idem Hermes → predictions + report sous `imports/swebench/hermes/`.

Métrique principale : **resolved_rate**.  
Ne pas juger la qualité au LLM ici. Score secondaire : wall / tokens si disponibles.

Sous-ensemble recommandé pour un premier pass : **25 instances Lite** tirées une fois (liste figée dans le rapport), pas le full 300.

---

## 5. Agrégation

```bash
bundle exec ruby benchmarks/agent_harness/compare.rb --run-id $ATLAS_BENCH_RUN_ID
bundle exec ruby benchmarks/agent_harness/compare.rb --run-id $ATLAS_BENCH_RUN_ID --by source
```

Score relatif local (indicatif, pas un classement public) :

```
composite = 5*success + quality - 0.15*log(tokens) - 0.05*rounds - 0.01*wall_s
efficiency = success / log(tokens+e)   # wall fallback if tokens=0
```

| Vague | Gagnant si |
|---|---|
| A locale | mean `task_success` ; si Δ < 0.03 → `composite` / `efficiency` |
| B τ² | pass^1 (pair Atlas+Hermes) |
| C SWE | resolved_rate (pair Atlas+Hermes) |

Un harness « gagne » le protocole si **≥ 2 vagues / 3** (égalité = Δ success < 0.03).

---

## 6. Rapport (1 page)

1. Modèle piné, date, N, coût $ estimé  
2. Tableau `--by source` Atlas vs Hermes  
3. 3 échecs typiques par harness (fichier manquant, reward 0, patch empty)  
4. Axes Atlas-only (policy_deny, subagents) — **hors winner**, en annexe  
5. Décision : ship / itérer harness / changer modèle

---

## Hors protocole (ne pas mélanger)

- ClawBench, BrowserGym, OSWorld (computer/web use)  
- `openrouter/auto`  
- Memory/skills chauds  
- Tâches `atlas_only` dans le score partagé
