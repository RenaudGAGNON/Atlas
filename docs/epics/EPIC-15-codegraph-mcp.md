# EPIC-15 — Codegraph + MCP plugin host

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-05](EPIC-05-tools-response.md), [EPIC-12](EPIC-12-plugins.md), [EPIC-13](EPIC-13-workflow-engine.md) |
| **Gems** | `atlas-plugin-codegraph`, `atlas-mcp` |

## Objectif

Remplacer le stub `codegraph.index` par un indexeur Ruby réel, et héberger des tools **et** resources / prompts MCP externes en **sous-processus stdio uniquement** (pas d'exécution in-process non fiable).

## Slice P2 (livré)

### Codegraph

- Plugin `atlas-plugin-codegraph` : walk du workdir, parse Ruby (Ripper, repli regex) pour classes / modules / méthodes.
- Graphe JSON `{ nodes, edges }` écrit dans `<root>/.atlas/codegraph.json` + blackboard `codegraph.path`.
- Handler `codegraph.query` : lookup par nom.
- Branché sur `examples/workflows/code_issue.yml` (step `index` déjà présent).
- `atlas plugins list` affiche `codegraph`.

### MCP host

- Gem `atlas-mcp` : lit `config/mcp.yml` (`command` + `args` ou `url` HTTP).
- JSON-RPC `initialize` + `tools/list` + `tools/call` + **`resources/list` + `resources/read`** + **`prompts/list` + `prompts/get`** (framing `Content-Length`).
- Tools découverts enregistrés dans `ToolRegistry` avec capability `mcp:external`.
- Surfaces Atlas : tools `mcp.resource` et `mcp.prompt`.
- `inject_prompts: true` (défaut) : le texte `prompts/get` est injecté dans le system prompt des steps `agent` (Supervisor).
- Isolation : subprocess only (stdio) ou HTTP JSON-RPC (`transport: http` + `url:` — [EPIC-21](EPIC-21-hardening.md)).
- Auth optionnelle : `auth: { type: bearer, token_env: MCP_TOKEN }` → header `Authorization`. Les serveurs OAuth interactifs sont rejetés (`:MCP_OAUTH_UNSUPPORTED`).
- CLI : `atlas mcp list`.

## Hors scope (OAuth interactif, Neo4j, suite P2)

- **OAuth MCP interactif** : dance d'autorisation (authorization_url / client_id) toujours hors scope. Atlas refuse l'enregistrement avec `:MCP_OAUTH_UNSUPPORTED`.
- **Bearer optionnel** : `auth: { type: bearer, token_env: MCP_TOKEN }` dans `config/mcp.yml` — header `Authorization` sur stdio (framing) et HTTP.
- Visualisation graphe → [EPIC-19](EPIC-19-admin-graphviz.md)
- Atropos / entraînement RL
- Admin React (remplacé par UI opérateur Ruby, EPIC-19)
- Discord live token
- Swarm discovery
- Indexation hors Ruby (JS, Python, …)

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 15.1 | Index Ruby | Fichier `class Widget; def draw; end` → nœud `Widget` + `draw` dans le JSON |
| 15.2 | Query | `codegraph.query` avec `name=Widget` retourne le nœud |
| 15.3 | Workflow | `code_issue` step `index` écrit `.atlas/codegraph.json` dans le clone |
| 15.4 | MCP list | Mock serveur stdio → `echo_mcp` découvert |
| 15.5 | MCP register | Tool MCP dispatchable, capability `mcp:external` |
| 15.6 | Isolation | Aucun `eval` / `load` du code serveur ; `spawn` stdio uniquement |
| 15.7 | Resources | Mock `resources/list` + `resources/read` via `mcp.resource` |
| 15.8 | Prompts | Mock `prompts/list` + `prompts/get` ; bundle injecté dans le system prompt |
| 15.9 | Bearer | `auth.token_env` → header `Authorization: Bearer` (stdio framing + HTTP) |
| 15.10 | OAuth reject | Serveur `auth.type: oauth` → `:MCP_OAUTH_UNSUPPORTED`, pas d'enregistrement |

## Definition of Done (P2-slice)

- [x] Indexeur réel (plus de stub `{ indexed: true }`)
- [x] `codegraph.query` handler
- [x] Host MCP stdio + spec mock server
- [x] `atlas plugins list` inclut codegraph
- [x] `atlas mcp list` (config vide = no-op)
- [x] MCP `resources/list` + `resources/read` (`mcp.resource`)
- [x] MCP `prompts/list` + `prompts/get` + injection system prompt
- [x] Bearer optionnel (`token_env`) + rejet OAuth interactif (`:MCP_OAUTH_UNSUPPORTED`)
- [ ] Backend Neo4j (voir EPIC-17)
- [ ] Serveur d'autorisation OAuth MCP / dance interactive

## Livré vs Restant

**Livré** : indexeur Ripper, query par nom, plugin gem, host MCP stdio **et HTTP JSON-RPC** (`transport: http`, tools + resources + prompts), capability `mcp:external`, CLI `mcp list`, injection prompts, bearer optionnel, rejet OAuth interactif.

**Restant** : dance OAuth interactive, indexeurs polyglottes — P3, [index](README.md#reste-à-faire).

## Références

- [EPIC-05 Tools](EPIC-05-tools-response.md)
- [EPIC-12 Plugins](EPIC-12-plugins.md)
- [EPIC-16 Adapters + export](EPIC-16-adapters-export.md)
- [EPIC-19 Admin + graph viz](EPIC-19-admin-graphviz.md)
- [docs/tools.md](../tools.md)
