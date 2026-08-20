# Atlas — Epics

Index des epics du plan Atlas Agent OS.

Le cœur produit est **Teams + Workflow**. BMAD n'est pas le moteur : c'est un template de la Team DEV (`review` / `on_reject` dans `code_issue`, ou mission `examples/missions/oauth.yml`).

**M1 et M2 sont atteints** (2026-08-18). **P2-slice 15–22 est clos** (même date). **P3-slice 23–25 est clos** (même date). Il ne reste plus de story P0/P1 ouverte dans le code ; le backlog ci-dessous est volontairement **P3 / hors scope produit** (secrets, GPU, SPA, flotte).

Suite de tests de référence : **232 examples, 0 failure** (2 pending : RSS opt-in, Qdrant live opt-in).

## Jalons

| Jalon | Epics | Statut | Critère |
|-------|-------|--------|---------|
| **M1** | EPIC-00 … EPIC-06, EPIC-13 | **Atteint** — 2026-08-18 | Workflow `code_issue`, checkpoint resume, Context Budget, `atlas chat` |
| **M2** | EPIC-07 … EPIC-12, EPIC-14 | **Atteint** — 2026-08-18 | Supervisor, Hindsight, validator/eval, router, Discord gateway, plugins, Teams |
| **P2-slice** | EPIC-15 … EPIC-22 | **Clos** — 2026-08-18 | Codegraph, MCP, adapters, Neo4j, export Atropos, admin Ruby, Swarm lite, Discord live-ready, early-stop |
| **P3-slice** | EPIC-23 … EPIC-25 | **Clos** — 2026-08-18 | Qdrant HTTP + RRF, summarize LLM opt-in, classifier router opt-in |
| **P3 / hors scope** | (pas d'epic ouvert) | **Backlog** | Voir [Reste à faire](#reste-à-faire) |

## Vue d'ensemble

| Epic | Titre | Phase | Jalon | Statut | Gem(s) | Dépend de |
|------|-------|-------|-------|--------|--------|-----------|
| [EPIC-00](EPIC-00-foundation.md) | Foundation & architecture | P0 | M1 | Done M1 | `atlas-types`, `atlas-ports`, `atlas-events` | — |
| [EPIC-01](EPIC-01-runtime.md) | Runtime core (FSM + providers) | P0 | M1 | Done M1 | `atlas-runtime` | EPIC-00 |
| [EPIC-02](EPIC-02-memory-p0.md) | Memory Fabric P0 | P0 | M1 | Done M1 | `atlas-memory` | EPIC-00 |
| [EPIC-03](EPIC-03-agent-os-p0.md) | Mission, DAG, Blackboard, Checkpoints | P0 | M1 | Done M1 | `atlas-mission` | EPIC-00, EPIC-01 |
| [EPIC-04](EPIC-04-context-budget.md) | Context Budget | P0 | M1 | Done M1 | `atlas-context` | EPIC-02, EPIC-03 |
| [EPIC-05](EPIC-05-tools-response.md) | Tools & Response DSL | P0 | M1 | Done M1 | `atlas-tools`, `atlas-response` | EPIC-00, EPIC-01 |
| [EPIC-06](EPIC-06-cli.md) | CLI surface | P0 | M1 | Done M1 | `atlas-cli` | EPIC-01…05 |
| [EPIC-07](EPIC-07-supervisor.md) | Supervisor (BMAD = template DEV) | P1 | M2 | Done M2 | `atlas-supervisor` | EPIC-03, EPIC-06, EPIC-14 |
| [EPIC-08](EPIC-08-memory-p1.md) | Memory P1 (Hindsight, Failure, Decisions) | P1 | M2 | Done M2 | `atlas-memory` | EPIC-02 |
| [EPIC-09](EPIC-09-quality.md) | Validator & Eval minimal | P1 | M2 | Done M2 | `atlas-validator`, `atlas-eval` | EPIC-05 |
| [EPIC-10](EPIC-10-router.md) | Model Router | P1 | M2 | Done M2 | `atlas-router` | EPIC-03 |
| [EPIC-11](EPIC-11-discord.md) | Discord gateway | P1 | M2 | Done M2 | `atlas-gateway` | EPIC-06 |
| [EPIC-12](EPIC-12-plugins.md) | Plugins hermes-fc & caveman | P1 | M2 | Done M2 | `atlas-plugins`, `atlas-plugin-hermes-fc`, `atlas-plugin-caveman` | EPIC-05, EPIC-01 |
| [EPIC-13](EPIC-13-workflow-engine.md) | Workflow Engine (YAML DAG) | P0 | M1 | Done M1 | `atlas-workflow` | EPIC-00 |
| [EPIC-14](EPIC-14-teams.md) | Teams config & métriques | P1 | M2 | Done M2 | `atlas-team` | EPIC-13 |
| [EPIC-15](EPIC-15-codegraph-mcp.md) | Codegraph + MCP plugin host | P2 | P2 | Done P2-slice | `atlas-plugin-codegraph`, `atlas-mcp` | EPIC-05, EPIC-12, EPIC-13 |
| [EPIC-16](EPIC-16-adapters-export.md) | Workflow adapters + trajectory export | P2 | P2 | Done P2-slice | `atlas-tools`, `atlas-supervisor`, `atlas-eval`, `atlas-cli` | EPIC-07, EPIC-09, EPIC-13 |
| [EPIC-17](EPIC-17-neo4j-decisions.md) | Neo4j decision graph | P2 | P2 | Done P2-slice | `atlas-memory`, `atlas-ports`, `atlas-cli` | EPIC-08 |
| [EPIC-18](EPIC-18-atropos-export.md) | Atropos export (no GPU) | P2 | P2 | Done P2-slice | `atlas-eval`, `atlas-cli` | EPIC-09, EPIC-16 |
| [EPIC-19](EPIC-19-admin-graphviz.md) | Graph viz + admin opérateur | P2 | P2 | Done P2-slice | `atlas-admin`, `atlas-memory`, `atlas-cli` | EPIC-17, EPIC-03 |
| [EPIC-20](EPIC-20-swarm-lite-webview.md) | Swarm lite + `web_view` | P2 | P2 | Done P2-slice | `atlas-swarm`, `atlas-response`, `atlas-admin`, `atlas-cli` | EPIC-07, EPIC-05, EPIC-19 |
| [EPIC-21](EPIC-21-hardening.md) | Hardening Discord + MCP HTTP + Swarm TTL | P2 | P2 | Done P2-slice | `atlas-gateway`, `atlas-mcp`, `atlas-swarm`, `atlas-cli` | EPIC-11, EPIC-15, EPIC-20 |
| [EPIC-22](EPIC-22-early-stop-compress.md) | Early stop + chat compress + embeddings | P2 | P2 | Done P2-slice | `atlas-workflow`, `atlas-eval`, `atlas-cli`, `atlas-memory` | EPIC-07, EPIC-04, EPIC-02 |
| [EPIC-23](EPIC-23-qdrant-http.md) | Qdrant HTTP + recall hybride RRF | P3 | P3 | Done P3-slice | `atlas-memory` | EPIC-02, EPIC-22 |
| [EPIC-24](EPIC-24-llm-summarize.md) | Summarize LLM optionnel | P3 | P3 | Done P3-slice | `atlas-context`, `atlas-supervisor`, `atlas-cli` | EPIC-04, EPIC-10, EPIC-22 |
| [EPIC-25](EPIC-25-router-classifier.md) | Classifier LLM opt-in | P3 | P3 | Done P3-slice | `atlas-router`, `atlas-supervisor` | EPIC-10 |

## Reste à faire

Aucune epic P0/P1/P2 ouverte. **P3-slice 23–25 est livré** (Qdrant HTTP, summarize/classifier opt-in). Le reste est **P3** (besoin d'un token, d'un GPU, d'une SPA, ou d'une flotte).

### P3 — nécessite secrets, GPU, ou un produit distinct

| Sujet | Pourquoi ce n'est pas fait | Prérequis |
|-------|----------------------------|-----------|
| **E2E Discord live** | Chemin live-ready livré (EPIC-11 + 21) ; pas de test CI sans bot | `DISCORD_BOT_TOKEN` + `DISCORD_APPLICATION_ID` + intents |
| **OAuth MCP interactif** | Bearer + rejet `:MCP_OAUTH_UNSUPPORTED` (EPIC-15/19) | Serveur d'autorisation OAuth (hors thèse Agent OS) |
| **Atropos GPU / boucle RL** | Export JSONL seulement (EPIC-18) | GPU + pipeline Atropos externe |
| **Admin React SPA** | UI opérateur Ruby/WEBrick volontaire (EPIC-19) | Décision produit de reprendre un clone Hermes Admin |
| **Swarm multi-hôtes / discovery** | Swarm lite same-host (EPIC-20/21) | UDP/mDNS ou bus multi-processus dédié |
| **API Gmail réelle** | Maildir fixture + stub live (EPIC-16) | OAuth Google |
| **Indexeurs codegraph polyglottes** | Ruby Ripper seulement (EPIC-15) | Parsers TS/Python/Go |
| **Planner LLM (DAG dynamique)** | DAG YAML validé par le moteur (EPIC-13) | Hors thèse « le moteur décide du processus » |
| **Telegram / Slack / voice** | Discord texte only (EPIC-11) | Surfaces messaging additionnelles |
| **OpenTelemetry** | JSON logs structurés | Stack obs dédiée |

### Stubs / limites connues (pas des epics)

| Zone | État actuel |
|------|-------------|
| Hindsight | Adapter HTTP + fallback Sequel ; pas de service Hindsight self-hosted dans Compose |
| Qdrant | Client HTTP points + RRF ; dégradation FTS si down ; live skip sauf `ATLAS_LIVE_QDRANT=1` |
| RuboCop | Offenses metrics préexistantes, non mass-corrigées |
| RSS 100 fibers | Spec pending sauf `ATLAS_STRICT_FIBER_RSS=1` |
| Reload tools | Redis PUB/SUB + clear registry ; pas un Zeitwerk unload complet |

### Prochaine action possible (si on force P3)

1. Checklist Discord live manuelle (token utilisateur) — pas de nouvelle gem
2. Client Qdrant live (`ATLAS_LIVE_QDRANT=1`) si le service Compose profile `optional` est up
3. Commit git du monorepo (jamais fait automatiquement)

## Gems livrées (24)

`atlas-types`, `atlas-ports`, `atlas-events`, `atlas-workflow`, `atlas-team`, `atlas-runtime`, `atlas-mission`, `atlas-supervisor`, `atlas-swarm`, `atlas-response`, `atlas-tools`, `atlas-memory`, `atlas-context`, `atlas-validator`, `atlas-eval`, `atlas-router`, `atlas-plugins`, `atlas-plugin-hermes-fc`, `atlas-plugin-caveman`, `atlas-plugin-codegraph`, `atlas-mcp`, `atlas-gateway`, `atlas-admin`, `atlas-cli`.

Toutes sont déclarées dans le `Gemfile` racine et dans `lib/tasks/architecture.rake`.

## Graphe de dépendances

```text
EPIC-00
  ├── EPIC-13 ── EPIC-14 ── EPIC-07
  ├── EPIC-01 ──┬── EPIC-05 ── EPIC-06 ──┬── EPIC-07
  │             │                         └── EPIC-11
  │             └── EPIC-03 ── EPIC-04
  │                      └── EPIC-10
  └── EPIC-02 ──┬── EPIC-04
                └── EPIC-08

EPIC-05 ── EPIC-09 ── EPIC-12 ── EPIC-15
EPIC-01 ── EPIC-12
EPIC-13 ── EPIC-15
EPIC-07 ── EPIC-16
EPIC-09 ── EPIC-16 ── EPIC-18
EPIC-08 ── EPIC-17 ── EPIC-19
EPIC-13 ── EPIC-16
EPIC-07 ── EPIC-20 ── EPIC-21
EPIC-05 ── EPIC-20
EPIC-19 ── EPIC-20
EPIC-07 ── EPIC-22
EPIC-04 ── EPIC-22
EPIC-02 ── EPIC-22
EPIC-11 ── EPIC-21
EPIC-15 ── EPIC-21
EPIC-02 ── EPIC-23
EPIC-22 ── EPIC-23
EPIC-04 ── EPIC-24
EPIC-10 ── EPIC-24
EPIC-22 ── EPIC-24
EPIC-10 ── EPIC-25
```

## Convention de nommage

- Fichiers : `EPIC-NN-<slug>.md`
- Stories : `NN.M` (ex. `3.4` = story 4 de l'EPIC-03)
- Branches Git suggérées : `epic/03-agent-os`, `epic/03-story-3.4-blackboard`
