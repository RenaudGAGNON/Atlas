# EPIC-08 — Memory P1 (Hindsight, Failure, Decisions)

**Statut** : Done (M2) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-02](EPIC-02-memory-p0.md) |
| **Gem** | `atlas-memory` (extension) |

## Objectif

Couche mémoire avancée : Hindsight Memory Provider, Failure Memory → règles procedural, decisions structurées en PG.

## Hindsight (Memory Provider)

Même contrat que Hermes : **un seul provider actif**.

```ruby
module Atlas::Ports::MemoryProvider
  def retain(context:)   # post-turn
  def recall(query:)    # pre-turn
  def reflect(job:)     # async consolidation
end
```

Adapter : HTTP ou gem client vers service Hindsight self-hosted.

Workflow :

1. **retain** — candidats extraits post-turn
2. **recall** — enrichit Context Budget slot `project_memory`
3. **reflect** — fiber cron ; promote conversation → project → procedural

## Failure Memory

Pipeline :

```text
Task → Attempt → Failure → RootCause → Fix → PreventiveRule
```

Table `failure_records` + kind `:failure` → reflect → `:procedural` scope `:project`

Exemple rule injectée **before** retry :

```text
Never mark compose successful until dependents pass healthcheck.
```

## Decisions (PG JSONB)

```sql
CREATE TABLE decisions (
  id           UUID PRIMARY KEY,
  project_id   TEXT NOT NULL,
  summary      TEXT NOT NULL,
  chosen       JSONB NOT NULL,
  rejected     JSONB NOT NULL,  -- [{option, reason}]
  rationale    TEXT,
  author       TEXT,
  superseded_by UUID REFERENCES decisions(id),
  created_at   TIMESTAMPTZ
);
```

Recall : FTS + inject in Context Budget `decisions` slot.

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 8.1 | Hindsight adapter | retain/recall/reflect callable ; mock HTTP |
| 8.2 | Failure pipeline | Failed deploy → rule on retry turn |
| 8.3 | Decisions CRUD | Query "why postgres" returns rationale |
| 8.4 | Reflect job | Async fiber ; no hot path block |
| 8.5 | Provider switch | Config selects hindsight vs built-in only |

## Definition of Done

- [x] Hindsight integration spec (VCR or mock)
- [x] Failure → procedural promotion spec
- [x] Decision recall in BuildContext spec

## Hors scope

- Neo4j graph
- mem0 / autres providers
- Auto skill update from reflect

## Références

- [EPIC-02 Memory P0](EPIC-02-memory-p0.md)
- [EPIC-04 Context Budget](EPIC-04-context-budget.md)
