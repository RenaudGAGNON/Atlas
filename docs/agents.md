# Agents Atlas

Un **agent** est une instance opérationnelle : rôle + team + soul + mémoire privée + bindings de canaux.

## Fichiers

```
config/agents/<id>.yml   # profil
config/agents/<id>.md    # soul (system prompt)
config/llm.yml           # providers + modèles (Operator → LLM)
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
  model: auto   # id dans config/llm.yml → llm.models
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
5. Modèle LLM : `thread.model` → `agent.model` → session `/model` → défaut router

## Configuration LLM (`config/llm.yml`)

Deux niveaux distincts :

| Niveau | Rôle | Exemple |
|--------|------|---------|
| **Provider** | Connexion HTTP (URL + clé API) | OpenRouter, Ollama local |
| **Modèle** | Preset référençable (`model: auto`) | `openrouter/auto` sur provider OpenRouter |

```yaml
llm:
  providers:
    openrouter:
      label: OpenRouter
      base_url: https://openrouter.ai/api/v1
      api_key_env: OPENROUTER_API_KEY
    ollama:
      label: Ollama (local)
      base_url: http://localhost:11434/v1
      api_key: ollama

  models:
    auto:
      label: OpenRouter — routage auto
      provider: openrouter
      model: openrouter/auto
    qwen-local:
      label: Qwen 7B
      provider: ollama
      model: qwen2.5:7b
```

**`openrouter/auto`** : fonctionnalité OpenRouter — leur routeur choisit le modèle automatiquement (ce n'est pas un modèle GPT/Claude fixe). Pour un modèle précis : `anthropic/claude-sonnet-4`, `openai/gpt-4o`, etc.

### Décision System One (local llama-server router)

Routeur local `http://127.0.0.1:8089/v1` :

| Preset | Model id | Usage |
|--------|----------|--------|
| `coder` | `codeer` (Qwen2.5 Coder) | chat / RunTurn |
| `jev-classifier` | `jev-classifier` (Laya) | `POST /v1/systemone` |

`config/decision.yml` (`api: systemone`) pilote Laya. Trois usages :

| Usage | Composant | Effet |
|-------|-----------|--------|
| Routeur LLM | `JevLikeClassifier` → `ResolveModel` | choisit `task_role` / `task_type` → modèle (`coder`…) |
| Avant RunTurn | `TurnGate` (gateway) | `run_turn` / `skip` / `stop` |
| Classif générique | tool / handler **`decide.batch`** | classe un lot d’items (mails, veille, tickets…) via questions Choice/Score/Noul ; filtre `keep_if` optionnel |

L’agent compose les questions ; **aucun module nommé mail/veille**. Exemples :

- Inbox : `gmail.fetch_unread` → `decide.batch` (importance / keep) → synthèse sur `kept`
- Veille techno : collecter des items → `decide.batch` (relevance / keep) → synthèse

Workflow générique : `examples/workflows/decide_then_summarize.yml`.

Pipeline SDD (étude Q&A → ADR → archi HITL → docs → plan → code) : [`examples/workflows/sdd_from_brief.yml`](../examples/workflows/sdd_from_brief.yml) — voir [`docs/sdd-from-brief.md`](sdd-from-brief.md).

API : `SystemOneEngine` (natif), `DecideBatch`, `JevLikeEngine` (chat JSON).

Édition : Operator UI **#/llm** ou `GET/PUT /v1/llm`.

## Operator UI

SPA `#/agents` — CRUD, édition soul, **modèle LLM**, bindings Discord/web, recherche/retain mémoire.

API : voir [EPIC-47](epics/EPIC-47-agents.md).

## Surfaces de binding

| surface | Exemple channel_id |
|---------|-------------------|
| `discord` | snowflake canal Discord |
| `web` | `web-agent-<id>` (chat Operator) |

D’autres surfaces (Slack, Telegram…) réutilisent le même schéma `{ surface, channel_id, meta }`.
