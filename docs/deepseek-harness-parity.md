# DeepSeek Harness → Atlas (parity backlog)

Candidats d’intégration inspirés de [DeepSeek Harness](https://deepseek.com/harness/en/) (`dsh`), priorisés pour Atlas.

## Priorité haute — livré

| Feature | Epic | Notes |
|---------|------|-------|
| **Multiples tools dans un round** | [EPIC-44](epics/EPIC-44-multi-tool-round.md) | `parallel_tool_calls`, `tool_round`, harness |
| **Session log complet** | [EPIC-45](epics/EPIC-45-session-log-complet.md) | `SessionLogRecorded`, `atlas session log`, Operator Trajectory |

## Autres candidats (pas encore epic)

| Feature | Intérêt pour Atlas |
|---------|-------------------|
| Code Mode / PTC | Programme qui orchestre N tools en un round (au-delà du multi-tool natif) |
| Presets runtime (Standard / Minimal / Creator) | Surfaces d’outils switchables pour chat vs bench |
| **Sandbox OS + permission presets** | **Livré** — [EPIC-49…55](epics/EPIC-49-isolation-continuum.md), [isolation-continuum.md](architecture/isolation-continuum.md) (`read-only` / `workspace-write` / `danger-full-access` + process/container/microvm) |
| Fork de session | **Livré** — [EPIC-56](epics/EPIC-56-memory-provenance-wiki.md) (fork / rewind + provenance) |
| Subagents ACP / continuable | Isolation process + clients IDE |
| Agent Teams (mailbox / task board) | Complément runtime aux Teams YAML |
| Goals / Plans first-class | État plié depuis le session log |
| Approval waterfall pluggable | UI / ACP / auto-policy |
| Loop & storage as plugins | Extension d’EPIC-39 |

## Déjà proche dans Atlas

Skills (EPIC-28), MCP (EPIC-15/32), plugins (EPIC-12/39), subagents (EPIC-35), tracing (EPIC-38), replay (EPIC-29), export trajectoire (EPIC-16), multi-tool round (EPIC-44), **session log complet** (EPIC-45), **Isolation Continuum** (EPIC-49…55).
