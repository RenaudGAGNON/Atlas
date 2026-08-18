# EPIC-05 — Tools & Response DSL

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-00](EPIC-00-foundation.md), [EPIC-01](EPIC-01-runtime.md) |
| **Bloque** | EPIC-06, EPIC-09, EPIC-12 |
| **Gems** | `atlas-tools`, `atlas-response` |

## Objectif

Outils déclaratifs (Tool DSL), registry explicite, capabilities, réponses typées `text` + `code`.

## Tool DSL

```ruby
Atlas.tool :read_file do
  description "Read file contents"
  capability %i[fs:read]

  params do
    required :path, String
    optional :offset, Integer
    optional :limit, Integer
  end

  execute do |path:, **ctx|
    # ctx = ExecutionContext (fiber-local)
    content = ctx.fs.read(path)
    Atlas::Response.text(content)
  end
end
```

- **dry-schema** → JSON schema for LLM
- Registration **explicit** at boot (Zeitwerk load + `register` call)
- No import-time side effects hidden

## 8 outils coeur P0

Documentés dans [`docs/tools.md`](../tools.md).

| Tool | Capability | Notes |
|------|------------|-------|
| `read_file` | fs:read | offset/limit |
| `write_file` | fs:write | approval if outside cwd |
| `patch_file` | fs:write | unified diff |
| `grep` | fs:read, shell:cwd | ripgrep wrapper |
| `shell` | shell:exec | approval dangerous |
| `memory` | memory:write | delegates EPIC-02 |
| `echo` | — | debug / test |
| `todo` | — | mission-local task list |

Fichiers : `gems/atlas-tools/lib/atlas/tools/core/<tool>.rb` (un fichier par tool, ≤ 150 LOC).

## Capabilities

```ruby
CAPABILITIES = %i[
  fs:read fs:write shell:exec shell:cwd
  net:https memory:read memory:write
  mcp:external
]
```

Policy checked in `ToolRegistry#dispatch` before execute. `mcp:external` est ajouté pour le host MCP (EPIC-15).

## Response DSL (v1)

```ruby
Atlas::Response.build do |r|
  r.text "Done."
  r.code :SUCCESS, details: { lines: 42 }
end
```

Renderers :

- `Atlas::Response::CLIRenderer`
- `Atlas::Response::LogRenderer` (JSON lines)

**Hors scope v1** : image, audio renderers. `web_view` → [EPIC-20](EPIC-20-swarm-lite-webview.md) (P2-slice).

## Response codes

`:SUCCESS`, `:PARTIAL`, `:VALIDATION_FAILED`, `:TOOL_DENIED`, `:BUDGET_EXCEEDED`, `:INTERRUPTED`

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 5.1 | DSL + JSON schema | Schema matches dry-schema definition |
| 5.2 | Registry + capabilities | Denied → `TOOL_DENIED` |
| 5.3 | 8 tools integration | Each tool spec `:integration` |
| 5.4 | Response renderers | CLI output human-readable |
| 5.5 | Shell approval port | Blocks until callback returns true |
| 5.6 | Parallel dispatch | Wired to EPIC-01 ExecuteTools |

## Definition of Done

- [x] ToolRegistry port + in-memory fake
- [x] All 8 tools documented in `docs/tools.md`
- [x] No tool file > 150 LOC (`core.rb` ne fait plus que `register_all`)

## Livré vs Restant

**Livré** : Tool DSL, registry, capabilities, 8 outils cœur, ResponseDSL `text`+`code`, handlers workflow `git.*` / `fs.*` / `codegraph.*`, `docs/tools.md`.

**Restant** : rien P0. MCP tools → [EPIC-15](EPIC-15-codegraph-mcp.md). `web_view` → [EPIC-20](EPIC-20-swarm-lite-webview.md).

## Hors scope

- MCP tools (P2 / EPIC-15)
- Plugin tools (EPIC-12)
- Ruby::Box sandbox (subprocess P1)

## Références

- [EPIC-01 Runtime](EPIC-01-runtime.md)
- [EPIC-09 Quality](EPIC-09-quality.md)
- [EPIC-12 Plugins](EPIC-12-plugins.md)
- [EPIC-15 Codegraph + MCP](EPIC-15-codegraph-mcp.md)
