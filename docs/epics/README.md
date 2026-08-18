# Atlas — Epics

Index des epics du plan Atlas Agent OS.

Le cœur produit est **Teams + Workflow**. BMAD n'est pas le moteur : c'est un template de la Team DEV (`review` / `on_reject` dans `code_issue`, ou mission `examples/missions/oauth.yml`).

**M2 est atteint** (EPIC-00 → EPIC-14, 2026-08-18). P1 clos (EPIC-01/05/06 Done). **P2** : [EPIC-15](EPIC-15-codegraph-mcp.md) … [EPIC-19](EPIC-19-admin-graphviz.md) Done P2-slice ; [EPIC-20](EPIC-20-swarm-lite-webview.md) Done P2-slice (Swarm lite local + `web_view`). Reste : Discord live token, Atropos GPU training, OAuth MCP interactif, Admin React complet, Swarm multi-hôtes.

## Jalons

| Jalon | Epics | Statut | Critère |
|-------|-------|--------|---------|
| **M1** | EPIC-00 … EPIC-06, EPIC-13 | Atteint — 2026-08-18 | Workflow `code_issue` P0, checkpoint resume, Context Budget, `atlas chat` |
| **M2** | EPIC-07 … EPIC-12, EPIC-14 | Atteint — 2026-08-18 | Supervisor, Hindsight, validator/eval, router, Discord gateway, plugins, Teams |
| **P2** | EPIC-15 … EPIC-20 | En cours — 2026-08-18 | MCP bearer, adapters/export, Neo4j, Atropos export, graph viz + admin Ruby, Swarm lite + web_view ; reste Discord live, OAuth interactif, Atropos GPU, Admin React, Swarm multi-hôtes |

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
EPIC-07 ── EPIC-20
EPIC-05 ── EPIC-20
EPIC-19 ── EPIC-20
EPIC-15 ── (bearer slice ; OAuth interactif hors scope)
```

## Convention de nommage

- Fichiers : `EPIC-NN-<slug>.md`
- Stories : `NN.M` (ex. `3.4` = story 4 de l'EPIC-03)
- Branches Git suggérées : `epic/03-agent-os`, `epic/03-story-3.4-blackboard`
