# Workflow `sdd_from_brief`

Pipeline SDD industrialisé dans Atlas : du brief (Linear / Discord / web) jusqu’au code, avec gates humaines.

## Flux

```text
collect_context
  → draft_study → [human] answer_study
  → draft_adrs → draft_architecture → [human] validate_architecture
  → write_docs
  → draft_plan → [human] validate_plan
  → implement → review → update_docs
```

| Step | Rôle | Artifact |
|------|------|----------|
| `collect_context` | architect | `artifacts.context` |
| `draft_study` | architect | `artifacts.study` |
| `answer_study` | human | `artifacts.study_answers` |
| `draft_adrs` | architect | `artifacts.adrs` |
| `draft_architecture` | architect | `artifacts.architecture_summary` |
| `validate_architecture` | human | `artifacts.architecture_validation` |
| `write_docs` | developer | `artifacts.docs_paths` |
| `draft_plan` | architect | `artifacts.implementation_plan` |
| `validate_plan` | human | `artifacts.plan_validation` |
| `implement` | developer | `artifacts.implementation` |
| `review` | reviewer | (retry `implement` max 2) |
| `update_docs` | developer | `artifacts.docs_updated` |

Templates : [`examples/sdd/`](../examples/sdd/).

Aligné sur le skill Cursor **sdd-pipeline** (cadrage → revue → Linear → `sdd-implement` → tests/audit → rétro).

## Lancer

```bash
# inputs-file recommandé
cat > /tmp/sdd_inputs.json <<'EOF'
{
  "brief": "Énoncé ou demande métier…",
  "linear_issue_id": "",
  "discord_thread_id": "",
  "repo_url": "/path/to/target/repo",
  "web_context_urls": []
}
EOF

RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas \
  workflow run examples/workflows/sdd_from_brief.yml --team dev \
  --inputs-file /tmp/sdd_inputs.json
```

Ou via `ATLAS_INPUT_BRIEF=...` (et autres `ATLAS_INPUT_*`).

Canal Discord : l’agent `architect` a un binding Discord ; le gateway peut déclencher une mission / discussion, puis ce workflow avec le brief collé en entrée.

## Approuver une gate humaine

Quand le run est en `waiting_human` :

```bash
./bin/atlas mission approve MISSION_ID \
  --step answer_study \
  --payload '{"approved": true, "answers": {"Q1": "..."}, "constraints": [], "non_scope": [], "impact_metrics": []}'
```

Même schéma pour `validate_architecture` et `validate_plan` (`approved` + `feedback`).

## Documentation produite

Après validation d’architecture, le developer écrit / met à jour :

- `docs/site/fonctionnel/` — besoin métier
- `docs/site/technique/` — solution technique et architecture

Skill Cursor **project-docs** pour le site Fumadocs multi-pages.

## Intégrations

| Source | Usage dans le flux |
|--------|--------------------|
| **Linear** | Contexte issue (`linear_issue_id`) ; EPICs/US au stage plan (MCP Linear côté Cursor / agent) |
| **Discord** | Brief / discussion (`discord_thread_id`) + binding architect |
| **Web** | URLs dans `web_context_urls` + recherche lors de `collect_context` |

Les handlers Linear/web dédiés côté Atlas restent optionnels : l’étape `collect_context` est un step **agent** qui utilise outils / MCP disponibles dans la session.
