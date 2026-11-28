# Architecture hexagonale Atlas

Atlas suit une **architecture hexagonale** (ports & adapters) par gem et par bounded context.
Le **cœur exécutable** (`Atlas::Boot` + `Tools::Core`) est stable ; les canaux et extensions passent par des **ports** et des gems `atlas-plugin-*`.

## Vue d'ensemble (état actuel)

```mermaid
flowchart TB
  subgraph surfaces [Surfaces]
    CLI[atlas-cli]
    GW[atlas-gateway Discord]
    WF[workflows / cron / mcp]
  end

  subgraph boot [Composition root]
    Boot["Atlas::Boot.for(surface:)"]
  end

  subgraph core [Core]
    Registry[ToolRegistry]
    CoreTools["Tools::Core — 12 tools"]
    Deleg[DelegationTools]
    Pipeline["DispatchPipeline\npre_hook → guardrails → PolicyGate → execute → post_hook"]
    Runtime[atlas-runtime FSM / RunTurn]
    Supervisor[atlas-supervisor]
  end

  subgraph plugins [Plugins livrés]
    Hermes[hermes-fc]
    Caveman[caveman]
    Codegraph[codegraph]
  end

  subgraph foundation [Foundation]
    Types[atlas-types]
    Ports[atlas-ports]
    Events[atlas-events]
  end

  surfaces --> Boot
  Boot --> Registry
  Boot --> CoreTools
  Boot --> Deleg
  Boot --> plugins
  Registry --> Pipeline
  Pipeline --> Runtime
  Supervisor --> Runtime
  CoreTools --> Ports
  plugins --> Ports
  Runtime --> foundation
```

`Atlas::Boot.for(surface:)` (`:cli` | `:gateway` | `:workflow` | `:cron` | `:mcp` | `:admin`) enregistre le Core, charge les plugins, branche MCP / hooks / roles, puis expose `registry`, `hook_runner`, `capability_context`, etc.

Surfaces d’exécution agent : voir [isolation-continuum.md](isolation-continuum.md) (PolicyGate + SandboxRunner + CredentialBroker).

La surface `:admin` alimente l’[Operator API](../operator-api.md) (`atlas-admin`) : REST `/v1`, SPA, chat Web (`WebChannelAdapter`), extensions `plugin.yaml admin:`.

## Couches

Chaque gem métier (`atlas-mission`, `atlas-runtime`, …) organise son code ainsi :

```text
lib/atlas/<context>/
├── domain/           # Entités, value objects, règles — ZERO dépendance infra
├── application/      # Use cases (1 classe = 1 intention)
└── infrastructure/   # Sequel, Redis, HTTP — implémentations concrètes des ports
```

### Règle de dépendance

```text
adapters (cli, gateway) → application → domain
infrastructure → implémente ports ← application
domain n'importe jamais infrastructure ni adapters
```

## Gems foundation (EPIC-00)

| Gem | Rôle | Peut importer |
|-----|------|---------------|
| `atlas-types` | Result, IDs, enums, errors | stdlib, dry-* |
| `atlas-ports` | Protocols RBS (MemoryStore, EventBus, ChannelAdapter, HookRunner, …) | `atlas-types` |
| `atlas-events` | Domain events immutables JSON | `atlas-types` |

## Core — outils LLM

Enregistrés par `Atlas::Tools::Core.register_all` dans `gems/atlas-tools/lib/atlas/tools/core/`.
Détail paramètres / codes réponse : [`docs/tools.md`](../tools.md).

| Tool | Capabilities | Rôle |
|------|--------------|------|
| `read_file` | `fs:read` | Lecture fichier (cwd), pagination `offset` / `limit` |
| `write_file` | `fs:write` | Écriture ; refuse hors cwd (`TOOL_DENIED`) |
| `patch_file` | `fs:write`, `fs:read` | Diff unifié minimal |
| `grep` | `fs:read`, `shell:cwd` | `rg` ou `grep -rn` |
| `shell` | `shell:exec` | Shell ; bloqué sans approval port |
| `memory` | `memory:write`, `memory:read` | `retain` / `recall` via port Memory |
| `echo` | — | Debug / tests |
| `todo` | — | Liste de tâches locale mission |
| `skill` | `memory:read` | Charge un `SKILL.md` on-demand |

Hors Core (même registry au boot si `register_delegation: true`) :

| Tool | Source | Rôle |
|------|--------|------|
| `invoke_subagent` | `Supervisor::DelegationTools` | Spawn rôle sibling |
| `route_to_role` | idem | Transfert owner de session |
| `escalate_to_service` | idem | Remonte vers un autre service (`config/org.yml`) |

Capabilities connues : `fs:read` `fs:write` `shell:exec` `shell:cwd` `net:https` `memory:read` `memory:write` `mcp:external`.

Chaîne d’exécution fixe (`DispatchPipeline`) — non contournable par un plugin :

```text
pre_hook → guardrails → PolicyGate → execute → post_hook
```

Les **handlers workflow** (`git.*`, `fs.*`, `gmail.*`, …) sont des steps YAML distincts, pas des tools LLM — voir [`docs/tools.md`](../tools.md#handlers-workflow).

## Plugins disponibles

Plateforme : [`docs/plugins.md`](../plugins.md) (EPIC-39). Discovery : `~/.atlas/plugins`, `.atlas/plugins`, gems `atlas-plugin-*`.

| Gem | Manifest `name` | Extension | Hooks / tools |
|-----|-----------------|-----------|---------------|
| `atlas-plugin-hermes-fc` | `hermes-fc` | Format function-calling Hermes (XML `<tools>` / `<tool_call>`) | `format_tools_for_prompt`, `parse_tool_calls` |
| `atlas-plugin-caveman` | `caveman` | Compression metadata tool results dans le contexte | `pre_llm_call`, `format_tool_result_for_context` |
| `atlas-plugin-codegraph` | `codegraph` | Index / query graphe Ruby → `.atlas/codegraph.json` | tools `codegraph.index`, `codegraph.query` |

Telegram / Slack / Teams **ne sont pas** bundlés : ajouter un canal = gem qui implémente `Ports::ChannelAdapter` (+ `ChannelAuth`) ; le Core ne change pas.

Ports multimédia gateway : `SpeechToText` (audio → texte), `VisionLanguage` (image → texte).

```bash
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas plugins list
```

## Enforcement

- `bin/architecture` ou `bundle exec rake architecture:check`
- CI : `.github/workflows/ci.yml`

Interdictions minimum :

- Aucune gem domain n'importe `atlas-cli`, `atlas-gateway` ou `atlas-swarm`
- `atlas-mission` ne dépend pas de `atlas-runtime` (inversion via ports)
- `atlas-swarm` n'est importé que par `atlas-cli` et `atlas-supervisor` (orchestration, pas domain)
- `atlas-plugin-*` ne patchent pas le kernel — hooks / tools via registry + ports

## Références

- [EPIC-00 Foundation](../epics/EPIC-00-foundation.md)
- [EPIC-05 Tools](../epics/EPIC-05-tools-response.md) · [docs/tools.md](../tools.md)
- [EPIC-12 Plugins](../epics/EPIC-12-plugins.md) · [EPIC-15 Codegraph](../epics/EPIC-15-codegraph-mcp.md) · [EPIC-39 Platform](../epics/EPIC-39-plugin-platform.md)
- [docs/plugins.md](../plugins.md) · [docs/hooks.md](../hooks.md)
- Plan mère §1 Architecture Ruby
