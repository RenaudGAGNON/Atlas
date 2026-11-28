# EPIC-59 — Shared Sessions (multiplayer / team workspace)

**Statut** : Done P3+ — 2026-09-17 (API + ACL + Operator UI ; Discord bridge optionnel reste)

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3+ |
| **Gems** | `atlas-runtime`, `atlas-admin` |

## Périmètre livré

- `SharedWorkspaceStore` : create, members, handoff, turn lock, persistence PG
- `find_by_session` + `list` recharge depuis PG
- Memory ACL : viewer = project only ; editor/owner = agent+project+global
- `MemoryContextWiring.recall_scopes_for` honore l’ACL (`ATLAS_WORKSPACE_ID` / session)
- Operator : menu Workspaces, create/handoff/turn
- `POST /v1/workspaces/:id/members`
- `POST /v1/sessions/:id/handoff`

## Hors scope

- Discord multi-human bridge
- Presence SSE multi-client
