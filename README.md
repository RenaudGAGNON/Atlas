# Atlas

Agent OS Ruby — orchestration déterministe au-dessus d'un runtime agent minimal.

Le cœur n'est pas BMAD : ce sont les **Teams** (`atlas-team`) et le **moteur de workflow** YAML (`atlas-workflow`). BMAD est un template de la Team DEV (sous-graphe `review` / `on_reject`, ou mission `examples/missions/oauth.yml`).

**M1 et M2 sont atteints** (2026-08-18). **P2-slice EPIC-15 … EPIC-22 est clos**. **P3-slice EPIC-23 … EPIC-25** (Qdrant HTTP, summarize LLM opt-in, classifier router opt-in) est clos. Backlog restant : [Reste à faire](docs/epics/README.md#reste-à-faire) (Discord live, OAuth MCP, Atropos GPU, Admin React, Swarm multi-hôtes).

## Documentation

- **Architecture hexagonale** : [`docs/architecture/hexagonal.md`](docs/architecture/hexagonal.md)
- **Epics** : [`docs/epics/README.md`](docs/epics/README.md)
- **Outils** : [`docs/tools.md`](docs/tools.md)
- **Plan mère** : `~/.cursor/plans/atlas_hermes_ruby_20a35629.plan.md`
- **Plan Teams + Workflow** : `~/.cursor/plans/teams_workflow_engine_overview_remplacer_bmad_comme_cœur_d'atlas_par_un_moteur_de_workflow_général_(_74e0b26c.plan.md`

## Prérequis

- **Ruby 4.0+** (`.ruby-version` → 4.0.1) avec **YJIT** activé
- **Bundler** 2.4+
- **Docker** & Docker Compose (PostgreSQL 16, Redis 7 ; Qdrant optionnel)

## Bootstrap

```bash
# Ruby (asdf example)
asdf install ruby 4.0.1
asdf local ruby 4.0.1

# Dependencies
bundle install

# Infra locale
cp .env.example .env
docker compose up -d
# Qdrant optionnel :
# docker compose --profile optional up -d

# Tests & lint
RUBY_YJIT_ENABLE=1 bundle exec rspec
bundle exec rubocop
bundle exec rake architecture:check
# équivalent : bin/architecture
```

### YJIT

Production et CI utilisent `RUBY_YJIT_ENABLE=1`. Vérification :

```bash
RUBY_YJIT_ENABLE=1 ruby -e "p RubyVM::YJIT.enabled?"
```

## Quickstart (M2)

Sans `DATABASE_URL`, les missions utilisent `~/.atlas/profiles/<name>/atlas.db` (SQLite). PostgreSQL/Redis via `docker compose up -d` restent recommandés.

```bash
bundle install
cp .env.example .env   # optional — without DATABASE_URL, SQLite profile DB is used

# Version + health (warns if Docker infra is down; exits 0)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas --version
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas doctor

# Team DEV workflow — tool handlers (git/fs/codegraph indexer).
# The repo must contain at least one commit (empty bare clones fail at git.push_commits).
REPO=$(mktemp -d)
git init "$REPO"
git -C "$REPO" config user.email "dev@atlas.local"
git -C "$REPO" config user.name "Atlas"
git -C "$REPO" commit --allow-empty -m init

ATLAS_INPUT_ISSUE_ID=42 \
ATLAS_INPUT_REPO_URL="$REPO" \
ATLAS_INPUT_BRANCH_PREFIX=issue/ \
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas workflow run examples/workflows/code_issue.yml --team dev

# Thor splits dotted keys in --input; use ATLAS_INPUT_* or --inputs-file:
# echo '{ "issue_id": "42", "repo_url": "/path/to/repo", "branch_prefix": "issue/" }' > /tmp/inputs.yml
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas workflow run examples/workflows/code_issue.yml --inputs-file /tmp/inputs.yml

# BMAD mission (Team DEV template) — persist then run via supervisor
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas mission start examples/missions/oauth.yml
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas mission run --file examples/missions/oauth.yml

# Quality + plugins + Discord pairing (no live token required)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas validate
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas validate --watch
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas plugins list
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway setup

# Resume a human workflow step (payload JSON)
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas mission approve MISSION_ID --step user_actions --payload '{"approved":true}'

# Gmail triage against the Maildir fixture (no Gmail API)
ATLAS_INPUT_MAILBOX_PATH="$(pwd)/examples/fixtures/mailbox" \
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas workflow run examples/workflows/gmail_triage.yml

# Marketing / observability loops (wait: 48h is short-circuited unless ATLAS_HONOR_WAIT=1)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas workflow run examples/workflows/content_publish_loop.yml --team marketing
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas workflow run examples/workflows/observability_feedback_loop.yml --team improvement

# Export trajectory JSONL (no RL training)
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas export trajectories --mission MISSION_ID

# Atropos-compatible export (export only — no GPU training)
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas export atropos --mission MISSION_ID --output /tmp/atropos.jsonl

# Neo4j decision graph (optional — docker compose --profile optional up -d neo4j)
# export NEO4J_URI=bolt://localhost:7687
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas graph sync --project agentai
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas graph query "why postgres" --project agentai
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas graph viz --project agentai --output /tmp/graph.html
# --open imprime le chemin (n'ouvre pas le navigateur)

# Operator UI (loopback only — not a Hermes Admin clone)
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas admin start
# http://127.0.0.1:3847/health
# http://127.0.0.1:3847/missions/:id/view

# Swarm lite (same-host / same-DB — no fleet discovery; stale agents cannot claim)
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas swarm register --role developer --team dev
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas swarm status

# Discord live-ready (requires DISCORD_BOT_TOKEN + DISCORD_APPLICATION_ID — never commit)
# Slash commands register on start when both env vars are set; CI stays green without them.
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway setup
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway start
# Mission notify: REDIS_URL + DISCORD_NOTIFY_CHANNEL while the gateway is running.

# Interactive chat REPL (mock provider + echo tool)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas chat
```

## Jalons

| Jalon | Epics | Statut |
|-------|-------|--------|
| **M1** | EPIC-00 … EPIC-06, EPIC-13 | Atteint — 2026-08-18 — workflow `code_issue`, checkpoint resume, Context Budget, `atlas chat` |
| **M2** | EPIC-07 … EPIC-12, EPIC-14 | Atteint — 2026-08-18 — Supervisor, Memory P1, validator/eval, router, Discord gateway, plugins, Teams |
| **P2** | EPIC-15 … EPIC-21 | En cours — 2026-08-18 — hardening Discord/MCP/Swarm livré ; reste E2E Discord live, OAuth interactif, Atropos GPU, Admin React, Swarm multi-hôtes |

## Structure monorepo

```text
gems/
  atlas-types/              # Result, IDs, enums, errors
  atlas-ports/              # Port protocols (RBS)
  atlas-events/             # Domain events JSON
  atlas-workflow/           # YAML DAG workflow engine (cœur)
  atlas-team/               # Teams + roles (dev / marketing / improvement)
  atlas-runtime/            # FSM, LLM streaming, tool loop
  atlas-mission/            # Mission persistence, blackboard, checkpoints
  atlas-supervisor/         # Orchestration workflow + mission (BMAD = template DEV)
  atlas-response/           # Typed tool/agent responses
  atlas-tools/              # Tool DSL, registry, workflow handlers
  atlas-memory/             # Memory Fabric P0/P1 (Hindsight, failures, decisions)
  atlas-context/            # Context Budget packing
  atlas-validator/          # Tool/plugin validation
  atlas-eval/               # Post-mission eval
  atlas-router/             # Heuristic model router
  atlas-plugins/            # Plugin registry + loader
  atlas-plugin-hermes-fc/   # Hermes function-calling format
  atlas-plugin-caveman/     # Context compression
  atlas-plugin-codegraph/   # Ruby codegraph indexer
  atlas-mcp/                # MCP stdio/HTTP host (`transport: http`, bearer ; OAuth interactif hors scope)
  atlas-admin/              # Operator UI loopback (WEBrick, pas un clone Hermes Admin)
  atlas-swarm/              # Swarm lite (registry + offer/claim + heartbeat TTL, pas de flotte)
  atlas-gateway/            # Discord gateway (subprocess, pairing, slash register optionnel)
  atlas-cli/                # Thor CLI
exe/atlas                   # binstub → Atlas::CLI.start
config/teams/               # Team YAML
config/roles/               # Role toolsets
config/gateway/             # Discord pairing template
config/mcp.yml              # MCP servers (bearer optionnel ; OAuth interactif hors scope)
examples/workflows/         # code_issue, gmail_triage, content_publish_loop, …
examples/fixtures/mailbox/  # Maildir fixture for gmail_triage
examples/missions/          # oauth.yml (BMAD template)
db/migrations/              # Sequel
docker/                     # compose.memory.yml
```

## Gems

| Gem | Rôle |
|-----|------|
| `atlas-types` | `Dry::Monads` Result, frozen IDs, enums, error hierarchy |
| `atlas-ports` | RBS-documented ports : MemoryStore, EventBus, LlmProvider, … |
| `atlas-events` | Events immutables (`TurnCompleted`, `TaskFailed`, …) |
| `atlas-workflow` | Moteur DAG YAML (steps tool / agent / human) |
| `atlas-team` | Teams, rôles, résolution du workflow par défaut |
| `atlas-runtime` | FSM agent, providers LLM, tool loop |
| `atlas-mission` | Persistence mission, blackboard, checkpoints |
| `atlas-supervisor` | Exécution unifiée workflow + mission |
| `atlas-response` | Réponses typées tools / agents |
| `atlas-tools` | DSL tools, registry, handlers workflow |
| `atlas-memory` | Recall/retain, Hindsight stub, failures, decisions |
| `atlas-context` | Context Budget (slots + packing) |
| `atlas-validator` | `atlas validate` — schema, secrets, capabilities |
| `atlas-eval` | Eval post-mission → Failure Memory |
| `atlas-router` | Routage heuristique rôle → modèle |
| `atlas-plugins` | Discovery + hooks plugins |
| `atlas-plugin-hermes-fc` | Format function calling Hermes |
| `atlas-plugin-caveman` | Compression metadata contexte |
| `atlas-plugin-codegraph` | Indexeur Ruby → `.atlas/codegraph.json` |
| `atlas-mcp` | Host MCP stdio/HTTP (`transport: http`, `tools` / `resources` / `prompts`, bearer optionnel) |
| `atlas-admin` | UI opérateur loopback (missions + graph viz HTML) — pas un clone Hermes Admin |
| `atlas-swarm` | Swarm lite : registry + offer/claim + heartbeat TTL same-DB (pas de discovery / flotte) |
| `atlas-gateway` | Discord (subprocess, pairing, slash commands, mission notify) |
| `atlas-cli` | Thor : chat, mission, workflow, doctor, validate, plugins, mcp, export, graph, admin, swarm, gateway |

Boundaries enforcees : `bin/architecture` / `bundle exec rake architecture:check` / CI.

## Epics

| Epic | Description | Jalon | Statut |
|------|-------------|-------|--------|
| [EPIC-00](docs/epics/EPIC-00-foundation.md) | Foundation & architecture | M1 | Done M1 |
| [EPIC-01](docs/epics/EPIC-01-runtime.md) | Runtime FSM + providers | M1 | Done M1 |
| [EPIC-02](docs/epics/EPIC-02-memory-p0.md) | Memory Fabric P0 | M1 | Done M1 |
| [EPIC-03](docs/epics/EPIC-03-agent-os-p0.md) | Mission, DAG, Blackboard, Checkpoints | M1 | Done M1 |
| [EPIC-04](docs/epics/EPIC-04-context-budget.md) | Context Budget | M1 | Done M1 |
| [EPIC-05](docs/epics/EPIC-05-tools-response.md) | Tools & Response DSL | M1 | Done M1 |
| [EPIC-06](docs/epics/EPIC-06-cli.md) | CLI | M1 | Done M1 |
| [EPIC-13](docs/epics/EPIC-13-workflow-engine.md) | Workflow Engine (YAML DAG) | M1 | Done M1 |
| [EPIC-07](docs/epics/EPIC-07-supervisor.md) | Supervisor (BMAD = template Team DEV) | M2 | Done M2 |
| [EPIC-08](docs/epics/EPIC-08-memory-p1.md) | Hindsight, Failure, Decisions | M2 | Done M2 |
| [EPIC-09](docs/epics/EPIC-09-quality.md) | Validator & Eval | M2 | Done M2 |
| [EPIC-10](docs/epics/EPIC-10-router.md) | Model Router | M2 | Done M2 |
| [EPIC-11](docs/epics/EPIC-11-discord.md) | Discord gateway | M2 | Done M2 |
| [EPIC-12](docs/epics/EPIC-12-plugins.md) | Plugins hermes-fc & caveman | M2 | Done M2 |
| [EPIC-14](docs/epics/EPIC-14-teams.md) | Teams config & métriques | M2 | Done M2 |
| [EPIC-15](docs/epics/EPIC-15-codegraph-mcp.md) | Codegraph + MCP plugin host | P2 | Done P2-slice |
| [EPIC-16](docs/epics/EPIC-16-adapters-export.md) | Workflow adapters + trajectory export | P2 | Done P2-slice |
| [EPIC-17](docs/epics/EPIC-17-neo4j-decisions.md) | Neo4j decision graph | P2 | Done P2-slice |
| [EPIC-18](docs/epics/EPIC-18-atropos-export.md) | Atropos export (no GPU) | P2 | Done P2-slice |
| [EPIC-19](docs/epics/EPIC-19-admin-graphviz.md) | Graph viz + admin opérateur | P2 | Done P2-slice |
| [EPIC-20](docs/epics/EPIC-20-swarm-lite-webview.md) | Swarm lite + ResponseDSL `web_view` | P2 | Done P2-slice |
| [EPIC-21](docs/epics/EPIC-21-hardening.md) | Hardening Discord + MCP HTTP + Swarm TTL | P2 | Done P2-slice |
