# EPIC-01 — Runtime core (FSM + providers)

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 2 semaines |
| **Dépend de** | [EPIC-00](EPIC-00-foundation.md) |
| **Bloque** | EPIC-04, EPIC-05, EPIC-06, EPIC-12 |
| **Gem** | `atlas-runtime` |

## Objectif

Implémenter la boucle agent interruptible, fiber-native, event-sourced : FSM explicite, provider LLM streamant, exécution tools (via port), journal PG append-only.

## Contexte

C'est le **moteur d'exécution**, pas l'orchestrateur Mission. Le runtime reçoit un contexte (session, messages, tools) et exécute des tours. L'Agent OS (EPIC-03) l'appelle via use cases.

## Architecture gem

```
gems/atlas-runtime/
├── lib/atlas/runtime/
│   ├── domain/
│   │   ├── state_machine.rb      # states, events, transitions
│   │   ├── turn.rb
│   │   └── conversation.rb
│   ├── application/
│   │   ├── run_turn.rb           # use case principal
│   │   ├── interrupt_turn.rb
│   │   └── execute_tools.rb
│   ├── infrastructure/
│   │   ├── reactor.rb            # Async wrapper
│   │   ├── sequel_event_store.rb
│   │   ├── openai_provider.rb    # LlmProvider adapter
│   │   └── sse_tool_call_parser.rb
│   └── fsm.rb                    # facade
└── spec/
```

## FSM — états

```text
idle → assembling → calling_llm → parsing → executing_tools → persisting → idle
         ↑__________________________________________|
                    (tool loop)
```

Chaque transition émet un domain event + row `runtime_events` PG.

## Schéma PG (migrations)

```sql
-- db/migrations/001_runtime_events.rb
CREATE TABLE runtime_events (
  id          BIGSERIAL PRIMARY KEY,
  session_id  UUID NOT NULL,
  turn_id     UUID NOT NULL,
  kind        TEXT NOT NULL,
  payload     JSONB NOT NULL,
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_runtime_events_session ON runtime_events(session_id, occurred_at);
```

## Port `LlmProvider`

```ruby
# atlas-ports
module Atlas::Ports
  module LlmProvider
    def complete(messages:, tools:, stream: true, &on_delta)
    end
    def cancel(request_id:)
    end
  end
end
```

Adapter OpenAI-compat : stream SSE, pas de buffer full body. `cancel(request_id:)` stoppe le stream in-flight (MockProvider et OpenaiProvider).

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 1.1 | Reactor Async | 100 fibers idle complètent ; RSS < 50 Mo **non gated** (env-dependent) |
| 1.2 | FSM + event store | Transition = 1 insert PG ; replay possible |
| 1.3 | Provider stream | Tokens via callback ; TTFB < 2s mock |
| 1.4 | Parser tool_calls incremental | Parse delta SSE ; pas de String concat full response |
| 1.5 | Interrupt | `Fiber.interrupt` / `Thread.raise` + `cancel(request_id)` ; historique intact ; pas de partial assistant msg |
| 1.6 | Use case `RunTurn` | user → (tools)\* → assistant text |
| 1.7 | Parallel tools | 3 tools ; `Async::Semaphore(5)` ; ordre résultats préservé |
| 1.8 | Mock provider spec | Integration `:integration` sans API key |

## Performance

- Prompt segments `stable` **frozen** pour YJIT
- Event batch flush : every 10 events or 50ms
- Single Sequel connection ; `Async::Barrier` for tool fan-out
- **Interdit** : `Thread.new` on the hot path of `RunTurn` (l'interrupt spec spawn un thread *test* uniquement)
- RSS 100 fibers < 50 Mo : **non mesuré en CI** (flaky selon l'environnement). Spec idle 100 fibers sans budget RSS ; opt-in `ATLAS_STRICT_FIBER_RSS=1`.

## Definition of Done

- [x] `RunTurn` integration spec avec mock provider + mock tool registry
- [x] Interrupt spec : kill mid-stream (MockProvider sleep entre deltas) → `Failure(:interrupted)`, pas de message assistant partiel
- [x] 100 concurrent idle fibers (sans assertion RSS en CI)
- [x] Port `LlmProvider` documenté RBS (`complete` + `cancel`)

## Livré vs Restant

**Livré** : FSM, `RunTurn`, mock provider, event store Sequel, parser SSE, `InterruptTurn` (cancel request_id + interrupt thread/fiber), RBS `LlmProvider`, gate `OPENAI_API_KEY` → `OpenaiProvider`, interrupt mid-stream, 100 fibers idle.

**Restant** : rien pour P0. Benchmark RSS 50 Mo hors CI (opt-in).

## Hors scope (cet epic)

- Mission / Task Graph (EPIC-03)
- Context Budget injection (EPIC-04) — hook stub only
- Anthropic native adapter (P1)
- Real tool implementations (EPIC-05)

## Références

- Précédent : [EPIC-00](EPIC-00-foundation.md)
- Suivant : [EPIC-05 Tools](EPIC-05-tools-response.md), [EPIC-03 Mission](EPIC-03-agent-os-p0.md)
