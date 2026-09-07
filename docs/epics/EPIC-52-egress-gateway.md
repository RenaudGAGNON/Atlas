# EPIC-52 — Egress gateway + network profiles

**Statut** : Done P3 — 2026-09-02 (profiles + gate ; proxy HTTP local stub)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 4–5 j |
| **Dépend de** | [EPIC-51](EPIC-51-sandbox-runner.md), [EPIC-37](EPIC-37-guardrails.md) |
| **Bloque** | [EPIC-54](EPIC-54-container-microvm.md) (réseau guest) |
| **Gems** | `atlas-tools`, `atlas-gateway`, config |

## Objectif

Remplacer la vision « firewall IP/port seul » par des **network profiles** déclaratifs + **egress proxy** domaine-aware. Dans le sandbox : pas de net direct ; trafic HTTP(S) via proxy host qui enforce l’allowlist.

`ShellFilter.allow_hosts` reste une **défense en profondeur**, plus la seule barrière.

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 52.1 | YAML profiles | `config/network_profiles/{deny-all,dev-egress,pentest-egress}.yml` |
| 52.2 | Loader | `NetworkProfile.load(id)` + `host_allowed?` |
| 52.3 | EgressProxy | allow/deny + audit callback (`Event`) |
| 52.4 | Env sandbox | `HTTP(S)_PROXY` depuis `proxy_url` du profil |
| 52.5 | Specs | deny-all bloque ; dev-egress allowlist github/rubygems |

## Périmètre livré

### Profiles

| Profile | Comportement |
|---------|----------------|
| `deny-all` | Aucun host |
| `dev-egress` | github.com, rubygems.org, npmjs.org + proxy `127.0.0.1:19443` |
| `pentest-egress` | github + NVD/CVE + proxy |

### Code

- `Atlas::Tools::NetworkProfile`
- `Atlas::Tools::EgressProxy`

## Hors scope / reste

- [ ] Processus proxy HTTP réel dans `atlas-gateway` (écoute 19443, DNS, MITM-free forward)
- [ ] Forcer `--unshare-net` + only-proxy dans ProcessSandbox quand profile ≠ deny-all
- [ ] Wiring automatique `network_profile` agent → `ExecutionContext#network_env` / `allow_hosts` au Boot
- [ ] Persist audit events dans `runtime_events`

## Critères d'acceptation

- [x] `deny-all` bloque tout host
- [x] `dev-egress` allowlist domaines
- [x] Specs `egress_proxy_spec`
- [x] Proxy daemon `Atlas::Tools::Egress::HttpProxy` + `atlas egress start|check`
- [x] Wiring `network_profile` → `allow_hosts` / `network_env` via `SessionSecurity`
- [ ] TLS CONNECT passthrough (HTTP only pour l’instant)
- [ ] Persist audit events dans `runtime_events`

## Fichiers clés

- `config/network_profiles/*.yml`
- `gems/atlas-tools/lib/atlas/tools/network_profile.rb`
- `gems/atlas-tools/lib/atlas/tools/egress_proxy.rb`
