# EPIC-37 — Parametric Guardrails

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-27](EPIC-27-policy-gate.md), [EPIC-32](EPIC-32-mcp-shell.md) |
| **Gems** | `atlas-tools` |

## Objectif

Garde-fous config-driven (zéro token) en complément de `PolicyGate` et `ShellFilter`.

## Périmètre livré

- `config/guardrails.yml` : patterns shell, longueur input, taille output, `max_depth` subagent
- Intégration `DispatchPipeline` avant policy / après execute

## Hors scope

- Guardrail LLM-judge
