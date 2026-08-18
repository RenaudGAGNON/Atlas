# Architecture hexagonale Atlas

Atlas suit une **architecture hexagonale** (ports & adapters) par gem et par bounded context.

## Couches

Chaque gem métier (`atlas-mission`, `atlas-runtime`, …) organise son code ainsi :

```text
lib/atlas/<context>/
├── domain/           # Entités, value objects, règles — ZERO dépendance infra
├── application/      # Use cases (1 classe = 1 intention)
└── infrastructure/   # Sequel, Redis, HTTP — implémentations concrètes des ports
```

### Règle de dépendance

```text
adapters (cli, gateway) → application → domain
infrastructure → implémente ports ← application
domain n'importe jamais infrastructure ni adapters
```

## Gems foundation (EPIC-00)

| Gem | Rôle | Peut importer |
|-----|------|---------------|
| `atlas-types` | Result, IDs, enums, errors | stdlib, dry-* |
| `atlas-ports` | Protocols RBS (MemoryStore, EventBus, …) | `atlas-types` |
| `atlas-events` | Domain events immutables JSON | `atlas-types` |

## Enforcement

- `bin/architecture` ou `bundle exec rake architecture:check`
- CI : `.github/workflows/ci.yml`

Interdictions minimum :

- Aucune gem domain n'importe `atlas-cli`, `atlas-gateway` ou `atlas-swarm`
- `atlas-mission` ne dépend pas de `atlas-runtime` (inversion via ports)
- `atlas-swarm` n'est importé que par `atlas-cli` et `atlas-supervisor` (orchestration, pas domain)

## Références

- [EPIC-00 Foundation](../epics/EPIC-00-foundation.md)
- Plan mère §1 Architecture Ruby
