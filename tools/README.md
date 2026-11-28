# Atlas tool packs
#
# Each pack is a small set of single-purpose Ruby tools under `tools/packs/<id>/`.
# Register via `pack.yml`, authorize via role `toolset` and optional agent `tools.allow/deny`.
#
# Execution plane (Firecracker-first):
#   untrusted / microvm → Firecracker (EPIC-54)
#   normal / container  → kern if installed, else podman/docker
#   trusted / process   → ProcessSandbox
#
# See docs/tools-packs.md
