# EPIC-47 — First-class Agents (soul, memory, bindings)

**Statut** : Done P3-slice — 2026-08-26

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-14](EPIC-14-teams.md), [EPIC-11](EPIC-11-discord.md), [EPIC-08](EPIC-08-memory-p1.md), [EPIC-19](EPIC-19-admin-graphviz.md) |
| **Gems** | `atlas-team`, `atlas-gateway`, `atlas-admin`, `atlas-context`, `atlas-supervisor` |

## Objectif

Introduire une entité **Agent** persistée (YAML) avec :
- **Soul** dédiée (`config/agents/<id>.md`)
- **Mémoire** scopée `agent:<id>`
- **Bindings** multi-surface (`discord`, `web`, …) → channel_id

## Périmètre livré

### Modèle
- `AgentDefinition` + `AgentRegistry` (`config/agents/*.yml`)
- Seeds : `architect`, `rex`

### Runtime
- `OrgSessionResolver` résout d’abord les bindings agent, sinon `org.yml` services
- `HandleMessage` injecte soul + memory_scope via thread-locals
- Gateway Discord + Admin ChatBridge branchés
- `BuildContext` accepte `system_prompt` Proc

### Operator API
```
GET    /v1/agents
GET    /v1/agents/:id
POST   /v1/agents
PUT    /v1/agents/:id
DELETE /v1/agents/:id
POST   /v1/agents/:id/bindings
DELETE /v1/agents/:id/bindings
GET    /v1/agents/:id/memory?q=
POST   /v1/agents/:id/memory
```

### SPA
- Menu **Agents** : liste, création, édition soul, bindings, mémoire
- Chat : sélecteur `agent:<id>` (channel `web-agent-<id>` + auto-bind)

## Hors scope
- Agents multi-tenant cloud / sync remote
- Binding Slack/Telegram (structure prête : `surface` libre)
- Mutation live du ToolRegistry par agent

## Docs
- [docs/agents.md](../agents.md)
