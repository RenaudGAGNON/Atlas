# EPIC-26 — OpenRouter + async-http + fallback fix (P3-slice)

**Statut** : Done P3-slice — 2026-08-20

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-01](EPIC-01-runtime.md), [EPIC-10](EPIC-10-router.md), [EPIC-07](EPIC-07-supervisor.md) |
| **Gems** | `atlas-runtime`, `atlas-router`, `atlas-supervisor` |

## Objectif

Prioriser **OpenRouter** comme provider LLM par défaut, remplacer le transport Net::HTTP par **async-http** pour le streaming SSE, et corriger la **FallbackChain** pour construire de vrais providers (plus de `FallbackProviderStub` conditionnel).

## Périmètre livré

- `ProviderFactory` : ordre OpenRouter → OpenAI → MockProvider (ou erreur si `ATLAS_REQUIRE_LLM=1`).
- `OpenaiProvider` compatible OpenRouter (`base_url`, headers `HTTP-Referer` / `X-Title`).
- `AsyncHttpTransport` : SSE sous `Async`, cancel via fermeture body / fiber interrupt.
- `config/router.yml` : `default_model: openrouter/auto`, fallbacks réels via `build_for_model`.
- `RunWorkflow#wrap_provider` : fallback chain avec providers concrets.
- Variables `.env.example` : `OPENROUTER_API_KEY`, `ATLAS_DEV_MOCK`, `ATLAS_REQUIRE_LLM`.

## Critères d'acceptation

- `atlas workflow run examples/workflows/code_issue.yml` fonctionne avec `OPENROUTER_API_KEY` seul.
- Fallback chain active sur erreur 429 sans stub conditionnel.
- Specs provider factory + OpenaiProvider verts.

## Hors scope

- Falcon, prompt cache Anthropic, ACP.
