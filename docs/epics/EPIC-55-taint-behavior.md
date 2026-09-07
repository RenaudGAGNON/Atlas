# EPIC-55 — Intent / taint / behavior (shadow)

**Statut** : Done P3 — 2026-09-02 (shadow ; enforce opt-in)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Durée estimée** | 3–5 j (shadow) ; enforce itératif |
| **Dépend de** | [EPIC-50](EPIC-50-security-profile.md) |
| **Gems** | `atlas-tools`, `atlas-runtime` |

## Objectif

Couvrir le trou « **autorisé mais dangereux** » : un agent developer avec `workspace-write` + github peut, via prompt injection :

```text
clone malicious repo → read README → exec build → modify → commit
```

Toutes les ops passent PolicyGate. Le problème n’est plus seulement Authorization mais **Intent + provenance + taint + behavior**.

Mode **shadow** par défaut : observer / auditer sans bloquer (`ATLAS_TAINT_SHADOW=1`).

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 55.1 | Config déclarative | `config/taint.yml` (patterns, `on_match`) — style policy inspectable (OWASP ACS-like) |
| 55.2 | TaintTracker | Fenêtre d’historique tool calls + match multi-regex |
| 55.3 | Provenance | Dérive trust depuis `security_profile` / `subagent_depth` |
| 55.4 | Shell hook | `Core#shell` appelle `observe` ; enforce si shadow off |
| 55.5 | Specs | Shadow allow ; enforce deny |

## Périmètre livré

- `Atlas::Tools::TaintTracker`
- Patterns défaut : `clone_exec`, `curl_exec`
- Branché dans `Core#shell` si `ctx.taint_tracker` présent

## Hors scope / reste

- [ ] Wiring Boot : injecter TaintTracker dans tout ExecutionContext
- [ ] Propagation taint FS (fichiers issus d’un clone marqués dirty)
- [ ] Behavior budgets multi-tools au-delà du shell
- [ ] Approval waterfall automatique sur match
- [ ] Préfixe memory untrusted déjà existant — pas unifié avec TaintTracker
- [ ] Export ACS / OpenTelemetry events

## Critères d'acceptation

- [x] Shadow : match → decision allow, `enforce: false`
- [x] Enforce opt-in (`shadow: false`) → deny / require_approval selon config
- [x] Specs `taint_tracker_spec`
- [x] Tracker injecté par défaut via `SessionSecurity` / Registry / mission / workflow / subagent
- [ ] Couverture write_file / invoke_subagent / MCP tools (shell only)
- [ ] Propagation taint FS

## Fichiers clés

- `config/taint.yml`
- `gems/atlas-tools/lib/atlas/tools/taint_tracker.rb`
- `gems/atlas-tools/lib/atlas/tools/core/shell.rb`
