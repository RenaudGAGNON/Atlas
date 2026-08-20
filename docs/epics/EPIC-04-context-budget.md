# EPIC-04 — Context Budget

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-02](EPIC-02-memory-p0.md), [EPIC-03](EPIC-03-agent-os-p0.md) |
| **Bloque** | Critère M1 (avec EPIC-06) |
| **Gem** | `atlas-context` |

## Objectif

Allouer explicitement les tokens **avant** chaque appel LLM. Ne jamais remplir 100 % de la fenêtre « parce que disponible ». Réserve obligatoire ~15 %.

## Règle produit

```text
sum(allocated_slots) <= context_window * 0.85
reserve = context_window * 0.15  # jamais alloué
```

## Slots par défaut (32k window)

| Slot | Budget | Source | Policy |
|------|--------|--------|--------|
| `system` | 4k | config frozen | keep |
| `mission` | 2k | EPIC-03 | keep |
| `project_memory` | 3k | EPIC-02 recall | summarize if overflow |
| `decisions` | 2k | blackboard | summarize |
| `relevant_files` | 8k | read_file/grep | drop oldest |
| `tool_results` | 7k | conversation | summarize pairs |
| `reserve` | 4.8k | — | never touch |

## Architecture

```
gems/atlas-context/
├── domain/
│   ├── budget_plan.rb
│   ├── slot.rb
│   └── packing_policy.rb
├── application/
│   ├── build_context.rb      # main use case
│   └── token_counter.rb
└── infrastructure/
    └── heuristic_counter.rb  # P0 ; tiktoken P1
```

## Hook runtime

Dans `RunTurn` (EPIC-01), **obligatoire** avant `LlmProvider#complete` :

```ruby
plan = BuildContext.call(
  window: model.context_length,
  mission: mission_port.current,
  memory: memory_port,
  blackboard: blackboard_port,
  conversation: history
)
messages = plan.to_messages
# log plan.to_h for observability
```

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 4.1 | BudgetPlan invariants | Violation → `Failure` ; never silent truncate |
| 4.2 | Token counter cache | Stable tier hash unchanged → cache hit |
| 4.3 | Packer policies | keep/summarize/drop applied per slot |
| 4.4 | Memory slot integration | Project recall capped at slot max |
| 4.5 | Blackboard slot | Decisions + artifacts summarized to fit |
| 4.6 | Observability | JSON log `context_budget_plan` each LLM call |

## Summarize strategy (P0)

- Truncate + ellipsis for tool results > slot
- LLM summarize → **P3 opt-in** — [EPIC-24](EPIC-24-llm-summarize.md) ; défaut heuristique

## Definition of Done

- [x] Spec : 40k content → plan ≤ 85 % of 32k
- [x] Spec : stable system prompt not re-tokenized every turn (cache)
- [x] Integration with RunTurn mock

## Hors scope

- Codegraph slot (grep/read_file placeholder)
- LLM-based summarization mid-pack → [EPIC-24](EPIC-24-llm-summarize.md)
- Per-model dynamic slot weights (P1)

## Références

- [EPIC-01 Runtime](EPIC-01-runtime.md)
- [EPIC-06 CLI](EPIC-06-cli.md) — `/usage` affiche le plan ; `/compress` re-pack (EPIC-22)
