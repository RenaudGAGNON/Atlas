# EPIC-17 — Neo4j Decision Graph (P2-slice)

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-08](EPIC-08-memory-p1.md) |
| **Gems** | `atlas-memory`, `atlas-ports`, `atlas-cli`, `atlas-supervisor` |

## Objectif

Synchroniser les décisions structurées PG (`decisions`) vers un graphe Neo4j (nœuds Decision / Option / Project, arêtes CHOSE / REJECTED avec raisons). Interroger le graphe pour retrouver le *rationale* (« why postgres »), avec repli FTS PostgreSQL si Neo4j est indisponible.

## Périmètre livré

### Infra Docker

- Service `neo4j` (image `neo4j:5-community`) dans `docker/compose.memory.yml`, profil `optional`, healthcheck HTTP 7474.
- Variables : `NEO4J_URI`, `NEO4J_USER`, `NEO4J_PASSWORD` (défaut `neo4j/atlasdev`, min. 8 car. Neo4j 5).

### Modèle graphe

```text
(:Project {id}) <-[:IN_PROJECT]- (:Decision {id, summary, rationale, author, created_at})
(:Decision)-[:CHOSE]->(:Option {key, label})
(:Decision)-[:REJECTED {reason}]->(:Option {key, label})
```

### Port & adapters

- Port `Atlas::Ports::DecisionGraphStore` (`sync_decision`, `query_rationale`, `available?`).
- `Neo4jDecisionGraphAdapter` + `Neo4jHttpDriver` (API HTTP transactional).
- `DecisionGraphCypher` — construction MERGE / MATCH (testé unitairement).
- `NullDecisionGraphAdapter` quand `NEO4J_URI` absent.

### Use cases

- `SyncDecisionsToGraph` — liste les décisions PG par `project_id`, pousse vers Neo4j.
- `QueryDecisionsGraph` — Neo4j si reachable, sinon FTS PG (`DecisionsRepository#search`).

### CLI & hooks

- `atlas graph sync --project PROJECT_ID`
- `atlas graph query "why postgres" --project PROJECT_ID` → JSON `{ hits, source }`
- Sync automatique post-workflow si `NEO4J_URI` défini (`RunWorkflow#sync_decisions_graph!`).
- `atlas doctor` inclut Neo4j quand `NEO4J_URI` est défini.

## Hors scope

- Codegraph dans Neo4j (reste fichier JSON `.atlas/codegraph.json`)
- Admin React (UI opérateur Ruby : [EPIC-19](EPIC-19-admin-graphviz.md))
- Entraînement / inférence sur le graphe

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 17.1 | Docker Neo4j | `docker compose --profile optional up -d` démarre Neo4j healthy |
| 17.2 | Sync PG → Neo4j | `atlas graph sync --project agentai` retourne `synced > 0` |
| 17.3 | Query rationale | `atlas graph query "postgres" --project agentai` retourne rationale |
| 17.4 | Fallback PG | Neo4j down → query utilise FTS PG (`source: postgres`) |
| 17.5 | Doctor | `NEO4J_URI` set → check `neo4j` dans `atlas doctor` |

## Definition of Done (P2-slice)

- [x] Neo4j service Docker + healthcheck
- [x] Port `DecisionGraphStore` + adapter HTTP
- [x] Cypher builder + sync/query use cases
- [x] CLI `graph sync` / `graph query`
- [x] Fallback PG FTS
- [x] Specs unitaires (mock driver, cypher mapping)
- [x] Hook post-mission + doctor
- [x] Visualisation graphe HTML — [EPIC-19](EPIC-19-admin-graphviz.md)

## Démo

```bash
# Démarrer Neo4j (profil optional)
docker compose --profile optional up -d neo4j

export NEO4J_URI=bolt://localhost:7687
export NEO4J_USER=neo4j
export NEO4J_PASSWORD=atlasdev

# Sync décisions PG → graphe
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas graph sync --project agentai

# Query (Neo4j ou fallback PG)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas graph query "why postgres" --project agentai
```

## Références

- [EPIC-08 Memory P1](EPIC-08-memory-p1.md)
- [EPIC-16 Export trajectoires](EPIC-16-adapters-export.md)
