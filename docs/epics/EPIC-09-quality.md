# EPIC-09 — Quality (Validator & Eval minimal)

**Statut** : Done (M2) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-05](EPIC-05-tools-response.md) |
| **Gems** | `atlas-validator`, `atlas-eval` |

## Objectif

ValidationAgent (tools/skills/plugins), live reload Redis, eval post-mission minimal → Failure Memory.

---

## Partie A — ValidationAgent

### Déclencheurs

- `atlas validate [paths]`
- `atlas validate --watch`
- Pre-commit hook (optional install)
- CI on PR touching `gems/atlas-tools`, `plugins/`

### Checks

| Check | Description |
|-------|-------------|
| Syntax | Ruby parse OK |
| Schema | dry-schema valid |
| Capabilities | Declared capabilities non-empty for dangerous tools |
| Secrets | No API keys in tool files |
| Smoke | Optional subprocess invoke in sandbox |

### Live reload

```text
validate OK → Redis PUBLISH atlas:<profile>:reload:tools
→ Runtime subscribes → drain turn → Zeitwerk reload registry
```

Channel : `atlas:{profile}:reload:{kind}`

### User stories (Validator)

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 9.1 | `atlas validate` | Exit ≠ 0 on invalid tool |
| 9.2 | Redis reload | Tool edit → reload between turns |
| 9.3 | Pre-commit hook | Blocks commit ; install script provided |
| 9.4 | Watch mode | File save triggers validate + reload |

---

## Partie B — Eval minimal

### Principe

**Evaluator = agent séparé**, toolset restreint (read-only), jamais le même runtime que l'exécuteur.

### Scores (5 axes)

| Axe | Poids default |
|-----|---------------|
| architecture | 1.0 |
| correctness | 1.0 |
| tests | 1.0 |
| security | 1.0 |
| maintainability | 1.0 |

Output : JSON scores → candidats Failure Memory si axe < seuil.

### Flow

```text
Mission complete → RunEval(mission_id) → Evaluator agent (1 turn)
  → scores JSON → persist → optional early_stop input EPIC-07
```

### User stories (Eval)

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 9.5 | Post-mission eval | Scores stored PG |
| 9.6 | Failure candidates | Low security → failure_record draft |
| 9.7 | Separate agent | Evaluator cannot write files |

## Hors scope

- Leaderboard multi-modèles
- Atropos export
- Skill auto-update loop
- web_view CI reports

## Definition of Done

- [x] Validate + reload integration spec (publisher Redis mocké + fallback in-memory)
- [x] Eval spec with mock mission artifact
- [x] Pre-commit script in `scripts/pre-commit-atlas-validate`

## Livré vs Restant

**Livré** : `atlas validate` et `--watch` (polling mtime), ValidateRegistry / ValidateTools, eval post-mission, hook pre-commit, gem `redis`, PUBLISH/SUBSCRIBE quand `REDIS_URL` est défini, `subscribe` au boot supervisor.

**Restant** : reload Zeitwerk complet (clear registry + `register_all` seulement) — limite connue, [index](README.md#reste-à-faire).

## Références

- [EPIC-05 Tools](EPIC-05-tools-response.md)
- [EPIC-07 Supervisor](EPIC-07-supervisor.md)
- [EPIC-12 Plugins](EPIC-12-plugins.md)
