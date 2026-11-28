# Tool packs (EPIC-65)

Reusable, single-purpose Ruby tools live under [`tools/packs/`](../tools/packs/).

## Sandbox policy (Firecracker-first)

Shell-class tools (`sandbox.run_script`, `shell`, …) go through `SandboxRunner` and inherit the agent **SecurityProfile#isolation**:

| Isolation | Backend | When |
|-----------|---------|------|
| **`microvm`** | **Firecracker** ([EPIC-54](epics/EPIC-54-container-microvm.md)) | `untrusted` agents, high-impact / hostile-ish code — **preferred strong boundary** |
| `container` | [kern](https://getkern.dev/#install) if installed, else podman/docker | `normal` agents (e.g. developer) — fast, rootless OCI |
| `process` | bubblewrap / host policy | `trusted` read-mostly roles |

kern is **not** a Firecracker substitute: its own docs state it is unsuitable for hostile multi-tenant workloads. Atlas keeps Firecracker as the strong sandbox; kern only accelerates the `container` rung.

```bash
# Strong path (already in Atlas)
bin/install-firecracker
atlas doctor   # check firecracker

# Optional fast container path
curl -fsSL https://raw.githubusercontent.com/getkern/kern/main/install.sh | sh
atlas tool doctor
```

## Layout

```text
tools/packs/<pack_id>/
  pack.yml
  tools/
    foo.rb    # Atlas.tool("pack.foo") { ... }
```

Authorization:

1. **Role `toolset`** — must include the tool name  
2. **Agent `tools.allow` / `tools.deny`** — optional overlay  
3. **Capabilities** — DispatchPipeline + PolicyGate + ParametricGuardrails  
4. **SandboxRunner** — selected by isolation (Firecracker / kern|OCI / process), fail-closed  

## CLI

```bash
atlas tool list
atlas tool show text.normalize
atlas tool doctor
atlas doctor
```

## Chain in a workflow

Example: [`examples/workflows/text_pipeline.yml`](../examples/workflows/text_pipeline.yml)

```yaml
steps:
  - id: normalize
    type: tool
    handler: text.normalize
  - id: urls
    type: tool
    depends_on: [normalize]
    handler: text.extract_urls
```

## Agent authorization example

```yaml
agent:
  id: hacker
  role: hacker
  isolation: microvm          # → Firecracker for sandbox.run_script
  tools:
    allow:
      - sandbox.run_script
      - read_file
```

```yaml
agent:
  id: developer
  role: developer
  isolation: container        # → kern if present, else podman/docker
  tools:
    allow:
      - text.normalize
      - text.extract_urls
      - sandbox.run_script
```
