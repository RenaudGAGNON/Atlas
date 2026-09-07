# Démarrer Atlas

Mode recommandé : **Docker** (Postgres + Redis) + **OpenRouter**.

## Docker + OpenRouter

1. `cp .env.example .env` si le fichier n’existe pas encore.
2. Dans `.env`, colle ta clé : `OPENROUTER_API_KEY=` ([openrouter.ai/keys](https://openrouter.ai/keys)).
3. Si 5432 ou 6379 sont déjà pris, décommente `ATLAS_POSTGRES_PORT` / `ATLAS_REDIS_PORT` et aligne `DATABASE_URL` / `REDIS_URL`.

```bash
bin/setup --docker
./bin/atlas doctor
./bin/atlas chat --team dev --as architect
```

La CLI n’est pas dans le PATH global : utilise `./bin/atlas …` (ou `bundle exec ruby exe/atlas …`).

`bin/setup --docker --optional` démarre aussi Qdrant et Neo4j.

## Solo (sans Docker, LLM mock)

```bash
bin/setup --solo
atlas doctor
atlas chat --team dev
```

Tu parles à l’orchestrateur **architect** de la team `dev`. Il peut router vers `developer` / `reviewer`.

## Firecracker microVM (isolation `microvm`)

Agents `untrusted` (ex. `hacker`, `adversary`) utilisent le backend **Firecracker**. Pas de fallback host.

### Prérequis

- Linux **x86_64** ou **aarch64**
- **KVM** : `/dev/kvm` lisible/inscriptible par l’utilisateur Atlas
- `curl`, `tar`, `mke2fs` (`e2fsprogs`)
- Docker recommandé pour construire le rootfs agent (sinon Alpine minirootfs)

Vérifier KVM :

```bash
ls -l /dev/kvm
# si absent: sudo modprobe kvm   # nécessite CPU/host avec virtualisation
# ACL: sudo setfacl -m u:${USER}:rw /dev/kvm
# ou groupe: sudo usermod -aG kvm $USER && newgrp kvm
```

Sur une VM cloud, active la **nested virtualization** ou utilise une instance **metal**.

### Installation

```bash
bin/install-firecracker
source ~/.atlas/firecracker/paths.env   # optionnel
./bin/atlas doctor                      # check "firecracker"
```

Artefacts sous `~/.atlas/firecracker/` (override `ATLAS_FC_HOME`) :

| Fichier | Rôle |
|---------|------|
| `bin/firecracker` | VMM |
| `bin/jailer` | Isolation process (prod) |
| `images/vmlinux.bin` | Kernel guest (CI Firecracker) |
| `images/atlas-agent.rootfs.ext4` | Rootfs + `/sbin/atlas-init` |

Config : [`config/sandbox/firecracker.yml`](../config/sandbox/firecracker.yml). Variables : `ATLAS_FC_FIRECRACKER`, `ATLAS_FC_KERNEL`, `ATLAS_FC_ROOTFS`, `ATLAS_FC_USE_JAILER=1`.

### Test live (vrai boot microVM)

```bash
ATLAS_LIVE_FIRECRACKER=1 bundle exec rspec gems/atlas-tools/spec/microvm_live_spec.rb
```

### Flags utiles (`.env`)

| Variable | Effet |
|----------|--------|
| `ATLAS_FC_HOME` | Racine artefacts Firecracker |
| `ATLAS_FC_USE_JAILER=1` | Préférer jailer (hôte dédié) |
| `ATLAS_LIVE_FIRECRACKER=1` | Active le spec live microVM |
| `ATLAS_ALLOW_HOST_SHELL=1` | Fallback process sans bwrap (jamais pour microVM) |

---

## Discord

1. Crée un bot (Message Content Intent).
2. Dans `.env` : `DISCORD_BOT_TOKEN` et `DISCORD_APPLICATION_ID`.
3. Mappe un channel à une team :

```bash
./bin/atlas setup --discord-channel YOUR_CHANNEL_SNOWFLAKE --team dev
./bin/atlas gateway preflight
./bin/atlas gateway start
```

DM le bot avec le code `ATLAS-PAIR` (voir `config/gateway/discord.yml`). Persiste ton user id dans `allowed_users`.

Commandes slash : `/team`, `/new`, `/model`, `/stop`, `/usage`.

## Fichiers à connaître

| Fichier | Rôle |
|---------|------|
| `.env` | Secrets et flags runtime (**jamais commit**) |
| `config/org.yml` | Services, orchestrateur, channels Discord, escalade |
| `config/teams/*.yml` | Teams et workflows |
| `config/roles/*.yml` + `*.md` | Toolsets + souls (clarify / plan / review) |
| `config/policy.yml` | allow / deny / approval |
| `config/guardrails.yml` | Patterns shell, profondeur subagent |
| `config/hooks.yml` | Scripts déterministes (voir [hooks](hooks.md)) |
| `config/sandbox/firecracker.yml` | Chemins kernel/rootfs/VMM microVM |
| `config/router.yml` | Modèle par rôle |

## Flags utiles (`.env`)

| Variable | Effet |
|----------|--------|
| `ATLAS_DEV_MOCK=1` | Pas de clé LLM, MockProvider |
| `ATLAS_AUTO_APPROVE=1` | Shell/tools auto-approuvés (dev solo) |
| `ATLAS_POLICY_SHADOW=1` | Policy loguée, non bloquante |
| `RUBY_YJIT_ENABLE=1` | YJIT (recommandé) |

Sans `DATABASE_URL`, Atlas utilise `~/.atlas/profiles/default/atlas.db`.
