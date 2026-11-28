# Atlas

**Agent OS en Ruby** — orchestration déterministe d’agents LLM, versionnable et opérable en production.

Atlas sépare clairement ce que le modèle *raisonne* de ce que le système *orchestre*. Les workflows sont déclarés en YAML (DAG), les équipes et rôles sont configurés en Git, et l’exécution est reprise, tracée et gouvernée hors du prompt.

## Pourquoi Atlas

Les chaînes de prompts et les agents « tout-en-un » atteignent vite leurs limites dès qu’il faut enchaîner outils, revue humaine, reprise après incident et politiques de sécurité.

Atlas traite l’orchestration multi-agents comme de l’**infra-as-code** :

- topologie et étapes **déclaratives** (YAML), versionnées avec le dépôt
- boucle LLM **bornée** à l’intérieur d’un step, pas entre les steps
- checkpoints, étapes humaines, policy gates et hooks
- architecture hexagonale (ports / adapters) pour rester testable et extensible

## Capacités

| Domaine | Ce que vous obtenez |
|---------|---------------------|
| **Workflows** | DAG YAML : steps `tool` / `agent` / `human`, branches, reprise |
| **Teams & agents** | Rôles, toolsets, souls, bindings de canaux |
| **Runtime** | FSM agent, providers LLM (OpenRouter / OpenAI), multi-tool rounds |
| **Mémoire** | Recall / retain, failure memory, graphe de décisions (Neo4j optionnel) |
| **Gouvernance** | Policy gate, guardrails, hooks de cycle de vie, redaction privacy |
| **Intégrations** | MCP (stdio / HTTP), gateway Discord, Operator API |
| **Observabilité** | Tracing, session logs, export de trajectoires |
| **Qualité** | Validateur, eval post-mission, harness de benchmark |

## Démarrage rapide

**Prérequis :** Ruby 4.0+ (YJIT recommandé), Bundler 2.4+, Docker (Postgres / Redis).

```bash
bin/setup --docker
# renseigner OPENROUTER_API_KEY dans .env
./bin/atlas doctor
./bin/atlas chat --team dev --as architect
```

Guide détaillé : [`docs/setup.md`](docs/setup.md).

Sans `DATABASE_URL`, Atlas utilise SQLite sous `~/.atlas/profiles/`. PostgreSQL et Redis restent recommandés pour un usage multi-session.

## Exemples

```bash
# Workflow Team DEV (handlers git / fs / codegraph)
REPO=$(mktemp -d)
git init "$REPO"
git -C "$REPO" config user.email "dev@atlas.local"
git -C "$REPO" config user.name "Atlas"
git -C "$REPO" commit --allow-empty -m init

ATLAS_INPUT_ISSUE_ID=42 \
ATLAS_INPUT_REPO_URL="$REPO" \
ATLAS_INPUT_BRANCH_PREFIX=issue/ \
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas \
  workflow run examples/workflows/code_issue.yml --team dev

# Mission, validation, chat
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas mission run --file examples/missions/oauth.yml
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas validate
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas chat

# SDD from brief (étude → ADR → archi HITL → docs → plan → code)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas \
  workflow run examples/workflows/sdd_from_brief.yml --team dev \
  --inputs-file /path/to/sdd_inputs.json
```

Autres surfaces CLI : `admin` (UI opérateur), `gateway` (Discord), `swarm`, `mcp`, `export`, `graph`.

Les entrées de workflow se passent via `ATLAS_INPUT_*` ou `--inputs-file`.

## Documentation

| | |
|--|--|
| Installation & ops | [`docs/setup.md`](docs/setup.md) |
| Architecture | [`docs/architecture/hexagonal.md`](docs/architecture/hexagonal.md) |
| Agents | [`docs/agents.md`](docs/agents.md) |
| SDD from brief | [`docs/sdd-from-brief.md`](docs/sdd-from-brief.md) |
| Outils | [`docs/tools.md`](docs/tools.md) |
| Hooks | [`docs/hooks.md`](docs/hooks.md) |
| Plugins & canaux | [`docs/plugins.md`](docs/plugins.md) |
| Operator API | [`docs/operator-api.md`](docs/operator-api.md) |
| Benchmarks | [`benchmarks/agent_harness/README.md`](benchmarks/agent_harness/README.md) |

## Architecture (aperçu)

Monorepo Ruby organisé en gems à frontières strictes (`bin/architecture`) :

```text
gems/
  atlas-workflow/     # moteur DAG YAML
  atlas-team/         # teams, rôles, agents
  atlas-runtime/      # FSM, LLM, tool loop
  atlas-supervisor/   # orchestration mission + workflow
  atlas-mission/      # persistance, blackboard, checkpoints
  atlas-memory/       # mémoire & décisions
  atlas-tools/        # DSL outils, policy, guardrails
  atlas-mcp/          # host MCP
  atlas-gateway/      # Discord
  atlas-admin/        # Operator API / UI
  atlas-cli/          # CLI Thor
  …                   # types, ports, events, context, plugins, …
exe/atlas
config/               # teams, roles, agents, hooks, mcp
examples/             # workflows & missions de référence
```

## Développement

```bash
bundle install
cp .env.example .env
docker compose up -d

RUBY_YJIT_ENABLE=1 bundle exec rspec
bundle exec rubocop
bundle exec rake architecture:check
```

Les builds de référence activent YJIT (`RUBY_YJIT_ENABLE=1`).

## Licence

MIT — voir le `atlas.gemspec`.
