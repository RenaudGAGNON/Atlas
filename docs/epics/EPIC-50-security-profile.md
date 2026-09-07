# EPIC-50 — Agent security profile + Policy continuum

**Statut** : Done P3 — 2026-09-02

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 3–4 j |
| **Dépend de** | [EPIC-49](EPIC-49-isolation-continuum.md), [EPIC-27](EPIC-27-policy-gate.md), [EPIC-47](EPIC-47-agents.md) |
| **Bloque** | [EPIC-51](EPIC-51-sandbox-runner.md), [EPIC-55](EPIC-55-taint-behavior.md) |
| **Gems** | `atlas-team`, `atlas-tools`, `atlas-supervisor`, `atlas-admin` |

## Objectif

Porter l’identité de sécurité de l’agent (trust, isolation, presets, réseau, scopes secrets) jusqu’au **control plane** : `AgentDefinition` / `RoleProfile` → `SecurityProfile` → `CapabilityContext` → `PolicyGate`, indépendamment du vrai sandbox OS.

Passer du trust **binaire** (`CapabilityContext#trusted?` = surface CLI/workflow/admin) à un **continuum** `trust_level` × surface × agent.

## Problème actuel (avant)

| Symptôme | Cause |
|----------|-------|
| Trust = surface seulement | `trusted?` ignore l’agent |
| Pas de champ isolation YAML | AgentDefinition limité à role/soul/bindings |
| Policy.yml a `trusted`/`untrusted` | Peu consommé hors shell surface |
| Presets DSH absents | PathPolicy manuel / deny-lists only |

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 50.1 | Champs security agent/role | YAML + `AgentDefinition` / `RoleProfile` / loaders persistents |
| 50.2 | `SecurityProfile` | Résolution `max_restrictive` + invariants (untrusted↛process, danger-full) |
| 50.3 | `CapabilityContext` continuum | `trust_level` + `security_profile` ; `trusted?` = helper |
| 50.4 | PolicyGate | Consomme trust_level / `secrets:mint` / clés policy.yml |
| 50.5 | Defaults surface | cli/admin/workflow trusted+process ; gateway/mcp normal+container ; cron read-only |
| 50.6 | Governance UI | Section `isolation` dans `config/ui/governance.yml` |
| 50.7 | Seeds agents/roles | architect, developer, hacker, adversary, rex, lead, reviewer |

## Périmètre livré

### Modèle

```yaml
agent:
  id: developer
  trust: normal
  isolation: container
  permission_preset: workspace-write
  network_profile: dev-egress
  credential_scopes: [git:repo-write, rubygems:read]
```

- `Atlas::Tools::SecurityProfile` — résolution déterministe
- `CapabilityContext` — champs `trust_level`, `security_profile`
- `config/policy.yml` — `secrets:mint`, `isolation_defaults`

### Operator / UI

- Governance : section Isolation continuum (`isolation_defaults`)

## Hors scope

- Exécution sandbox réelle (EPIC-51)
- Egress proxy forcé (EPIC-52)
- Mint credentials (EPIC-53)

## Critères d'acceptation

- [x] Registry charge/persiste les champs security
- [x] `SecurityProfile.from_agent` + surface defaults
- [x] PolicyGate distingue trusted/untrusted pour caps
- [x] Specs `security_profile_spec`, `agent_registry_spec`
- [x] Presets appliqués via `SessionSecurity.merge_path_policy` (read-only / workspace-write) au build session
- [x] `atlas agent show` / `atlas agent list` affichent le profil isolation

## Fichiers clés

- `gems/atlas-team/.../agent_definition.rb`, `role_profile.rb`, `agent_registry.rb`, `role_yaml_loader.rb`
- `gems/atlas-tools/.../security_profile.rb`, `capability_context.rb`, `policy_gate.rb`
- `config/agents/*.yml`, `config/roles/*.yml`, `config/policy.yml`, `config/ui/governance.yml`
