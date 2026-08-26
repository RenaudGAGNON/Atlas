# EPIC-28 — Skills + context files (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-04](EPIC-04-context-budget.md), [EPIC-05](EPIC-05-tools-response.md), [EPIC-27](EPIC-27-policy-gate.md) |
| **Gems** | `atlas-context`, `atlas-tools` |

## Objectif

Charger les fichiers contexte projet (`AGENTS.md`, `.cursor/rules`, etc.) et les **skills** (instructions markdown, ≠ workflows) dans le budget contexte avec approval première utilisation.

## Périmètre livré

- `ContextFileDiscovery` : glob ordonné AGENTS.md, `.atlas/AGENTS.md`, CLAUDE.md, `.cursor/rules/**`.
- Slots **stable** : `project_instructions`, `skills` dans `BuildContext`.
- `ApprovedContextStore` : allowlist `~/.atlas/profiles/<name>/approved_context_files.json`.
- `SkillCatalog` : `~/.atlas/skills/<name>/SKILL.md` + `.atlas/skills/` projet.
- Tool `skill` : charge le body SKILL.md on-demand (9e tool core).
- Distinction documentée : **workflow** = DAG ; **skill** = guidance LLM.

## Critères d'acceptation

- BuildContext inclut slots stable/session/volatile sans dépasser la fenêtre.
- Tool `skill` enregistré et dispatchable.
- Specs context + tools verts.

## Hors scope

- agentskills.io RPC complet, DSL `skill.rb`.
