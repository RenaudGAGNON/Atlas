# EPIC-32 — MCP serveur + shell filter (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-05](EPIC-05-tools-response.md), [EPIC-15](EPIC-15-codegraph-mcp.md), [EPIC-27](EPIC-27-policy-gate.md) |
| **Gems** | `atlas-mcp`, `atlas-tools`, `atlas-cli` |

## Objectif

Exposer Atlas comme **serveur MCP stdio** (whitelist tools) et filtrer les commandes shell dangereuses avant exécution.

## Périmètre livré

- `ShellFilter` : blocklist (`rm -rf /`, `mkfs`, fork bomb, `curl|sh`, etc.) + heuristiques paths hors cwd.
- Intégration dans `shell.rb` et `PolicyGate` (tier shell risky).
- `StdioServer` : JSON-RPC stdio symétrique au client MCP.
- CLI : `atlas mcp serve` avec whitelist (pas shell par défaut en mode IDE).
- Même `PolicyGate` + `CapabilityContext` surface `mcp`.

## Critères d'acceptation

- `atlas mcp serve` liste les tools whitelist.
- Commandes blocklist → deny / require_approval.
- Specs MCP + shell approval verts.

## Hors scope

- TerminalBackend Docker — port minimal local only préparé via filtrage.
