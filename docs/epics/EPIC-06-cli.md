# EPIC-06 — CLI surface

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | EPIC-01 … EPIC-05 |
| **Jalon** | **M1** — fin P0 |
| **Gem** | `atlas-cli` |

## Objectif

Interface principale v1 : chat REPL, commandes mission, doctor, profiles isolés.

## Commandes

```bash
atlas --version
atlas doctor
atlas chat                          # REPL
atlas chat -p work                  # profile
atlas mission start FILE.yml
atlas mission status [ID]
atlas mission resume CHECKPOINT_ID
atlas mission blackboard [ID]       # YAML dump
atlas mcp list                      # EPIC-15, optionnel
```

## Slash commands (REPL)

| Commande | Action |
|----------|--------|
| `/new` | Nouvelle session |
| `/model [name]` | Switch provider/model |
| `/stop` | Interrupt turn (Fiber.interrupt) |
| `/usage` | Dernier Context Budget plan |
| `/compress` | Stub P0 — log only |

## Architecture

```
gems/atlas-cli/
├── lib/atlas/cli/
│   ├── application/
│   │   ├── chat_repl.rb
│   │   └── mission_commands.rb
│   └── adapters/
│       ├── thor_cli.rb           # or dry-cli
│       └── reline_ui.rb
└── exe/atlas                     # binstub → Atlas::CLI.start
```

**Règle** : `atlas-cli` importe runtime/mission/tools — jamais l'inverse.

## Profiles

```text
~/.atlas/profiles/<name>/
  config.yml
  memory/          # symlink or scoped paths
  sessions/
```

Env : `ATLAS_PROFILE=work`

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 6.1 | `atlas chat` REPL | Multiline ; stream tokens ; Ctrl+C interrupt |
| 6.2 | Slash commands | /new /model /stop /usage functional |
| 6.3 | Mission commands | start/status/resume/blackboard |
| 6.4 | `atlas doctor` | PG, Redis, Qdrant?, YJIT ; warn (pas exit 1) si infra absente |
| 6.5 | Profiles `-p` | Two concurrent processes no collision |

`atlas doctor` ne fait **pas** échouer CI sur Redis/PG/Docker manquants : les checks sont `:ok` / `:warn` / `:skip`. Le job CI lance doctor avec les services Compose (PG + Redis) ; Qdrant reste optionnel.

## Critère M1 (Epic Done)

Mission BMAD 3 agents :

1. `atlas mission start examples/oauth.yml`
2. Tasks advance through architect → dev → reviewer (stub)
3. Checkpoint created mid-flight
4. Process killed ; `atlas mission resume` continues
5. Blackboard dump shows decisions/artifacts
6. Context Budget logged ; total ≤ 85 % window

## Definition of Done

- [x] README quickstart with M1 scenario
- [x] `exe/atlas` in PATH via bundle binstubs
- [x] `atlas validate --watch` (polling mtime, pas de gem Listen)
- [x] Doctor script used in CI integration job (`.github/workflows/ci.yml`)

## Livré vs Restant

**Livré** : `atlas chat`, `mission start/run/status/resume/blackboard/approve`, `workflow run`, `doctor` (CI), `validate` (+ `--watch`), `plugins`, `gateway`, `mcp list`, profiles SQLite.

**Restant** : rien P0.

## Hors scope

- Discord (EPIC-11)
- TUI rich (spinner only minimal)
- HTTP API

## Références

- [EPIC-03 Agent OS](EPIC-03-agent-os-p0.md)
- [EPIC-04 Context Budget](EPIC-04-context-budget.md)
