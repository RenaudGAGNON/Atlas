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
| Discussion threads | Guild replies open a Discord thread; progress + answer stay in that fil |

## Config

```yaml
gateway:
  discord:
    token_env: DISCORD_BOT_TOKEN
    allowed_users: []
    pairing_enabled: true
    reply_in_threads: true
```

Sur un message guild (hors fil / hors DM), Atlas ouvre un **fil de discussion** Discord
sur le message utilisateur, puis y poste progress + réponse. Les messages suivants
dans ce fil restent liés à la même conversation Atlas.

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

Runbook live (preflight, intents, pairing in-memory, `/stop`, mission notify) : [EPIC-21](EPIC-21-hardening.md).

```bash
# Token from .env or export — never commit, never print
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway preflight
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway start
```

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

## STT léger (audio → texte)

Messages vocaux Discord et fichiers audio joints (ogg/mp3/wav/m4a/webm/…) sont téléchargés puis
transcrits avant `HandleMessage` / `RunTurn`. Pas de voice channel full-duplex.

```yaml
gateway:
  discord:
    stt:
      enabled: true
      provider: onnx            # onnx | openai | whisper_cli
      model: Xenova/wav2vec2-base-960h
      onnx_file: onnx/model_quantized.onnx
```

| Provider | Backend |
|----------|---------|
| `onnx` | [onnxruntime-ruby](https://github.com/ankane/onnxruntime-ruby) + Wav2Vec2 CTC (ffmpeg requis). Cache `~/.cache/atlas/onnx/…` |
| `openai` | Whisper API |
| `whisper_cli` | whisper.cpp / openai-whisper CLI |

Note : Informers (couche transformers sur onnxruntime) a encore Whisper ASR en `Todo` ;
le chemin ONNX livré est donc **Wav2Vec2 CTC** (EN par défaut).

- Port : `Atlas::Ports::SpeechToText`
- Adapters : `OnnxRuntimeStt`, `OpenaiWhisperStt`, `WhisperCliStt`
- Worker : payload `attachments[]` sur `message_received`
- Use case : `ResolveInboundAudio` (compose caption + transcript)

## Vision légère (image → texte) — RG-54

Pièces jointes image Discord (png/jpeg/gif/webp/…) sont téléchargées puis décrites via
`Atlas::Ports::VisionLanguage` avant `HandleMessage` (opt-in).

```yaml
gateway:
  discord:
    vision:
      enabled: true
      provider: openai          # openai | openrouter
      model: gpt-4o-mini
      api_key_env: OPENAI_API_KEY
```

- Port : `Atlas::Ports::VisionLanguage`
- Adapter : `OpenaiChatVision` (chat completions + data URL)
- Use case : `ResolveInboundImage` (compose caption + `[image]`)
- Worker : `serialize_media_attachments` (audio + image)

## Hors scope

- Voice channel full-duplex / streaming live
- Telegram / Slack
- Boucle computer-use screenshot → VLM → click (voir RG-58 / EPIC-62)

## Références

- [EPIC-06 CLI](EPIC-06-cli.md)
- [EPIC-05 Response](EPIC-05-tools-response.md)

## Jalon M2

Mission BMAD runnable from Discord DM with Supervisor (EPIC-07).
