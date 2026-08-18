# EPIC-19 — Graph viz + Admin opérateur (P2-slice)

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 3 jours |
| **Dépend de** | [EPIC-17](EPIC-17-neo4j-decisions.md), [EPIC-03](EPIC-03-agent-os-p0.md), [EPIC-06](EPIC-06-cli.md) |
| **Gems** | `atlas-admin`, `atlas-memory`, `atlas-cli`, `atlas-mission` |

## Objectif

Compléter le leftover visualisation d'EPIC-17 (HTML autonome, pas de SPA) et offrir une **UI opérateur interne** en Ruby/HTTP — **pas** un clone de l'Admin Hermes React.

## Périmètre livré

### Graph viz (complète EPIC-17)

- Use case `ExportDecisionGraph` : nœuds/arêtes depuis Neo4j si disponible, sinon décisions PG/SQLite.
- `RenderDecisionGraphHtml` : fichier HTML autonome (SVG, sans React/Vite, sans CDN requis).
- CLI : `atlas graph viz --project PROJECT_ID [--output PATH] [--open]`
- `--open` **affiche uniquement le chemin** du HTML (aucun navigateur lancé — les tests restent headless).

### Admin opérateur (`atlas-admin`)

Petite surface HTTP Rack + WEBrick (Ruby 4 + Async déjà présents ailleurs ; Falcon trop lourd pour ce slice).

- Bind **127.0.0.1:3847** par défaut (loopback, pas d'hypothèse internet public).
- CLI : `atlas admin start [--bind 127.0.0.1] [--port 3847] [--profile NAME]`
- Routes :
  - `GET /health`
  - `GET /missions` — liste PG/SQLite (`atlas-mission`)
  - `GET /missions/:id` — statut + blackboard JSON
  - `GET /graph/:project` — JSON nœuds/arêtes (`ExportDecisionGraph`)
  - `GET /graph/:project/view` — HTML de visualisation

Ce n'est **pas** un produit Admin React (pas de Vite, pas de dashboard multi-tenant, pas d'auth publique).

## Hors scope

- SPA React / Hermes Admin clone
- Exposition publique / TLS / authentification HTTP
- Swarm fleet multi-hôtes, Atropos GPU, Discord live E2E
- Dance OAuth MCP (voir [EPIC-15](EPIC-15-codegraph-mcp.md) slice bearer)

`web_view` mission HTML : [EPIC-20](EPIC-20-swarm-lite-webview.md). Swarm lite (same-host) : même epic.

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 19.1 | Graph HTML | Fixture décisions → HTML contient les labels de nœuds |
| 19.2 | CLI viz | `atlas graph viz --project P` écrit un `.html` ; `--open` imprime le chemin |
| 19.3 | Fallback PG | Sans Neo4j, le graphe est construit depuis `decisions` |
| 19.4 | Health | `GET /health` → 200 JSON |
| 19.5 | Missions | `GET /missions` et `GET /missions/:id` lisent PG/SQLite |
| 19.6 | Graph API | `GET /graph/:project` JSON ; `/view` sert le HTML |
| 19.7 | Loopback | Bind défaut `127.0.0.1:3847` |

## Definition of Done (P2-slice)

- [x] `ExportDecisionGraph` + rendu HTML SVG
- [x] CLI `atlas graph viz` (+ `--open` = chemin seulement)
- [x] Gem `atlas-admin` + `atlas admin start`
- [x] Specs Rack in-process + fixture labels
- [x] Doc : UI opérateur interne, pas un clone Hermes Admin
- [ ] Admin React / surface publique

## Démo

```bash
# Visualisation graphe (Neo4j ou fallback décisions PG/SQLite)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas graph viz --project agentai --output /tmp/graph.html
# --open imprime le chemin ; ouvrir manuellement si besoin :
# xdg-open /tmp/graph.html

# UI opérateur (loopback uniquement)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas admin start
# http://127.0.0.1:3847/health
# http://127.0.0.1:3847/missions
# http://127.0.0.1:3847/graph/agentai/view
```

## Références

- [EPIC-17 Neo4j decisions](EPIC-17-neo4j-decisions.md)
- [EPIC-03 Mission](EPIC-03-agent-os-p0.md)
- [EPIC-06 CLI](EPIC-06-cli.md)
