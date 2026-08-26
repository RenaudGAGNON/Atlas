# Plugin platform (EPIC-39)

Atlas extensions are delivered as **ports + `plugin.yaml` + gems `atlas-plugin-*`**.  
Telegram / Slack / Teams are **not** bundled — implement a gem that conforms to the ports below.

## Surfaces

```ruby
boot = Atlas::Boot.for(surface: :gateway) # :cli | :workflow | :cron | :mcp
boot.registry          # ToolRegistry (policy + guardrails + hooks)
boot.hook_runner       # CompositeHookRunner (scripts YAML + plugin hooks)
boot.capability_context
boot.plugins           # loaded manifests
boot.role_tools
```

Used by: gateway bootstrap, `atlas chat`, workflow executor.

## Channel adapters

Port: `Atlas::Ports::ChannelAdapter` (`start` / `stop` / `read_event` / `send_message` / `reply` / `edit_message`).

Auth: `Atlas::Ports::ChannelAuth#authorized?(user_id:, channel_id:, surface:)`.

Reference impl: `Atlas::Gateway::DiscordAdapter` + `PairingPolicy`.  
Test double: `Atlas::Gateway::FakeChannelAdapter`.

To add Slack later:

1. Gem `atlas-gateway-slack` (or plugin with `gateway:` class)
2. Implement `ChannelAdapter` + `ChannelAuth`
3. Pass adapter into `Gateway::Bootstrap.build(adapter: …)` — core unchanged

## `plugin.yaml`

```yaml
name: example
version: 0.1.0
entrypoint: lib/atlas/plugin/example.rb
hooks:
  - pre_llm_call
tools: []              # tool names registered by entrypoint
skills: []             # extra SkillCatalog roots
mcp: []                # reserved — merge into MCP host
gateway: null          # optional ChannelAdapter class name
capabilities: []       # if set, tools whose caps exceed this list are unregistered
```

Discovery: `~/.atlas/plugins`, `.atlas/plugins`, bundled `gems/atlas-plugin-*`.

## Security

Dispatch order is fixed and not bypassable by plugins:

```text
pre_hook → guardrails → PolicyGate → execute → post_hook
```

- Auth canal (`ChannelAuth`) ≠ auth outils (`PolicyGate` / capabilities)
- Declared `capabilities:` on a plugin causes excess tools to be removed at boot
- Surfaces (`cli` / `gateway` / …) flow into `CapabilityContext`

## Hooks

`Atlas::Tools::CompositeHookRunner` implements `Ports::HookRunner`:

1. Script hooks (`config/hooks.yml` / `.atlas/hooks.yml`)
2. In-process plugin hooks (`Atlas::Plugin.registry`)

See [hooks.md](hooks.md).

## Operator UI extensions

Plugins can contribute menu entries and Rack mounts without rebuilding the shell:

```yaml
admin:
  menu:
    - id: codegraph
      label: Codegraph
      path: /app/#/plugin/codegraph
  api:
    mount: /v1/plugins/codegraph
    rack: Atlas::Plugin::Codegraph::AdminApp
  ui:
    panel: web_view   # iframe HTML from the mount
    # or assets_dir + entry for window.AtlasAdmin.registerPanel(id, mount)
```

Shell loads `/v1/menu` and mounts plugin Rack apps under `admin.api.mount`. See [operator-api.md](operator-api.md).

## Observability

`SpanContext` kinds:

| kind | Where |
|------|--------|
| `session` | Gateway `HandleMessage` |
| `turn` | `RunTurn` |
| `llm_round` | LLM call inside turn |
| `tool_round` | N tool executions from one LLM response (EPIC-44) |
| `tool` | `DispatchPipeline` execute (child of `tool_round` when multi-tool) |

```bash
atlas trace session SESSION_ID
atlas trace session SESSION_ID --kind tool_round
atlas trace session SESSION_ID --kind llm_round
```

Port stub: `Atlas::Ports::SpanExporter` / `Runtime::NoopSpanExporter` (no OTLP yet).
