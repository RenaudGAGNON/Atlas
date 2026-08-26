# EPIC-33 — Packing adaptatif + compression events (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-04](EPIC-04-context-budget.md), [EPIC-24](EPIC-24-llm-summarize.md), [EPIC-28](EPIC-28-skills-context.md) |
| **Gems** | `atlas-context`, `atlas-gateway` |

## Objectif

Tiers explicites stable/session/volatile, scorer heuristique avant summarize LLM opt-in, et hibernation minimale gateway (idle TTL).

## Périmètre livré

- `AdaptivePacker` : scorer récence, erreurs tool, longueur, citations `path:`.
- Slots tier dans `BuildContext` : stable (system, skills, AGENTS.md) / session / volatile.
- Budget slots rebalancés pour fenêtre 32k (project_instructions + skills).
- `SessionRegistry` gateway : `ATLAS_GATEWAY_IDLE_TTL` (défaut 30m), drop références idle.
- Fix slash `/model` stub message.

## Critères d'acceptation

- `BuildContext` packs 40k sous 85% fenêtre 32k (spec context).
- Gateway idle TTL configurable.
- Specs context + gateway verts.

## Hors scope

- Cache control Anthropic, hibernation FSM complète Hermes.
- Event `context_compressed` enrichi — partiellement via budget plan JSON log.
