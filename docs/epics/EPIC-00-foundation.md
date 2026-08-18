# EPIC-00 — Foundation & architecture

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | — |
| **Bloque** | Tous les autres epics |
| **Gems** | `atlas-types`, `atlas-ports`, `atlas-events` |

## Objectif

Mettre en place le monorepo Ruby 4.0 avec architecture hexagonale, boundaries enforcees en CI, et infrastructure locale (PostgreSQL, Redis, Qdrant optionnel).

## Contexte

Atlas est un greenfield. Cet epic pose les fondations : pas de logique métier agent, uniquement types partagés, ports, events, tooling et Docker.

## Périmètre

### In scope

- Bundler workspace multi-gems
- Structure `domain/` / `application/` / `infrastructure/` documentée
- Gems foundation sans dépendance infra
- Docker Compose dev
- CI : RSpec, RuboCop, boundary check, YJIT flag
- Migrations Sequel vides (schéma créé en EPIC-01/03)
- Binaire `exe/atlas --version` stub

### Hors scope (cet epic)

- FSM agent, LLM, mémoire fonctionnelle
- CLI interactive complète
- Packwerk complet (stub `bin/architecture` suffit)

## Design technique

### Gems

**atlas-types**

```
lib/atlas/types/
  result.rb          # Dry::Monads Result
  identifiers.rb     # MissionId, TaskId, SessionId (String subclasses frozen)
  enums.rb           # Scope, CognitiveType, TaskStatus
  errors.rb          # Atlas::Error hierarchy
```

**atlas-ports**

```
lib/atlas/ports/
  memory_store.rb    # recall, retain (RBS module)
  event_bus.rb
  llm_provider.rb
  tool_registry.rb
  blackboard_store.rb
  checkpoint_store.rb
sig/atlas/ports/     # RBS signatures
```

**atlas-events**

```
lib/atlas/events/
  base.rb            # immutable Dry::Struct + occurred_at
  turn_completed.rb
  task_failed.rb
  checkpoint_created.rb
  memory_retained.rb
  tool_executed.rb
```

### Infra

Fichier `docker/compose.memory.yml` :

- PostgreSQL 16 (port 5432)
- Redis 7 (port 6379)
- Qdrant (port 6333, profile `optional`)

### CI

```yaml
# .github/workflows/ci.yml (skeleton)
- bundle exec rspec
- bundle exec rubocop
- bundle exec rake architecture:check  # gems domain → no atlas-cli
- ruby -e "abort unless RubyVM::YJIT.enabled?"
```

### Boundaries (rake task)

Règles minimum :

| Gem | Peut importer | Ne peut pas importer |
|-----|---------------|----------------------|
| atlas-types | stdlib, dry-* | tout atlas-* |
| atlas-ports | atlas-types | atlas-cli, atlas-gateway |
| atlas-events | atlas-types | adapters |
| atlas-mission | atlas-ports, atlas-events | atlas-runtime, atlas-cli |

## User stories

| ID | Story | Critères d'acceptation | Priorité |
|----|-------|------------------------|----------|
| 0.1 | Scaffold Bundler workspace | `bundle install` OK ; 3 gems loadables via Zeitwerk | P0 |
| 0.2 | `atlas-types` value objects | RSpec domain 100 % vert sans DB | P0 |
| 0.3 | `atlas-ports` RBS | `rbs validate` sans erreur sur sig/ | P0 |
| 0.4 | `atlas-events` sérialisation | `event.to_json` + `from_json` roundtrip | P0 |
| 0.5 | Docker Compose | `docker compose up -d` ; PG + Redis healthy | P0 |
| 0.6 | CI pipeline | PR fail si violation boundary | P0 |
| 0.7 | YJIT documenté | README + CI vérifie flag | P1 |
| 0.8 | `exe/atlas --version` | Affiche version git + Ruby + YJIT status | P1 |

## Tâches techniques

- [x] `Gemfile` root avec `gemspec` path entries
- [x] `.ruby-version` → 4.0.x
- [x] `.standard.yml` ou RuboCop config (`.rubocop.yml`)
- [x] `spec/spec_helper.rb` partagé (helpers par gem + `.rspec`)
- [x] `db/migrations/.keep`
- [x] `docs/architecture/hexagonal.md` (lien depuis README)
- [x] Variable env `.env.example` : `DATABASE_URL`, `REDIS_URL`, `QDRANT_URL`

## Definition of Done

- [x] `bundle exec rspec` vert sur les 3 gems foundation
- [x] `docker compose -f docker/compose.memory.yml` (PostgreSQL + Redis ; Qdrant en profile `optional`)
- [x] Boundary check en CI (`rake architecture:check` + RBS)
- [x] README projet mis à jour (prérequis Ruby 4, Docker, YJIT)
- [x] Aucune gem domain n'importe `atlas-cli` ou `atlas-gateway`

## Risques

| Risque | Mitigation |
|--------|------------|
| Packwerk trop lourd J1 | Rake custom `architecture:check` minimal |
| Qdrant slow on ARM | Profile Docker `optional` ; EPIC-02 degrade FTS |

## Références

- Plan mère §1 Architecture Ruby
- Epic suivant : [EPIC-01 Runtime](EPIC-01-runtime.md)
