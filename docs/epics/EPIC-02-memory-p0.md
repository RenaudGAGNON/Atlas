# EPIC-02 — Memory Fabric P0

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-00](EPIC-00-foundation.md) |
| **Bloque** | EPIC-04, EPIC-08 |
| **Gem** | `atlas-memory` |

## Objectif

Mémoire structurée : 4 scopes × 3 types cognitifs, persistence PG + recall FTS, Qdrant optionnel avec dégradation gracieuse.

## Modèle domaine

```ruby
Atlas::Memory::Record.new(
  scope: :global | :agent | :project | :conversation,
  scope_id: String,
  cognitive_type: :semantic | :episodic | :procedural,
  kind: :fact | :preference | :artifact | :episode | :procedure,
  content: String,
  provenance: Hash
)
```

### Scopes — layout disque

```text
~/.atlas/memory/
  user/                 # projection USER.md
  global/
  agents/<agent_id>/
  projects/<project_slug>/
  conversations/<session_id>/
```

## Schéma PG

```sql
CREATE TABLE memories (
  id              UUID PRIMARY KEY,
  scope           TEXT NOT NULL,
  scope_id        TEXT NOT NULL,
  cognitive_type  TEXT NOT NULL,
  kind            TEXT NOT NULL,
  content         TEXT NOT NULL,
  provenance      JSONB,
  created_at      TIMESTAMPTZ NOT NULL,
  updated_at      TIMESTAMPTZ NOT NULL
);
CREATE INDEX memories_fts ON memories
  USING gin(to_tsvector('simple', content));
CREATE INDEX memories_scope ON memories(scope, scope_id);
```

## Port `MemoryStore`

```ruby
module Atlas::Ports::MemoryStore
  def retain(record:) -> Result
  def recall(query:, scopes:, limit:) -> Result[Array<Record>]
end
```

## Use cases

| Use case | Description |
|----------|-------------|
| `RetainMemory` | Post-turn extraction (manual ou hook EPIC-01) |
| `RecallMemory` | Hybrid FTS + Qdrant vector ; filter scopes |
| `ProjectMemoryLayout` | Crée dirs `projects/<slug>/` on mission start |

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 2.1 | Domain invariants | Invalid scope/type → `Failure` pas exception |
| 2.2 | Sequel FTS recall | Keyword search < 50ms local 10k rows |
| 2.3 | Qdrant adapter optional | `QDRANT_URL` absent → FTS only ; log warning |
| 2.4 | Retain + Recall | Roundtrip scope project isolé |
| 2.5 | USER.md / MEMORY.md projection | Write L0 files ; max chars configurable |
| 2.6 | Project layout auto | Mission start crée `projects/agentai/` |

## Qdrant

- Collection par scope prefix : `atlas_project_agentai`
- Embedding : adapter pluggable (OpenAI API ou local stub P0)
- **P0** : stub embedding hash OK pour tests
- **P1/P2** : `OpenaiEmbedding` si `OPENAI_API_KEY` — [EPIC-22](EPIC-22-early-stop-compress.md)
- **P3** : client HTTP points + RRF — [EPIC-23](EPIC-23-qdrant-http.md)

## Definition of Done

- [x] Port `MemoryStore` implémenté + fake in-memory pour tests
- [x] Integration spec PG FTS
- [x] Degrade spec : Qdrant down → recall FTS works
- [x] Projection L0 files tested

## Hors scope (cet epic)

- Hindsight provider (EPIC-08)
- Failure Memory, decisions table (EPIC-08)
- Context Budget packing (EPIC-04)

## Références

- [EPIC-04 Context Budget](EPIC-04-context-budget.md)
- [EPIC-08 Memory P1](EPIC-08-memory-p1.md)
