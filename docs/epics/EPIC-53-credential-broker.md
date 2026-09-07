# EPIC-53 — Credential broker + secret gateway

**Statut** : Done P3 — 2026-09-02 (port + brokers ; git proxy opérationnel partiel)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-51](EPIC-51-sandbox-runner.md), [EPIC-27](EPIC-27-policy-gate.md), [EPIC-42](EPIC-42-privacy.md) |
| **Bloque** | [EPIC-54](EPIC-54-container-microvm.md) (pas de secrets dans guest) |
| **Gems** | `atlas-ports`, `atlas-tools`, `atlas-mcp`, `atlas-supervisor`, `atlas-cli` |

## Objectif

Aucun secret **long-lived** dans le guest (sandbox). L’agent demande une *opération* scopée ; un **CredentialBroker** host mint un handle court / one-shot ; un **gateway** exécute git/HTTPS/MCP avec les credentials host.

Modèle aligné Claude Code web : credentials hors sandbox + proxy.

```text
Agent (sandbox)
  │ request: action + scope
  ▼
CredentialBroker (host)
  │ PolicyGate + credential_scopes agent
  │ mint short-lived
  ▼
CredentialGateway (proxy)
  ▼
External service
```

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 53.1 | Port | `Atlas::Ports::CredentialBroker` (`mint`, `proxy`, `scopes_for`) |
| 53.2 | DenyAllBroker | Default prod — tout deny |
| 53.3 | EnvBroker | Dev : mint handle si ENV présente ; **ne copie pas** le token dans le guest |
| 53.4 | GatewayBroker | Extension EnvBroker (`via: credential-gateway`) |
| 53.5 | Policy | Cap `secrets:mint` dans Capabilities + policy.yml |
| 53.6 | MCP | `AuthPolicy.request_headers` accepte `broker:` |
| 53.7 | CLI | `atlas credentials scopes`, `atlas credentials mint --dry-run` |

## Périmètre livré

- Ports + `CredentialBrokers::{DenyAll,Env,Gateway}`
- CLI subcommand `credentials`
- MCP path broker-aware (rétrocompat token_env)

## Hors scope / reste

- [ ] Git proxy réel (clone/push sans token guest) — `proxy(kind: "git")` stub success only
- [ ] HTTPS proxy authentifié branché sur EgressProxy
- [ ] Audit mint → `runtime_events` / session log
- [ ] Wiring Boot : DenyAll par défaut injecté dans ExecutionContext
- [ ] Interdire ENV secrets dans sandbox env merge (HostRunner merge encore `ENV.to_h`)

## Critères d'acceptation

- [x] Default DenyAll
- [x] Mint hors `credential_scopes` → deny
- [x] Specs broker + MCP auth
- [x] CLI `credentials` enregistré
- [x] HostRunner : `unsetenv_others` + allowlist ENV (pas de secrets host)
- [x] `GatewayBroker` git/HTTPS proxy host-side (credentials hors guest)
- [ ] Audit mint → `runtime_events` / session log

## Fichiers clés

- `gems/atlas-ports/.../credential_broker.rb`
- `gems/atlas-tools/.../credential_broker.rb`
- `gems/atlas-mcp/.../auth_policy.rb`
- `gems/atlas-cli/.../replay_commands.rb` (`Commands::Credentials`)
- `config/policy.yml` (`secrets:mint`)
