# EPIC-20 — Swarm lite + ResponseDSL `web_view` (P2-slice)

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 3 jours |
| **Dépend de** | [EPIC-07](EPIC-07-supervisor.md), [EPIC-05](EPIC-05-tools-response.md), [EPIC-19](EPIC-19-admin-graphviz.md), [EPIC-03](EPIC-03-agent-os-p0.md) |
| **Gems** | `atlas-swarm`, `atlas-response`, `atlas-admin`, `atlas-cli`, `atlas-supervisor` |

## Objectif

Livrer le prochain slice P2 **utile sans secrets ni GPU** :

1. **Swarm lite** — registre + offer/claim **in-process / même base** (SQLite ou PG). Pas une flotte.
2. **`web_view`** — leftover EPIC-05, consommé par l'Admin Ruby (`GET /missions/:id/view`).

## Périmètre livré

### Phase A — Swarm lite (hôte unique)

Gem `atlas-swarm` (acyclique : domain gems **n'importent pas** swarm ; CLI et supervisor **peuvent**).

- `AgentRegistry` (PG/SQLite) : instances locales (`role`, `team`, `status`, `last_heartbeat`, `host`, `pid`).
- `TaskOffer` / claim atomique : le supervisor offre un step à un rôle enregistré ; une autre fiber/process **sur la même DB** peut claim.
- Bus : Blackboard (`section: swarm`) + `runtime_events` ; pub/sub Redis optionnel `atlas:swarm:<mission_id>` si `REDIS_URL` est défini.
- CLI :
  - `atlas swarm status`
  - `atlas swarm register --role developer --team dev`
- Spec : deux agents logiques claiment les steps séquentiels d'un petit DAG **sans deadlock**.

### Phase B — ResponseDSL `web_view`

- `Atlas::Response.web_view(html_or_path:)` — HTML inline ou chemin de fichier.
- L'objet Response expose `kind == :web_view`.
- Admin : `GET /missions/:id/view` rend blackboard + table des steps (HTML), via `Atlas::Admin::MissionView` + le helper `web_view`.

Heartbeat TTL (agents stale, claim refusé) : [EPIC-21](EPIC-21-hardening.md). Toujours **same-host / shared DB**.

## Hors scope (toujours)

- **Pas** de discovery réseau, **pas** de registry flotte multi-hôtes, **pas** de clone swarmclaw.
- Discord live E2E (token), Atropos GPU / boucle RL, OAuth MCP interactif, Admin React/Vite.

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 20.1 | Registry local | `register` persiste rôle/team/heartbeat (SQLite ou PG) |
| 20.2 | Offer / claim | Supervisor offre un step ; claim atomique par rôle |
| 20.3 | DAG sans deadlock | Deux agents claiment `design` → `implement` sans blocage |
| 20.4 | Bus | Événements blackboard + `runtime_events` ; canal Redis optionnel |
| 20.5 | CLI | `atlas swarm status` / `register --role --team` |
| 20.6 | `web_view` | `Response.kind == :web_view` |
| 20.7 | Admin HTML | `GET /missions/:id/view` contient blackboard + table steps |

## CLI

```bash
# Enregistre une instance locale (heartbeat DB, pas de discovery)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas swarm register --role developer --team dev

# Agents + offres (même profil / même DB)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas swarm status

# HTML mission (loopback admin)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas admin start
# http://127.0.0.1:3847/missions/:id/view
```

## Boundaries

```text
atlas-cli, atlas-supervisor → atlas-swarm → atlas-types, atlas-ports, atlas-mission
domain gems (runtime, mission, response, tools, …) ↛ atlas-swarm
```

Enforce : `bundle exec rake architecture:check`.

## Definition of Done (P2-slice)

- [x] Gem `atlas-swarm` + tables `swarm_agents` / `swarm_task_offers`
- [x] Offer/claim + spec DAG deux agents
- [x] CLI `atlas swarm status|register`
- [x] `Atlas::Response.web_view` + `GET /missions/:id/view`
- [x] Doc : lite ≠ flotte, pas de swarmclaw
- [ ] Discovery multi-hôtes / fleet registry
- [ ] Discord live, Atropos GPU, OAuth interactif, Admin React

## Références

- [EPIC-07 Supervisor](EPIC-07-supervisor.md)
- [EPIC-05 Tools & Response](EPIC-05-tools-response.md)
- [EPIC-19 Admin](EPIC-19-admin-graphviz.md)
