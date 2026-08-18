# EPIC-12 — Plugins (hermes-fc & caveman)

**Statut** : Done (M2) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-05](EPIC-05-tools-response.md), [EPIC-01](EPIC-01-runtime.md), [EPIC-09](EPIC-09-quality.md) |
| **Gems** | `atlas-plugin-hermes-fc`, `atlas-plugin-caveman` |

## Objectif

Système de plugins extensible + deux plugins P1 : format function calling Hermes, compression metadata Caveman.

## Plugin system

### Manifest `plugin.yaml`

```yaml
name: caveman
version: 0.1.0
entrypoint: lib/atlas/plugin/caveman.rb
hooks:
  - pre_llm_call
  - post_tool_call
tools: []   # optional additional tools
```

### Discovery paths

1. `~/.atlas/plugins/<name>/`
2. `.atlas/plugins/<name>/` (project)
3. Bundled gems `atlas-plugin-*`

### Registration API

```ruby
Atlas::Plugin.register :caveman do |ctx|
  ctx.hooks :pre_llm_call, Caveman::CompressMetadata
end
```

### Isolation

- **v1** : subprocess for untrusted ; trusted gems in-process
- Hooks via `atlas-ports` ; no Kernel monkeypatch
- Reload via EPIC-09 Redis pub/sub

---

## Plugin : hermes-fc

**Source** : [NousResearch/Hermes-Function-Calling](https://github.com/NousResearch/Hermes-Function-Calling)

### Responsabilités

- Prompt template XML : `<tools>`, `<tool_call>`, `<tool_response>`
- Parse tool calls from models fine-tuned Hermes format
- Compatible with existing ToolRegistry schemas

### Hook points

- `format_tools_for_prompt`
- `parse_tool_calls_from_completion`

---

## Plugin : caveman

**Source** : [hermes-agent-rtk-caveman](https://hermesatlas.com/)

### Responsabilités

- Compress tool metadata in prompt (not code bytes)
- Shorter progress messages in CLI/Discord
- Templates for common tool output patterns

### Hook points

- `pre_llm_call` — shrink volatile tier
- `format_tool_result_for_context` — truncate metadata

---

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 12.1 | Plugin loader | Load from path ; list `atlas plugins` |
| 12.2 | Hot reload | Edit plugin → EPIC-09 reload |
| 12.3 | hermes-fc format | Hermes-tuned mock returns parsed tool_calls |
| 12.4 | caveman compress | Token count volatile tier reduced ≥ 30% on fixture |
| 12.5 | Hook order | Documented ; pre_llm_call chain deterministic |

## Definition of Done

- [x] Both plugins as gems in monorepo
- [x] Plugin disable/enable in config
- [x] No plugin can register tool without capabilities

## Hors scope

- codegraph plugin → [EPIC-15](EPIC-15-codegraph-mcp.md) (slice 1 livré)
- MCP plugin host → [EPIC-15](EPIC-15-codegraph-mcp.md) (slice 1 livré)
- Ruby::Box isolation
- Plugin marketplace

## Jalon M2

Full P1 stack : Discord + Supervisor + Hindsight + eval + plugins on oauth mission.

## Références

- [EPIC-09 Quality](EPIC-09-quality.md)
- [EPIC-01 Runtime](EPIC-01-runtime.md)
