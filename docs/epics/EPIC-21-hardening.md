# EPIC-21 — Hardening + Discord live-ready + MCP HTTP (P2-slice)

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 2 jours |
| **Dépend de** | [EPIC-11](EPIC-11-discord.md), [EPIC-15](EPIC-15-codegraph-mcp.md), [EPIC-20](EPIC-20-swarm-lite-webview.md) |
| **Gems** | `atlas-gateway`, `atlas-mcp`, `atlas-swarm`, `atlas-cli` |

## Objectif

Fermer les leftovers **testables sans secrets ni GPU** :

1. **Discord live-ready** — enregistrement slash + notify mission via protocole subprocess quand les env sont posées. Pas d'E2E live (token utilisateur requis).
2. **MCP HTTP JSON-RPC** — `transport: http` + `url:` (bearer optionnel). OAuth interactif toujours rejeté.
3. **Swarm heartbeat TTL** — agents expirés marqués stale, claim refusé. Toujours same-host / shared DB.

## Périmètre livré

### Phase A — Discord live-ready (sans E2E live)

- `atlas gateway start` enregistre `/new`, `/model`, `/stop`, `/usage` si `DISCORD_APPLICATION_ID` **et** `DISCORD_BOT_TOKEN` sont présents.
- Absent → skip (pas d'échec CI). Échec API Discord → warning stderr, le gateway continue.
- Réutilise `Atlas::Gateway::SlashCommandRegistrar` (script `scripts/register_discord_slash_commands.rb` aussi).
- `HandleMissionNotify` émet un message protocole `send_message` (subprocess worker).
- Complétion mission/workflow : CLI publie sur le bus (`REDIS_URL` + `DISCORD_NOTIFY_CHANNEL`) ; le gateway subscribe et poste.
- Specs : HTTP Discord mocké ; mission-complete → `send_message` protocole. **Aucun appel API Discord en CI.**

### Phase B — MCP HTTP transport

- `config/mcp.yml` : `transport: http` + `url:` (inféré si `url` seul).
- Client POST JSON-RPC ; header `Authorization: Bearer` si `auth.token_env` (EPIC-19 / EPIC-15 bearer).
- Spec : serveur WEBrick in-process.
- `auth.type: oauth` → `:MCP_OAUTH_UNSUPPORTED` (pas de dance interactive).

### Phase C — Swarm heartbeat expiry

- TTL heartbeat (`ATLAS_SWARM_HEARTBEAT_TTL`, défaut 60s).
- `atlas swarm status` marque `stale: true` / `freshness: stale`.
- Spec : un agent expiré **ne peut pas** claim un task.
- Toujours **same-host / shared DB** — pas de discovery multi-hôtes.

## Hors scope (toujours)

- Atropos GPU / boucle RL
- OAuth MCP interactif (authorization server)
- Admin React SPA
- Swarm multi-host fleet discovery (UDP/mDNS)

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 21.1 | Slash register | Credentials présentes → PUT Discord mocké ; absentes → skip, CI vert |
| 21.2 | Mission notify | Complétion → protocole `send_message` émis |
| 21.3 | MCP HTTP | `transport: http` + mock WEBrick → tool dispatchable + bearer |
| 21.4 | OAuth reject | Serveur `auth.type: oauth` → `:MCP_OAUTH_UNSUPPORTED` |
| 21.5 | Heartbeat TTL | Agent expiré ne claim pas ; `swarm status` le marque stale |
| 21.6 | Same-host | Status : `multi_host: false`, `discovery: false` |

## Manual live checklist (Discord)

Nécessite un token bot réel — **jamais en CI**, jamais commité, jamais imprimé.

### A. Portal + secrets

1. [Discord Developer Portal](https://discord.com/developers/applications) : créer une application + un bot.
2. Privileged Gateway Intents : **Message Content Intent** ON. Server Members n'est **pas** requis (le worker demande `UNPRIVILEGED | MESSAGE_CONTENT`).
3. OAuth2 URL Generator : scopes `bot` + `applications.commands`, permission Send Messages. Inviter sur un serveur de test. Le bot doit partager un serveur avec vous pour accepter un DM.
4. Copier `.env.example` → `.env` (gitignoré). Renseigner `DISCORD_BOT_TOKEN` et `DISCORD_APPLICATION_ID` (onglet General Information / Bot). Jamais committer `.env`.

### B. Preflight token (automatisable)

```bash
# charge .env s'il existe sans écraser un ENV déjà posé
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway preflight
# équivalent :
# bundle exec ruby scripts/discord_live_preflight.rb
```

Attendu : `Discord token OK — bot <name> (<id>)`. Le token n'apparaît jamais. Sans token → exit 1, CI n'appelle pas cette commande.

Optionnel : enregistrer les slash sans démarrer le gateway :

```bash
bundle exec ruby scripts/register_discord_slash_commands.rb
```

### C. Allowlist / pairing

5. Discord → User Settings → Advanced → Developer Mode. Clic droit sur votre avatar → Copy User ID.
6. Soit ajouter l'ID dans `allowed_users` de `config/gateway/discord.yml` et redémarrer, soit DM le `pairing_code` (défaut `ATLAS-PAIR`) : pairing **en mémoire** pour ce process ; persister via `allowed_users`.

### D. Gateway live

7. `RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway setup` — template + intents.
8. `RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway start` — stderr : `Discord slash commands registered: new, model, stop, usage` (si APPLICATION_ID) puis `Discord gateway ready`.
9. DM depuis un user **inconnu** → instructions de pairing uniquement (pas de RunTurn).
10. DM `ATLAS-PAIR` → `Paired for this process…`. Puis un vrai message → MockProvider `Atlas gateway reply.` (ou le LLM si `OPENAI_API_KEY`).
11. Slash `/new`, `/model <name>`, `/usage`. `/stop` interrompt un tour **actif** ; avec MockProvider la réponse est instantanée → souvent `No active turn to interrupt` (couvert par spec).
12. Optionnel notify : `REDIS_URL` + `DISCORD_NOTIFY_CHANNEL` (Copy Channel ID). Autre terminal, gateway toujours up :

```bash
bundle exec ruby exe/atlas workflow run examples/workflows/gmail_triage.yml
```

Attendu : message mission completed sur le channel.

13. Tuer le PID `discord_worker` → le bridge respawn (max 3). Logs : `Discord worker exited`.
14. Sans token : `bundle exec rspec` reste vert (preflight / register mockés, jamais d'appel Discord en CI).

## CLI / démo (sans secrets)

```bash
# Discord setup (pas de token requis)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway setup

# Discord live preflight (token requis — jamais CI)
# RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway preflight

# MCP HTTP — config exemple dans config/mcp.yml (commenté)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas mcp list

# Swarm lite + heartbeat (même DB / même hôte)
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas swarm register --role developer --team dev
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas swarm status
```

## Definition of Done (P2-slice)

- [x] Slash register optionnel au `gateway start` (mock HTTP, skip sans token)
- [x] Mission complete → protocole `send_message`
- [x] Checklist live Discord (intents, pairing, /stop, notify)
- [x] `atlas gateway preflight` + script (GET `/users/@me`, jamais CI)
- [x] Pairing code → allowlist in-memory (persist via `allowed_users`)
- [x] MCP `transport: http` + spec WEBrick + bearer
- [x] OAuth interactif toujours rejeté
- [x] Heartbeat TTL + claim refusé + status stale
- [x] Doc : same-host only
- [ ] E2E Discord live (humain + token : DM / slash / notify — hors CI)
- [ ] Atropos GPU, OAuth MCP interactif, Admin React, Swarm multi-hôtes

## Livré vs Restant

**Livré** : chemin Discord complet *quand les env sont posées* ; preflight token ; pairing in-memory ; MCP HTTP JSON-RPC ; expiry heartbeat Swarm lite.

**Restant (honnête)** : passage humain des DM/slash/notify (token opérateur), Atropos GPU, dance OAuth MCP, Admin React SPA, discovery flotte — P3, [index](README.md#reste-à-faire).

## Références

- [EPIC-11 Discord](EPIC-11-discord.md)
- [EPIC-15 Codegraph + MCP](EPIC-15-codegraph-mcp.md)
- [EPIC-20 Swarm lite](EPIC-20-swarm-lite-webview.md)
