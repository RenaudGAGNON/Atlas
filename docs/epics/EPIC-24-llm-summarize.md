# EPIC-24 — Summarize LLM optionnel (Context Budget)

**Statut** : Done P3-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-04](EPIC-04-context-budget.md), [EPIC-10](EPIC-10-router.md), [EPIC-22](EPIC-22-early-stop-compress.md) |
| **Gems** | `atlas-context`, `atlas-supervisor`, `atlas-cli` |

## Objectif

Permettre un summarize LLM sur overflow de slot, sans casser le défaut heuristique (truncate head/tail). Pas de `require atlas-runtime` dans `atlas-context`.

## Livré

- `PackingPolicy` accepte `summarizer:` `(text, budget, counter) -> String`. Nil → `HeuristicSummarizer`.
- `LlmSlotSummarizer` : proc `complete:` + modèle, timeout 5s, **échec → heuristique**. Sortie toujours recoupée au budget.
- `BuildContext` / `CompressPlan` / `/compress` propagent le summarizer.
- Câblage supervisor/CLI : `ResolveModel.call(task: { task_type: "summarize" })` si `OPENAI_API_KEY` ou `ATLAS_LLM_SUMMARIZE=1`.
- Sans provider / sans clé : comportement M1 inchangé.

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 24.1 | Défaut heuristique | overflow → `[summarized]`, ≤ budget |
| 24.2 | Summarizer injecté | contenu LLM utilisé |
| 24.3 | Timeout | fallback heuristique |
| 24.4 | Budget | tokens_used ≤ slot |
| 24.5 | `/compress` | REPL passe le summarizer |
| 24.6 | Wiring | modèle `task_type: summarize` (`local/qwen-7b`) |

## Hors scope

Tiktoken, summarize streaming, budget USD dédié au meta-LLM.
