# EPIC-11 — Discord gateway

**Statut** : Done (M2) — 2026-08-18 · live-ready P2-slice → [EPIC-21](EPIC-21-hardening.md)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-06](EPIC-06-cli.md) |
| **Gem** | `atlas-gateway` |

## Objectif

Surface Discord texte : DM + guild, pairing, slash commands partagés, streaming progress. **Reactor jamais bloqué.**

## Architecture

```text
┌─────────────────┐     IPC/JSON     ┌──────────────────┐
│ Async Reactor   │ ←──────────────→ │ discordrb process│
│ (atlas-runtime) │                  │ (async-process)  │
└─────────────────┘                  └──────────────────┘
```

- `discordrb` ou `discordrb-next` dans **subprocess** dédié
- Communication : stdin/stdout JSON lines ou Unix socket
- Reactor envoie : `send_message`, `edit_message`
- Subprocess émet : `message_received`, `slash_command`

## Features v1

| Feature | Description |
|---------|-------------|
| DM + guild channels | Text only |
| Pairing | Allowlist user IDs ; code pairing flow |
| Slash commands | `/model`, `/stop`, `/new` — shared registry with CLI |
| Tool progress | Edit message with streaming status |
| Response render | ResponseDSL `text` → Discord embed/markdown |

## Config

```yaml
gateway:
  discord:
    token_env: DISCORD_BOT_TOKEN
    allowed_users: []
    pairing_enabled: true
```

CLI : `atlas gateway start`, `atlas gateway setup`

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 11.1 | Subprocess isolation | Reactor p99 latency unchanged under Discord load |
| 11.2 | Pairing | Unknown user gets pairing instructions only |
| 11.3 | Slash commands | /stop interrupts active turn |
| 11.4 | Message flow | User msg → RunTurn → reply delivered |
| 11.5 | Mission notify | Optional : mission status on channel |
| 11.6 | Multi-profile | `-p` isolates gateway token lock |

## Sécurité

- Token from env only
- No eval of user content in subprocess
- Rate limit outbound messages (Discord API)

## Definition of Done

- [x] Manual test checklist documented
- [x] Subprocess crash → reactor recovers + reconnect
- [x] Unauthorized user rejected spec

## Register slash commands (optional)

Pour enregistrer `/new`, `/model`, `/stop`, `/usage` auprès de l'API Discord (sans test live) :

```bash
export DISCORD_BOT_TOKEN=...
export DISCORD_APPLICATION_ID=...
bundle exec ruby scripts/register_discord_slash_commands.rb
```

Variables : `DISCORD_BOT_TOKEN`, `DISCORD_APPLICATION_ID` (jamais committer).

## Manual test checklist (requires `DISCORD_BOT_TOKEN` — never CI)

Checklist live complète (intents, pairing, `/stop`, mission notify) : [EPIC-21](EPIC-21-hardening.md).

1. Create a bot at https://discord.com/developers/applications — enable **Message Content Intent** and Direct Messages. Invite with `bot` + `applications.commands`.
2. Copy `config/gateway/discord.yml` and add your Discord user ID to `allowed_users` (or use pairing).
3. Export credentials (never commit): `DISCORD_BOT_TOKEN`, `DISCORD_APPLICATION_ID`.
4. Optional notify: `REDIS_URL` + `DISCORD_NOTIFY_CHANNEL`.
5. Run `bundle exec ruby exe/atlas gateway setup` and verify template output.
6. Run `bundle exec ruby exe/atlas gateway start` — expect slash registration (if APPLICATION_ID) then `Discord gateway ready`.
7. Send a DM — expect Atlas reply (mock provider in dev). Unknown user → pairing instructions only.
8. Run `/new`, `/model`, `/usage`, `/stop` (interrupts the active turn).
9. With gateway + Redis: run a workflow → mission status posted on the notify channel.
10. Kill worker subprocess — gateway should respawn (see logs). CI stays green without a token.

## Implementation status

- [x] Gem `atlas-gateway` (hexagonal: domain / application / infrastructure)
- [x] Subprocess bridge (`Open3` + JSON lines) and `bin/discord_worker.rb`
- [x] `DiscordAdapter`, `StartGateway`, `HandleMessage`, `HandleSlashCommand`
- [x] Pairing allowlist via `config/gateway/discord.yml`
- [x] CLI: `atlas gateway start`, `atlas gateway setup`
- [x] Response rendering via `DiscordRenderer`
- [x] `HandleMissionNotify` (protocol `send_message` on mission complete)
- [x] Optional slash register on `gateway start` (`SlashCommandRegistrar`, HTTP mocké)
- [x] Specs: protocol, pairing, subprocess mock, `/stop`, crash recovery, mission notify, slash register

## Livré vs Restant

**Livré** : subprocess JSON-line, pairing, slash commands, `HandleMessage` / `HandleSlashCommand`, CLI gateway, recovery worker, `HandleMissionNotify` + bus Redis `mission:status`, register slash optionnel.

**Restant** : E2E live Discord (token utilisateur) — P3, [index](README.md#reste-à-faire).

## Hors scope

- Voice full-duplex
- Telegram / Slack
- Rich embeds image/audio (text only v1)

## Références

- [EPIC-06 CLI](EPIC-06-cli.md)
- [EPIC-05 Response](EPIC-05-tools-response.md)

## Jalon M2

Mission BMAD runnable from Discord DM with Supervisor (EPIC-07).
