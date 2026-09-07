# Outils Atlas

Les 9 outils cœur (`Atlas::Tools::Core.register_all`, EPIC-05 + `skill`) sont le Core LLM. Les handlers workflow (`git.*`, `fs.*`, `codegraph.*`) sont distincts : steps YAML, pas des tools LLM. Vue d’ensemble : [`docs/architecture/hexagonal.md`](architecture/hexagonal.md).

## Outils cœur

| Tool | Capability | Paramètres | Rôle |
|------|------------|------------|------|
| `read_file` | `fs:read` | `path` (requis), `offset`, `limit` | Lit un fichier relatif au cwd, avec pagination optionnelle. |
| `write_file` | `fs:write` | `path`, `content` | Écrit un fichier. Refus (`TOOL_DENIED`) si le chemin sort du cwd. |
| `patch_file` | `fs:write`, `fs:read` | `path`, `patch` | Applique un diff unifié (implémentation minimale). |
| `grep` | `fs:read`, `shell:cwd` | `pattern`, `path` | Recherche via `rg` si présent, sinon `grep -rn`. |
| `shell` | `shell:exec` | `command` | Exécute une commande. Bloqué tant que le port d'approval ne retourne pas `true`. |
| `memory` | `memory:write`, `memory:read` | `action`, `content`, `query`, `scope` | `retain`/`write` ou `recall`/`read` via le port Memory. |
| `echo` | — | `message` | Debug / tests ; renvoie le message. |
| `todo` | — | `action`, `item` | Liste de tâches locale à la mission (`add` / `list` / `clear`). |
| `skill` | `memory:read` | `name` | Charge le body d'un SKILL.md on-demand. |

Outils d'orchestration (enregistrés par `Atlas::Supervisor::DelegationTools`, pas le core) :

| Tool | Rôle |
|------|------|
| `invoke_subagent` | Spawn un rôle sibling avec contexte isolé (workdir `shared` / `worktree` / `isolated`). |
| `route_to_role` | Transfère l'owner de session à un sibling. |
| `escalate_to_service` | Remonte vers l'orchestrateur d'un autre service (`config/org.yml`). |

Les définitions vivent chacune dans `gems/atlas-tools/lib/atlas/tools/core/<tool>.rb` (règle ≤ 150 LOC par fichier).

## Capabilities

```text
fs:read fs:write shell:exec shell:cwd
net:https memory:read memory:write
mcp:external
```

`ToolRegistry#dispatch` vérifie les capabilities avant `execute`. Un refus produit le code `TOOL_DENIED`.

## Multi-tool round (EPIC-44)

Quand le LLM renvoie **plusieurs** `tool_calls` dans une même réponse :

- OpenRouter / OpenAI : `parallel_tool_calls: true` dans le payload
- `ExecuteTools` parallélise (Async::Semaphore) sauf si :
  - `ATLAS_TOOLS_SEQUENTIAL=1` / `config/atlas.yml` `tools.sequential: true`
  - ou `policy.yml` `parallel_tools.deny_capabilities` matche une capability du round (défaut : `shell:exec` → round séquentiel)
- Concurrency : `ATLAS_TOOLS_CONCURRENCY` ou `config/atlas.yml` `tools.concurrency` (défaut 5)
- Cap de rounds LLM↔outils par tour : `ATLAS_MAX_TOOL_ROUNDS` ou `config/atlas.yml` `tools.max_rounds` (défaut 10)
- Observabilité : span `tool_round` + spans `tool` enfants ; `atlas trace session` affiche `tools=N names=…`

## Handlers workflow

Enregistrés par `Atlas::Tools::WorkflowHandlers.register_all` sur un `HandlerRegistry` (EPIC-13), utilisés par `examples/workflows/*.yml`.

| Handler | Rôle |
|---------|------|
| `fs.create_temp_workdir` | Crée un répertoire temporaire ; écrit `fs.workdir` sur le blackboard. |
| `fs.remove_workdir` | Supprime le workdir (step `always: true` de cleanup). |
| `git.clone` | Clone `inputs.repo_url` dans le workdir ; blackboard `git.repo_path`. |
| `git.create_branch` | Crée `branch_prefix` + `issue_id`. |
| `git.push_commits` | Stub de push : journalise les derniers commits. |
| `codegraph.index` | Indexe les fichiers Ruby du repo (classes / modules / méthodes) vers `.atlas/codegraph.json`. |
| `codegraph.query` | Lookup simple par nom dans le graphe indexé. |
| `gmail.connect` | Ouvre une mailbox fichier/Maildir (ou stub live si `GMAIL_*` sans `mailbox_path`). |
| `gmail.fetch_unread` | Lit les `.eml` de `new/` + `cur/`. |
| `mail.heuristic_filter` | Classe newsletter / invoice / ambiguous ; pose `decisions.needs_user_action`. |
| `marketing.publish` | Stub de publication ; JSON `marketing.publish` (predicted metrics). |
| `marketing.collect_metrics` | Stub de métriques réelles (après `wait: 48h` short-circuité). |
| `marketing.compare_predicted_vs_actual` | Delta + `metrics.underperform`. |
| `obs.ingest_logs_and_corrections` | Stub logs + corrections (alias `obs.ingest_logs`). |
| `obs.aggregate_token_costs` | Agrège un coût token déterministe. |
| `obs.export_trajectory_dataset` | JSONL sous `$ATLAS_HOME/export/trajectories/`. |

`codegraph.index` n'est plus un stub : l'indexeur (plugin `atlas-plugin-codegraph`, EPIC-15) parcourt le workdir, parse le Ruby (Ripper, repli regex) et écrit `{ nodes, edges }`.

Les tools MCP `mcp.resource` / `mcp.prompt` sont enregistrés par le host `atlas-mcp` (resources/list+read, prompts/list+get). OAuth MCP est hors scope.

## Response

Les tools renvoient `Atlas::Response` (`text` + `code`) : `:SUCCESS`, `:PARTIAL`, `:VALIDATION_FAILED`, `:TOOL_DENIED`, `:BUDGET_EXCEEDED`, `:INTERRUPTED`.

Renderers v1 : `CLIRenderer`, `LogRenderer` (JSON lines).
