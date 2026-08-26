# Agents Atlas

Un **agent** est une instance opérationnelle : rôle + team + soul + mémoire privée + bindings de canaux.

## Fichiers

```
config/agents/<id>.yml   # profil
config/agents/<id>.md    # soul (system prompt)
```

Exemple :

```yaml
agent:
  id: architect
  name: Architect
  role: architect
  team: dev
  soul_path: agents/architect.md
  memory_scope: agent:architect
  enabled: true
  bindings:
    - surface: discord
      channel_id: "123456789012345678"
    - surface: web
      channel_id: web-agent-architect
```

## Résolution runtime

1. Message arrive avec `(surface, channel_id)`
2. `AgentRegistry#resolve_binding` → agent si match
3. Sinon fallback `OrgRegistry#resolve_channel` (services `org.yml`)
4. Soul + `memory_scope` injectés dans `BuildContext` pour le tour

## Operator UI

SPA `#/agents` — CRUD, édition soul, bindings Discord/web, recherche/retain mémoire.

API : voir [EPIC-47](epics/EPIC-47-agents.md).

## Surfaces de binding

| surface | Exemple channel_id |
|---------|-------------------|
| `discord` | snowflake canal Discord |
| `web` | `web-agent-<id>` (chat Operator) |

D’autres surfaces (Slack, Telegram…) réutilisent le même schéma `{ surface, channel_id, meta }`.
