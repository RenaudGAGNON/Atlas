# EPIC-34 — Lifecycle Hooks

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-05](EPIC-05-tools-response.md), [EPIC-01](EPIC-01-runtime.md) |
| **Gems** | `atlas-ports`, `atlas-tools`, `atlas-runtime` |

## Objectif

Couche événementielle déterministe (scripts) sur le cycle agent : le modèle ne peut pas l'ignorer, contrairement aux skills.

## Périmètre livré

- Port `HookRunner` + `HookOutcome` (`allow` / `deny` / `modify`)
- `ScriptHookRunner` (`config/hooks.yml`, `.atlas/hooks.yml`)
- Pipeline `ToolRegistry` : `pre_tool_use` → guardrails → policy → execute → `post_tool_use`
- `RunTurn` : `session_start` / `session_end`

## Hors scope

- Hooks HTTP, hooks LLM-prompt, hooks MCP dédiés
