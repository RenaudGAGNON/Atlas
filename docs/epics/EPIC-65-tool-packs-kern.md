# EPIC-65 — Ruby tool packs + sandbox continuum (Firecracker-first)

**Statut** : Done P3+ — 2026-09-17 (plan sandbox clarifié : Firecracker prioritaire)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Gems** | `atlas-tools`, `atlas-supervisor`, `atlas-cli`, `atlas-team` |
| **Dépend de** | [EPIC-51](EPIC-51-sandbox-runner.md), [EPIC-50](EPIC-50-security-profile.md), [EPIC-54](EPIC-54-container-microvm.md), EPIC-05 |

## Objectif

Commandes récurrentes / réutilisables comme **tools Ruby** découpés par fonction, enregistrés sous `tools/packs/`, exécutés via le **SandboxRunner** du continuum d’isolation, autorisés par rôle/agent + guardrails, chaînés via workflows.

## Décision sandbox (mise à jour)

| Besoin | Backend | Pourquoi |
|--------|---------|----------|
| Code **untrusted** / high impact / tool packs shell | **`microvm` → Firecracker** | Frontière hypervisor ; déjà livré EPIC-54 ; fail-closed sans KVM |
| Agents `normal` (developer), latence faible | `container` → **kern** (si dispo) sinon podman/docker | Usable pour semi-trusted ; **pas** un mur multi-tenant |
| Agents `trusted` read-only | `process` (+ bwrap) | Blast radius limité, pas de guest |

> [kern](https://getkern.dev/#install) le dit explicitement : ce n’est **pas** adapté au code hostile multi-tenant — pour ça, microVM (Firecracker) ou gVisor. Atlas aligne donc le plan tool packs sur **Firecracker comme sandbox fort**, kern comme accélérateur optionnel du palier `container` seulement.

```text
sandbox.run_script / shell
  → SecurityProfile#isolation
      microvm  → MicrovmSandbox (Firecracker)     ← défaut untrusted / hacker / adversary
      container → KernSandbox | ContainerSandbox  ← normal / developer (kern preferré si installé)
      process   → ProcessSandbox                  ← trusted
```

## Périmètre livré

- `ToolPackLoader` + directory `tools/packs/`
- Packs exemples `text` + `sandbox_ops`
- `KernSandbox` = **backend optionnel** du palier `container` (pas un remplacement Firecracker)
- Resolver inchangé : isolation agent → backend ; Firecracker déjà sur `microvm`
- RoleToolRegistry : caps depuis définitions + overlay agent `tools.allow/deny`
- Workflow bridge `PackBridge` + `examples/workflows/text_pipeline.yml`
- CLI `atlas tool list|show|doctor` + `atlas doctor` (firecracker **et** kern)
- Doc [`docs/tools-packs.md`](../tools-packs.md)

## Plan suivi (sandbox)

| Priorité | Action | Statut |
|----------|--------|--------|
| P0 | Tool packs + auth rôle/agent | Done |
| P0 | Exécution shell packs via `ctx.sandbox_runner` (hérite isolation agent) | Done |
| P1 | Documenter Firecracker-first ; kern = container-only | **Done (cette MAJ)** |
| P2 | Warm pool Firecracker (~100ms) pour tool-calls fréquents | EPIC-54 hors scope |
| P2 | Packs `untrusted` forcent `isolation: microvm` au niveau pack.yml | Future |
| P3 | kern warm / image Atlas dédiée pour developer container | Optional |

## Hors scope

- Marketplace distant de packs
- Auto-génération de tools depuis NL
- Remplacer Firecracker par kern pour `untrusted`
- GPU / privileged profiles
