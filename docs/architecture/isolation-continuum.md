# Isolation Continuum — Architecture

Règle directrice :

> **PolicyGate décide l’autorité. Le sandbox borne le blast radius. Le broker porte les secrets. Aucun des trois ne remplace les autres.**

Voir [EPIC-49](../epics/EPIC-49-isolation-continuum.md) (umbrella) et EPIC-50…55.

## Glossaire

| Terme | Définition |
|-------|------------|
| **trust** | Niveau d’intention / provenance : `trusted` \| `normal` \| `untrusted` |
| **isolation** | Backend de blast radius : `process` \| `container` \| `microvm` |
| **permission_preset** | Capacité FS/shell (parity DSH) : `read-only` \| `workspace-write` \| `danger-full-access` |
| **network_profile** | Profil d’egress déclaratif (`config/network_profiles/*.yml`) |
| **credential_scope** | Scope broker (`git:repo-write`, `rubygems:read`, …) — jamais un secret long-lived dans le guest |
| **security_profile** | Tuple effectif résolu au boot session / spawn subagent |

## Couches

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

## Résolution déterministe

```text
effective = max_restrictive(
  agent.* | role.default_* | surface.default,
  derived_from(trust, credential_scopes, tool_caps, subagent_depth)
)
```

Règles non négociables :

1. Descendance process : mêmes cgroup/ns/LSM (pas UID seul).
2. Workspace = mount/namespace isolé ; path allowlist seule insuffisante (TOCTOU/symlinks).
3. Host Atlas (`gems/`, `config/`, DB) hors guest sauf broker.
4. `danger-full-access` + `process` interdit hors surface `cli` trusted → force `container` min.
5. Subagent : `max_restrictive(parent, child)` ; depth>0 ne descend pas en `process` si parent ≥ `container`.

## Matrice agents (défauts)

| Agent / rôle | trust | isolation | preset | network_profile | credential_scopes |
|--------------|-------|-----------|--------|-----------------|-------------------|
| architect | trusted | process | read-only | deny-all | [] |
| developer | normal | container | workspace-write | dev-egress | git:repo-write, rubygems:read |
| reviewer | trusted | process | read-only | deny-all | [] |
| lead | trusted | process | workspace-write | deny-all | [] |
| rex | trusted | process | read-only | deny-all | [] |
| adversary | untrusted | microvm | read-only | deny-all | [] |
| hacker | untrusted | microvm | workspace-write | pentest-egress | [] |
| MCP external / browser | untrusted | microvm | workspace-write | deny-all / pentest | [] |
| cron surface | trusted | process | read-only | deny-all | [] |
| gateway surface default | normal | container | workspace-write | deny-all | [] |

## Threat model (critères)

| Menace | Mitigation |
|--------|------------|
| Blast radius agent hostile | Continuum isolation + host immutable |
| Kernel shared escape | microVM pour untrusted |
| TOCTOU / symlink / worktree | PathPolicy + workspace mount ns |
| Egress caché (DNS/IP/HTTPS) | Egress proxy domaine + deny default |
| Credential theft | CredentialBroker hors guest |
| Prompt injection → ops autorisées | EPIC-55 taint / behavior (shadow) |
| PolicyGate bug en allow | Défense en profondeur sandbox |

## Points d’accroche code

| Concern | Fichier |
|---------|---------|
| Identité | `gems/atlas-team/.../agent_definition.rb`, `role_profile.rb` |
| Trust continuum | `gems/atlas-tools/.../capability_context.rb` |
| Policy | `gems/atlas-tools/.../policy_gate.rb`, `config/policy.yml` |
| Shell choke point | `gems/atlas-tools/.../core/shell.rb` |
| Ports | `gems/atlas-ports/.../sandbox_runner.rb`, `credential_broker.rb` |
| Boot | `gems/atlas-supervisor/.../boot.rb` |

## État d’implémentation (audit 2026-09-02, maj wiring)

| Epic | Socle | Gaps restants |
|------|-------|---------------|
| **49** | Doc + index + découpage | — |
| **50** | YAML, SecurityProfile, trust_level, PolicyGate, `atlas agent show`, PathPolicy presets | — |
| **51** | Port + shell + Resolver + SubagentSecurity + fail-closed sans bwrap | Seccomp fine-grained |
| **52** | Profiles + EgressProxy + `HttpProxy` + `atlas egress` + wiring SessionSecurity | CONNECT/TLS ; audit runtime_events |
| **53** | Brokers + CLI + ENV sanitisé + GatewayBroker git/HTTPS | Audit mint → session log |
| **54** | Container + **Firecracker réel** (`bin/install-firecracker`, doctor) | Warm pool ; tap net ; jailer default |
| **55** | TaintTracker + injection SessionSecurity default | Taint FS ; multi-tools |
| **65** | Tool packs ; **Firecracker-first** pour untrusted ; kern optionnel sur `container` | Pack.yml force-microvm |

Specs continuum + `session_security_spec` : **verts**.
