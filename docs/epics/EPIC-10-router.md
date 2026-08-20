# EPIC-10 — Model Router

**Statut** : Done (M2) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 0,5 semaine |
| **Dépend de** | [EPIC-03](EPIC-03-agent-os-p0.md) |
| **Gem** | `atlas-router` |

## Objectif

Router heuristique tâche → modèle, avec garde-fous budget et fallback provider. **Pas de classifier LLM en v1.**

## Config

```yaml
# ~/.atlas/config.yml
router:
  rules:
    - match: { task_role: architect }
      model: anthropic/claude-sonnet-4
    - match: { task_role: developer }
      model: openai/gpt-4o
    - match: { task_role: reviewer }
      model: anthropic/claude-sonnet-4
    - match: { task_type: summarize }
      model: local/qwen-7b
  fallback:
    - openrouter/auto
    - openai/gpt-4o-mini
  budget:
    max_cost_usd: 10.0
    max_tokens: 500_000
```

## Use case

```ruby
Atlas::Router::ResolveModel.call(
  task: task_node,
  mission: mission,
  budget_state: budget
) # → Result[ModelSpec]
```

## Règles de matching (P1)

1. Exact `task_role` match
2. Mission-level default model
3. Global default from config

## Budget guard

Before `LlmProvider#complete` :

- If `budget_state.tokens + estimate > mission.max_tokens` → `Response.code :BUDGET_EXCEEDED`
- If cost USD tracked and exceeded → same

## Fallback

On 429 / 5xx from provider :

- Try next in `fallback` list
- Log `provider_fallback` event
- Max 3 attempts per turn

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 10.1 | Rules YAML | Role → model mapping works |
| 10.2 | Budget guard | Block before LLM when exceeded |
| 10.3 | Fallback chain | 429 triggers next provider |
| 10.4 | No LLM classifier | Zero meta LLM calls for routing |

## Definition of Done

- [x] Unit specs all match paths
- [x] Integration with RunTurn on mock 429

## Livré vs Restant

**Livré** : règles YAML rôle → modèle, FallbackChain 429, BudgetGuard unitaire, `RunTurn` passe les tokens consommés, Supervisor s'arrête sur `BudgetExceededError`.

**Restant** : rien P1. Classifier LLM opt-in → [EPIC-25](EPIC-25-router-classifier.md).

## Hors scope

- LLM-based classifier → [EPIC-25](EPIC-25-router-classifier.md) (opt-in, défaut off)
- Cost prediction ML
- Per-token realtime billing API

## Références

- [EPIC-01 Runtime](EPIC-01-runtime.md)
- [EPIC-03 Mission](EPIC-03-agent-os-p0.md)
