# EPIC-62 — Computer Use (desktop control)

**Statut** : Done P3+ — 2026-09-17 (X11Driver + NullDriver + tools + policy)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Gems** | `atlas-ports`, `atlas-tools`, `atlas-cli` |

## Périmètre livré

- Port `DesktopDriver` + `NullDriver` + `X11Driver` (`import`/`scrot` + `xdotool`)
- Factory `Atlas::Tools::Desktop.resolve` (`ATLAS_DESKTOP_DRIVER=auto|x11|null`)
- Tools `desktop_screenshot` / `desktop_click` / `desktop_type` (cap `desktop:control`)
- Policy require_approval ; deny gateway/cron/untrusted
- `atlas doctor` section `desktop` (détecte backend + capabilities)
- `ExecutionContext` injecte le driver résolu

## Hors scope

- Wayland natif (`ydotool` / portal)
- Plugin gem dédiée
- Vision model loop (screenshot → LLM → click)
