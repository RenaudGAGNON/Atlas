# Memory retention (EPIC-48)

TTL, decay, prune, and multi-scope recall for the Memory Fabric.

## Config

`config/memory_retention.yml` — defaults + per-scope overrides.  
Env override: `ATLAS_MEMORY_TTL_DAYS` (cold TTL).

## CLI

```bash
atlas memory stats [--json]
atlas memory prune [--dry-run|--no-dry-run] [--json]
atlas memory recall "query" --project atlas --agent architect [--explain]
```

## Behaviour

- Retain sets `status=active`, `importance_score`, optional `expires_at`.
- Recall only returns `active` rows; bumps `access_count` / `last_accessed_at`.
- Retention score = importance × exp(-λ·days) × (1 + 0.1·log(1+access)).
- Prune marks cold memories `forgotten` (audit row kept); Qdrant points purged when available.
- Protected: `procedure`, `pin`, failure-pipeline procedural, global preferences, high access.
- Supervisor wires agent (20%) + project (55%) + global (25%) recall; post-mission ReflectJob + RetentionJob.
