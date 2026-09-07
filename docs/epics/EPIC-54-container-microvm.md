# EPIC-54 — Container + microVM backends

**Statut** : Done P3 — 2026-09-02 (Firecracker exec réel + install)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 1,5–2 semaines |
| **Dépend de** | [EPIC-51](EPIC-51-sandbox-runner.md), [EPIC-52](EPIC-52-egress-gateway.md), [EPIC-53](EPIC-53-credential-broker.md) |
| **Gems** | `atlas-tools`, `atlas-cli` |

## Objectif

Backends **forts** du continuum :

| Backend | Quand | Mécanisme |
|---------|-------|-----------|
| `container` | agents `normal` | OCI rootless (Podman/Docker), pas de docker.sock |
| `microvm` | `untrusted` / high impact | **Firecracker** + kernel + rootfs Atlas ; **jamais** de fallback host |

## Stories

| ID | Story | Done when |
|----|-------|-----------|
| 54.1 | ContainerSandbox | podman/docker réel ; deny si absent |
| 54.2 | Interdits mounts | Refuse docker.sock paths |
| 54.3 | MicrovmSandbox | Boot Firecracker `--config-file`, drive workspace, `atlas-init`, capture stdout/stderr/exit |
| 54.4 | Install | `bin/install-firecracker` (binaries + kernel CI + rootfs ext4) |
| 54.5 | Config / doctor | `config/sandbox/firecracker.yml`, `atlas doctor` check firecracker |
| 54.6 | Live spec | `ATLAS_LIVE_FIRECRACKER=1` exécute une vraie commande dans la microVM |
| 54.7 | Mapping agents | hacker / adversary → microvm |

## Périmètre livré

- `Sandbox::MicrovmSandbox` (exec réel, fail-closed sans KVM/artefacts)
- `Sandbox::FirecrackerConfig`
- `bin/install-firecracker`, `scripts/firecracker/atlas-init`
- Doc : [setup.md — Firecracker](../setup.md)

## Hors scope / reste

- [ ] Warm pool / reuse microVM (~100ms)
- [ ] Tap networking guest (`ATLAS_FC_NET`)
- [ ] Jailer path activé par défaut en prod (`ATLAS_FC_USE_JAILER=1` documenté)

## Critères d'acceptation

- [x] Container sans runtime → deny
- [x] MicroVM sans KVM/firecracker/kernel/rootfs → deny explicite (liste `missing`)
- [x] MicroVM avec artefacts + KVM → exec réel dans le guest (pas de placeholder)
- [x] Install documentée + script
- [x] Specs sans double/mock sur MicrovmSandbox ; live gate `ATLAS_LIVE_FIRECRACKER`

## Fichiers clés

- `gems/atlas-tools/lib/atlas/tools/sandbox/microvm_sandbox.rb`
- `gems/atlas-tools/lib/atlas/tools/sandbox/firecracker_config.rb`
- `bin/install-firecracker`
- `scripts/firecracker/atlas-init`
- `config/sandbox/firecracker.yml`
- `docs/setup.md`
