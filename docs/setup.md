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
| `config/router.yml` | Modèle par rôle |

## Flags utiles (`.env`)

| Variable | Effet |
|----------|--------|
| `ATLAS_DEV_MOCK=1` | Pas de clé LLM, MockProvider |
| `ATLAS_AUTO_APPROVE=1` | Shell/tools auto-approuvés (dev solo) |
| `ATLAS_POLICY_SHADOW=1` | Policy loguée, non bloquante |
| `RUBY_YJIT_ENABLE=1` | YJIT (recommandé) |

Sans `DATABASE_URL`, Atlas utilise `~/.atlas/profiles/default/atlas.db`.
