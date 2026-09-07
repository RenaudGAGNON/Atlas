# EPIC-49 — Isolation Continuum (umbrella / architecture)

**Statut** : Done P3 — 2026-09-02

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 1–2 j (doc) |
| **Dépend de** | [EPIC-27](EPIC-27-policy-gate.md), [EPIC-37](EPIC-37-guardrails.md), [EPIC-47](EPIC-47-agents.md) |
| **Bloque** | [EPIC-50](EPIC-50-security-profile.md) … [EPIC-55](EPIC-55-taint-behavior.md) |
| **Gem** | docs only |

## Objectif

Définir l’architecture **Isolation Continuum** pour Atlas Agent OS : un continuum d’isolation (process → container → microVM) piloté par policy, plutôt qu’un choix unique « Linux permissions OU microVM ».

Atlas possède déjà un **control plane** mature (rôles, `PolicyGate`, guardrails, approvals, privacy) et un **execution plane** soft (shell in-process). Cette epic fixe le modèle cible et le découpage livrable — **sans code runtime**.

## Principe directeur

> **PolicyGate décide l’autorité. Le sandbox borne le blast radius. Le broker porte les secrets. Aucun des trois ne remplace les autres.**

```mermaid
flowchart TB
  subgraph control [Control plane]
    AgentId[AgentDefinition]
    Role[RoleProfile]
    PG[PolicyGate]
    GR[Guardrails]
    AP[DurableHumanApproval]
  end
  subgraph exec [Execution plane]
    SR[SandboxRunner]
    Process[process]
    Container[container]
    MicroVM[microvm]
    CB[CredentialBroker]
    EG[EgressProxy]
  end
  AgentId --> PG
  Role --> PG
  PG -->|allow| SR
  SR --> Process
  SR --> Container
  SR --> MicroVM
  SR --> CB
  SR --> EG
```

## Trois axes orthogonaux

| Axe | Valeurs | Rôle |
|-----|---------|------|
| **trust** | `trusted` \| `normal` \| `untrusted` | Intent / provenance |
| **isolation** | `process` \| `container` \| `microvm` | Blast radius (backend) |
| **permission_preset** | `read-only` \| `workspace-write` \| `danger-full-access` | Capacité FS/shell (parity DSH) |

Complétés par `network_profile` et `credential_scopes`.

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 49.1 | Doc d’archi publiée | `docs/architecture/isolation-continuum.md` : glossaire, threat model, matrice agents, points d’accroche |
| 49.2 | Découpage enfants | EPIC-50…55 rédigées, ordonnées, dépendances claires |
| 49.3 | Index backlog | `docs/epics/README.md` + `deepseek-harness-parity.md` mis à jour |

## Périmètre livré

- [docs/architecture/isolation-continuum.md](../architecture/isolation-continuum.md)
- Epics enfants 50–55
- Lien DSH parity (« Sandbox OS + permission presets »)
- Règles non négociables documentées (descendance process, workspace mount, host hors guest, danger-full+process, héritage subagent)

## Hors scope

- Implémentation `SandboxRunner` / broker / egress (EPIC-51+)
- « Tout microVM »
- Remplacer PolicyGate / hooks / checkpoints
- Temporal / multi-host swarm / GPU passthrough

## Critères d'acceptation

- [x] Doc d’archi avec matrice agents et threat model
- [x] Epics enfants référencées et ordonnées (49 → 50 → 51 → 52∥53 → 54 ; 55 parallèle)
- [x] Index README + deepseek-harness-parity

## Docs

- [isolation-continuum.md](../architecture/isolation-continuum.md)
- [deepseek-harness-parity.md](../deepseek-harness-parity.md)
- [prompt_chaining.md](../articles/prompt_chaining.md) — execution plane Compass vs Atlas
