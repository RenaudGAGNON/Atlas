# EPIC-48 — Mémoire efficace : TTL, decay & recall multi-scope

**Statut** : Backlog P3

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-02](EPIC-02-memory-p0.md), [EPIC-08](EPIC-08-memory-p1.md), [EPIC-23](EPIC-23-qdrant-http.md), [EPIC-47](EPIC-47-agents.md) |
| **Bloque** | EPIC-49 (knowledge graph / evaluator — optionnel) |
| **Gem** | `atlas-memory`, `atlas-supervisor`, `atlas-cli`, `atlas-context` |

## Objectif

Réduire le bruit mémoire et le coût de recall **sans LLM supplémentaire** : tracker l'usage, expirer les souvenirs froids (TTL ~6 mois par défaut), activer la consolidation existante (`ReflectJob`), et rappeler plusieurs scopes en un seul tour avec un budget token maîtrisé.

**Principe** : on mesure avant d'optimiser. Chaque story livre une métrique observable.

## Problème actuel

| Symptôme | Cause |
|----------|-------|
| Recall bruyant sur gros projets | Aucun oubli ; `memories` croît indéfiniment |
| Mémoire agent ignorée en workflow | `MemoryContextWiring` ne rappelle que `project:*` |
| `ReflectJob` inactif | Jamais démarré post-mission |
| Pas de signal d'efficacité | Aucune métrique tokens/recall/hit-rate mémoire |

## Politique de rétention (défaut)

### Statuts

```text
active     → recall normal
archived   → hors recall actif ; réactivable manuellement
forgotten  → soft-delete (audit PG conservé) ; purge Qdrant
```

### TTL par défaut (configurable `config/memory_retention.yml`)

| Profil | TTL | Critères d'éligibilité à l'expiration |
|--------|-----|----------------------------------------|
| **cold_default** | **180 j** (6 mois) | `access_count < 2` **et** `last_accessed_at` > 90 j **et** `updated_at` > 90 j |
| **conversation** | 30 j | scope `conversation:*` non consolidé par reflect |
| **episodic_stale** | 90 j | `cognitive_type=episodic`, `access_count=0` |
| **jamais** | ∞ | voir liste protégée ci-dessous |

### Mémoires protégées (jamais auto-expirées)

- `kind: procedure` (règles failure memory promote)
- `provenance["pin"] == true` (écriture explicite agent/opérateur)
- `cognitive_type: procedural` avec `provenance["source"] == "failure_pipeline"`
- `scope: global` + `kind: preference`
- Toute mémoire avec `access_count >= 3` (seuil configurable)

### Score de rétention (recall ranking, pas seulement prune)

```ruby
retention_score(memory) =
  base_importance(memory)                    # 0.5 default ; 1.0 si pin/procedural
  * exp(-λ * days_since_last_access)         # λ = 0.01 (~100 j demi-vie)
  * (1 + 0.1 * log(1 + access_count))
```

Le score alimente le rerank post-RRF (EPIC-23) ; les scores < 0.05 sont exclus du recall.

## Schéma PG (migration)

```sql
ALTER TABLE memories ADD COLUMN IF NOT EXISTS
  status           TEXT NOT NULL DEFAULT 'active',
  access_count     INT  NOT NULL DEFAULT 0,
  last_accessed_at TIMESTAMPTZ,
  expires_at       TIMESTAMPTZ,          -- NULL = pas de TTL forcé
  importance_score FLOAT NOT NULL DEFAULT 0.5;

CREATE INDEX IF NOT EXISTS memories_status_scope
  ON memories(status, scope, scope_id);
CREATE INDEX IF NOT EXISTS memories_expires_at
  ON memories(expires_at) WHERE status = 'active';
```

`RecallMemory` et `SequelMemoryStore#recall` :
- filtrent `status = 'active'`
- incrémentent `access_count`, mettent à jour `last_accessed_at` (batch async OK)

## Architecture

```text
retain (post-turn / tool)
  └─ importance initiale depuis provenance (pin=1.0, auto=0.5, failure=0.9)

recall (pre-turn)
  └─ multi-scope fan-out → FTS/RRF → retention rerank → top-N

ReflectJob (post-mission, EPIC-08)
  └─ conversation → project (consolidation) ; marque conversation archivée

RetentionJob (cron / atlas memory prune)
  └─ SELECT cold candidates → status=forgotten → purge Qdrant point
```

## User stories

| ID | Story | Critères d'acceptation | Métrique cible |
|----|-------|------------------------|----------------|
| 48.1 | Migration lifecycle | Colonnes + index ; rétro-compat (rows existantes `active`, score 0.5) | migration idempotente CI |
| 48.2 | Access tracking | Chaque hit recall bump `access_count` / `last_accessed_at` | spec roundtrip |
| 48.3 | `RetentionPolicy` | YAML + defaults ; override env `ATLAS_MEMORY_TTL_DAYS` | config chargée au boot |
| 48.4 | `RetentionJob#prune!` | Cold → `forgotten` ; `--dry-run` liste candidats ; jamais sur protégées | prune 1000 rows < 2 s local |
| 48.5 | Recall filter + rerank | Oublie `forgotten`/`archived` ; score decay dans fusion RRF | recall bruit −30 % sur fixture bruyante |
| 48.6 | Wire `ReflectJob` | Start post `RunWorkflow` / session_end hook ; conversation TTL respecté après reflect | reflect spec + hook ne bloque pas |
| 48.7 | Multi-scope recall | `MemoryContextWiring` : agent + project + global (budget slot 2500 tok réparti 20/55/25 %) | agent scope visible en context |
| 48.8 | CLI `atlas memory stats` | Compteurs active/archived/forgotten par scope ; `atlas memory prune --dry-run` | sortie JSON + humain |
| 48.9 | Bench harness | Tâche `memory_persist_recall` : métrique `recall_precision` + tokens slot mémoire | baseline JSON dans rapport bench |

## Use cases (application layer)

| Use case | Fichier cible | Rôle |
|----------|---------------|------|
| `ApplyRetentionPolicy` | `application/apply_retention_policy.rb` | Évalue éligibilité TTL ; calcule `expires_at` à la retain |
| `PruneMemories` | `application/prune_memories.rb` | Batch soft-delete + callback Qdrant purge |
| `ScoreRetention` | `domain/retention_score.rb` | Fonction pure decay + importance |
| `MultiScopeRecall` | `application/multi_scope_recall.rb` | Fan-out scopes + budget + rerank |
| `RetentionJob` | `application/retention_job.rb` | Scheduler (fiber ou cron EPIC-31) |

## Config exemple

```yaml
# config/memory_retention.yml
defaults:
  cold_ttl_days: 180
  cold_min_idle_days: 90
  cold_max_access_count: 1
  conversation_ttl_days: 30
  protected_access_threshold: 3
  decay_lambda: 0.01

scopes:
  conversation:
    ttl_days: 30
  global:
    cold_ttl_days: 365   # préférences utilisateur plus longues
```

## Intégration supervisor

```ruby
# MemoryContextWiring — recall scopes (48.7)
SCOPES = [
  ["agent",   agent_id,     0.20],
  ["project", project_id,   0.55],
  ["global",  "org",        0.25]
].map { |s, id, w| ["#{s}:#{id}", w] }
```

Post-mission :

```ruby
ReflectJob.new(provider: memory_store).schedule_reflect(project_id:)
RetentionJob.new(store: memory_store, policy:).prune!(dry_run: false)
```

## Métriques & observabilité

| Métrique | Source | Objectif |
|----------|--------|----------|
| `memory.active_count` | PG group by scope | stable dans le temps (−10 %/mois net) |
| `memory.pruned_count` | RetentionJob log | traçabilité purge |
| `memory.recall_tokens` | BuildContext slot | −20 % vs baseline même tâche |
| `memory.recall_hit_rate` | bench judge | ≥ baseline `memory_persist_recall` |
| `memory.avg_access_count` | PG | ↑ sur souvenirs restants (signal qualité) |

Span optionnel : `memory.prune`, `memory.reflect` (EPIC-38).

## Definition of Done

- [ ] Migration PG + specs SQLite CI
- [ ] Recall exclut `forgotten` ; access tracking actif
- [ ] `RetentionJob` + `--dry-run` ; TTL 180 j appliqué sur cold fixtures
- [ ] Protégées (procedure, pin, failure) jamais expirées — spec dédiée
- [ ] `ReflectJob` câblé post-workflow
- [ ] Multi-scope recall supervisor (agent + project + global)
- [ ] `atlas memory stats|prune`
- [ ] Bench `memory_persist_recall` : rapport inclut tokens recall + success
- [ ] Doc opérateur : section retention dans [docs/tools.md](../tools.md) ou `docs/memory-retention.md`

## Hors scope (cet epic)

- Extraction LLM de faits / entités (EPIC-49)
- Graphe Neo4j connaissances général
- Hard delete PG (audit conservé ; purge Qdrant seulement)
- Rerank cross-encoder LLM
- Sync Hindsight reflect externe (reste best-effort EPIC-08)

## Risques & mitigations

| Risque | Mitigation |
|--------|------------|
| Perte de souvenir utile | Seuil conservateur ; `--dry-run` ; `pin` ; procedural protégé |
| Sur-prune conversation | ReflectJob consolide d'abord en project |
| Régression recall bench | Fixture bruyante + test non-régression `memory_persist_recall` |
| Qdrant orphelins | Purge point ID dans `PruneMemories` si collection existe |

## Références

- [EPIC-02 Memory P0](EPIC-02-memory-p0.md) — scopes, PG
- [EPIC-08 Memory P1](EPIC-08-memory-p1.md) — ReflectJob, failure → procedural
- [EPIC-23 Qdrant RRF](EPIC-23-qdrant-http.md) — fusion recall
- [EPIC-47 Agents](EPIC-47-agents.md) — scope `agent:*`
- FadeMem / ARM (decay) — inspiration algorithme, pas de dépendance externe
- Benchmark : `benchmarks/agent_harness` tâche `memory_persist_recall`
