# EPIC-35 — Subagents + Handoffs

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-34](EPIC-34-hooks.md), [EPIC-14](EPIC-14-teams.md), [EPIC-07](EPIC-07-supervisor.md) |
| **Gems** | `atlas-supervisor`, `atlas-tools`, `atlas-runtime` |

## Objectif

Délégation runtime : subagent (contexte isolé, capabilities du rôle) et handoff (changement d'owner).

## Périmètre livré

- `SubagentRunner` + tools `invoke_subagent`, `route_to_role`, `escalate_to_service`
- Workdir : `shared` (défaut, blackboard `fs.workdir` en workflow), `worktree`, `isolated`
- `HandoffSummarizer` : résumé compact, pas le transcript complet
- Profondeur max via `config/org.yml` / guardrails

## Hors scope

- Fire-and-forget Hermes `delegate_task`
- Worktree git avancé (fallback temp dir si `git worktree` échoue)
