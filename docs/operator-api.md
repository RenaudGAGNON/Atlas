# Atlas Operator API

Private / small-team HTTP surface for Core + plugins.

## Start

```bash
# optional shared secret
export ATLAS_OPERATOR_TOKEN=dev-secret
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas admin start --bind 127.0.0.1 --port 3847
```

- SPA: `http://127.0.0.1:3847/app/` (Pico CSS + layout overrides in `public/assets/`)
- Health: `GET /health` or `GET /v1/health` (no auth)
- API: Bearer `Authorization: Bearer <ATLAS_OPERATOR_TOKEN>` when token is set

## Auth

Single shared token (`ATLAS_OPERATOR_TOKEN`). No multi-tenant. If unset, API is open (loopback / VPN only).

## Core routes (`/v1`)

| Method | Path | Notes |
|--------|------|-------|
| GET | `/v1/missions` | list |
| GET | `/v1/missions/:id` | status + blackboard |
| POST | `/v1/missions` | `{ "path": "examples/missions/oauth.yml" }` |
| POST | `/v1/missions/:id/run` | RunMission |
| GET | `/v1/sessions` | recent sessions |
| GET | `/v1/sessions/:id/events?after_id=` | poll |
| GET | `/v1/sessions/:id/events/stream` | SSE live |
| GET | `/v1/sessions/:id/trace` | TraceSession |
| GET | `/v1/sessions/:id/log?source=` | Session log (EPIC-45 Trajectory) |
| GET | `/v1/sessions/:id/metrics` | SessionMetricsAggregator |
| GET | `/v1/sessions/:id/replay` | ReplaySession |
| GET | `/v1/approvals` | pending durable approvals |
| POST | `/v1/approvals/:id/resolve` | `{ "approved": true }` |
| GET | `/v1/plugins` | manifests + admin extensions |
| GET | `/v1/menu` | shell nav (core + plugin menus) |
| GET/PUT | `/v1/config/{policy,guardrails,hooks,router,atlas,org}` | YAML |
| POST | `/v1/system/reload` | `{ "kind": "config" }` |
| GET | `/v1/system/boot` | Boot summary |
| GET | `/v1/system/doctor` | checks |
| GET | `/v1/system/audit` | write audit log |
| POST | `/v1/chat/messages` | web channel message |
| GET | `/v1/chat/messages` | history |
| GET | `/v1/ui/schemas/:name` | SchemaFormFactory schema (e.g. governance) |
| GET | `/v1/chat/threads` | list threads (`surface`, `channel_id`, `team`, `role`) |
| GET | `/v1/chat/threads/:id` | thread + messages + artifacts |
| POST | `/v1/chat/threads` | create (`force_new` archives previous) |
| POST | `/v1/chat/threads/:id/messages` | send message on thread |
| POST | `/v1/chat/threads/:id/compress` | compress → artifact + summary |
| POST | `/v1/chat/threads/:id/artifacts` | bookmark / attach |
| GET | `/v1/chat/stream` | SSE chat (fallback) |
| GET | `/v1/chat/ws` | WebSocket chat (bidirectional) |
| GET | `/v1/teams` | teams YAML inventory |
| GET | `/v1/roles` | roles YAML inventory |
| GET | `/v1/org/services` | org services / channels |
| GET | `/v1/cron` | cron_runs + workflow paths with cron |
| GET | `/v1/swarm` | swarm lite status |
| GET | `/v1/improve/proposals` | list |
| POST | `/v1/improve/analyze/:session_id` | advisor |
| POST | `/v1/improve/proposals/:id/apply\|reject` | |
| GET | `/v1/rex` | report files |
| POST | `/v1/rex/weekly` | `{ "dry_run": true }` |
| GET | `/v1/memory/search?q=` | recall |
| POST | `/v1/memory/retain` | retain |
| GET/PUT | `/v1/privacy` | redaction rules + `profile` (first/last name, aliases) — file or DB |
| POST | `/v1/privacy/preview` | `{ "text": "…" }` → redacted sample |
| GET | `/v1/gateway` | discord config refs (no secrets) |

Legacy EPIC-19 routes (`/missions`, `/graph/:project`) remain.

## Live events

`SequelEventStore` hot-flushes `SpanRecorded` / `SessionLogRecorded` and notifies `RuntimeEventBus` (Redis `atlas:<profile>:runtime.events` or in-memory). SSE endpoints poll `after_id` and stay open.

Session trajectory (EPIC-45):

```bash
atlas session log SESSION_ID --source tool: --jsonl
atlas export session-log -s SESSION_ID
```

## Chat

Durable threads (`chat_threads` / `chat_messages` / `chat_artifacts`) in the operator profile DB
(`~/.atlas/profiles/<profile>/atlas.db` or `DATABASE_URL`), shared by Web + Discord via `SequelConversationStore`.

`HandleMessage` persists the user message immediately, streams assistant deltas to the web channel
(`publish_chat_event`), then stores the final assistant message. Discord `/new` archives + creates;
`/compress` attaches a summary artifact (+ optional memory `conversation:<thread_id>`).

SPA Chat:

- Sidebar history (active + archived), title from first message
- Composer: agent/team select + Enter send / Shift+Enter newline
- Live updates via SSE `GET /v1/chat/stream?channel_id=…` (`?token=` when auth enabled)
- Compress summarizes older turns into thread context

WebSocket `/v1/chat/ws` remains available as an alternate live transport.

## Plugin admin extensions

See [plugins.md](plugins.md) `admin:` block. Example: codegraph mounts `Atlas::Plugin::Codegraph::AdminApp` at `/v1/plugins/codegraph`.
