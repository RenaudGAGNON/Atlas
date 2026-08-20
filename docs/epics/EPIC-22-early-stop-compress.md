# EPIC-22 — Early stop, chat compress, OpenAI embeddings

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Dépend de** | [EPIC-07](EPIC-07-supervisor.md), [EPIC-04](EPIC-04-context-budget.md), [EPIC-06](EPIC-06-cli.md), [EPIC-02](EPIC-02-memory-p0.md) |
| **Gems** | `atlas-workflow`, `atlas-supervisor`, `atlas-eval`, `atlas-cli`, `atlas-context`, `atlas-memory` |

## Objectif

Fermer les gaps P1 restants qui ne demandent ni token Discord ni GPU : early-stop eval (story 7.5), `/compress` / `/stop` REPL, embeddings OpenAI optionnels.

## Livré

### Early stop (story 7.5)

YAML workflow :

```yaml
early_stop:
  min_score: 0.7
```

Optionnel aussi sur `config/teams/<id>.yml`. Après chaque step `done`, `EvaluateMission.progress_score` (tests/docs/qualité des artefacts, **sans** pénaliser les steps encore pending) est comparé au seuil. Si atteint : les steps pending non-`always` sont `skipped` ; les `always: true` (cleanup) s'exécutent encore.

### Chat REPL

- `/stop` appelle `InterruptTurn` s'il y a un tour actif ; sinon message explicite (plus un stub)
- `/compress` re-packe les slots volatiles du dernier `BudgetPlan` (ratio 0.5) et l'enregistre dans `BudgetSessionStore`

### Embeddings

`EmbeddingFactory` : `HashEmbedding` sans clé ; `OpenaiEmbedding` (`POST /v1/embeddings`) si `OPENAI_API_KEY` est défini. Branché sur `QdrantMemoryAdapter`.

## Hors scope (inchangé)

P3 : E2E Discord live, Atropos GPU, OAuth MCP interactif, Admin React, Swarm multi-hôtes — [index](README.md#reste-à-faire). Summarize LLM / Qdrant HTTP / classifier → [EPIC-23](EPIC-23-qdrant-http.md) … [EPIC-25](EPIC-25-router-classifier.md).
