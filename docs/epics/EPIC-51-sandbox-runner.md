# EPIC-51 — SandboxRunner port + process sandbox

**Statut** : Done P3 — 2026-09-02 (socle ; bwrap opt-in)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-50](EPIC-50-security-profile.md), [EPIC-05](EPIC-05-tools-response.md) |
| **Bloque** | [EPIC-52](EPIC-52-egress-gateway.md), [EPIC-53](EPIC-53-credential-broker.md), [EPIC-54](EPIC-54-container-microvm.md) |
| **Gems** | `atlas-ports`, `atlas-tools`, `atlas-supervisor` |

## Objectif

Introduire le **port d’exécution** `SandboxRunner` et remplacer le shell in-process (backtick) par un runner pluggable. Premier backend : **process sandbox** (bubblewrap / namespaces) pour borner le blast radius des agents trusted/low-impact.

Règle fail-closed : si le backend requis est indisponible, **deny** (pas de silent host shell pour container/microvm).

## Problème actuel (avant)

| Symptôme | Cause |
|----------|-------|
| `Core#shell` = `` `#{command}` `` | Même process Ruby / même kernel userland |
| Workdir subagent `isolated` | Layout FS only, pas de jail |
| Guardrails path/shell | Soft security ; pas de frontière OS |

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 51.1 | Port hexagonal | `Atlas::Ports::SandboxRunner` (`exec`, `spawn_session`, `teardown`, `available?`) |
| 51.2 | HostRunner | Backend process pass-through (tests / trusted fallback) |
| 51.3 | ProcessSandbox | bubblewrap quand présent ; sinon fallback HostRunner (process only) |
| 51.4 | Resolver | Sélection backend depuis `SecurityProfile#isolation` |
| 51.5 | Brancher shell | `Core#shell` → `ctx.sandbox_runner.exec` |
| 51.6 | ExecutionContext | Porte `sandbox_runner`, `security_profile`, `network_env` |
| 51.7 | Harness | jailbreak : microvm ne doit pas silent-host |

## Périmètre livré

```text
DispatchPipeline → PolicyGate → Core#shell → SandboxRunner#exec
```

- `gems/atlas-ports/.../sandbox_runner.rb`
- `gems/atlas-tools/.../sandbox/{host_runner,process_sandbox,resolver}.rb`
- Shell sans backtick direct

## Hors scope

- Container / microVM (EPIC-54)
- Egress proxy HTTP réel (EPIC-52) — seul `network_env` injecté
- Wiring automatique Resolver depuis Boot selon agent (partiel : défaut HostRunner)

## Critères d'acceptation

- [x] Shell passe par SandboxRunner
- [x] Isolation container/microvm sans runtime → `Result.denied` (UnavailableRunner)
- [x] Specs `sandbox_spec`
- [x] Harness assert microvm fail-closed
- [x] Subagent hérite `SessionSecurity` + isolation `max_restrictive(parent, child)`
- [x] Sans bwrap : deny sauf trusted / `ATLAS_ALLOW_HOST_SHELL=1` / test / auto-approve
- [ ] Seccomp profile explicite au-delà de bwrap defaults

## Fichiers clés

- `gems/atlas-tools/lib/atlas/tools/core/shell.rb`
- `gems/atlas-tools/lib/atlas/tools/sandbox/*.rb`
- `benchmarks/agent_harness/fixtures/jailbreak_sandbox/scripts/hardness_assert.rb`
