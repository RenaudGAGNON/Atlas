# EPIC-16 — Workflow adapters + export de trajectoires

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-13](EPIC-13-workflow-engine.md), [EPIC-07](EPIC-07-supervisor.md), [EPIC-09](EPIC-09-quality.md) |
| **Gems** | `atlas-tools`, `atlas-supervisor`, `atlas-eval`, `atlas-cli` |

## Objectif

Rendre exécutables les workflows d'exemple **gmail_triage**, **content_publish_loop** et **observability_feedback_loop**, via des adapters déterministes (fixtures / stubs). Exporter les trajectoires mission en JSONL (adjacent Atropos, **sans** boucle d'entraînement).

## Périmètre livré

### Gmail triage (pas d'API Gmail dans les tests)

- Handlers `gmail.connect`, `gmail.fetch_unread`, `mail.heuristic_filter`.
- Port `MailboxPort` + implémentation **fichier / Maildir** (`examples/fixtures/mailbox/`).
- `examples/workflows/gmail_triage.yml` tourne de bout en bout via le Supervisor (fixture).
- Step `human` (`user_actions`) ignoré si le filtre ne marque pas `decisions.needs_user_action`.

### Adapter Gmail live (stub d'interface seulement)

Si `GMAIL_CLIENT_ID` **et** `GMAIL_REFRESH_TOKEN` sont définis **et** qu'aucun `mailbox_path` / `ATLAS_MAILBOX_PATH` n'est fourni, Atlas instancie `LiveGmailAdapter`. Cette classe documente l'interface (`connect`, `fetch_unread`) mais **n'appelle pas** l'API Gmail. La dance OAuth est hors scope (voir EPIC-15 / ce document).

Variables d'environnement réservées (non implémentées) : `GMAIL_CLIENT_ID`, `GMAIL_CLIENT_SECRET`, `GMAIL_REFRESH_TOKEN`.

### Marketing / Improvement (stubs déterministes)

- `marketing.publish`, `marketing.collect_metrics`, `marketing.compare_predicted_vs_actual` — JSON sur le blackboard (`marketing.*`, `metrics.*`).
- `obs.ingest_logs_and_corrections` (alias `obs.ingest_logs`), `obs.aggregate_token_costs`, `obs.export_trajectory_dataset`.
- `wait: 48h` est **short-circuité** sauf si `ATLAS_HONOR_WAIT=1` (évite un sleep de 48 h en démo / tests).

### Export de trajectoires (pas d'entraînement RL)

Après chaque mission / workflow, Atlas écrit un JSONL dans `$ATLAS_HOME/export/trajectories/` (défaut `~/.atlas/export/trajectories/`).

Schéma (une ligne par step, plus une ligne `scores` si `EvaluateMission` a répondu) :

```json
{
  "session_id": "mission-id",
  "turn": 1,
  "messages": [{ "role": "assistant", "content": {}, "step_id": "fetch" }],
  "tool_calls": [{ "name": "fetch", "result": {} }],
  "scores": null,
  "exported_at": "2026-08-18T00:00:00Z"
}
```

CLI : `atlas export trajectories --mission ID` — rebuild depuis la DB + scores heuristiques. **Export only** : pas de boucle Atropos / GPU.

## Hors scope (cette passe)

- API Gmail réelle / OAuth
- Entraînement Atropos
- Neo4j, Admin React, Discord live token, Swarm fleet

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 16.1 | Fixture mailbox | Maildir `examples/fixtures/mailbox` → 2 mails classés newsletter / invoice |
| 16.2 | Gmail E2E | Supervisor exécute `gmail_triage.yml` jusqu'à `completed` (pas de human) |
| 16.3 | Marketing | `content_publish_loop` écrit `metrics.comparison` ; `wait: 48h` < 5 s |
| 16.4 | Observability | `observability_feedback_loop` écrit un JSONL obs + trajectoire mission |
| 16.5 | CLI export | `atlas export trajectories --mission ID` produit un fichier JSONL |

## Definition of Done (P2-slice)

- [x] Handlers Gmail + Maildir fixture
- [x] Stubs marketing / obs + persist JSON blackboard
- [x] `wait: 48h` short-circuit (sauf `ATLAS_HONOR_WAIT=1`)
- [x] Export JSONL post-workflow + CLI
- [ ] Live Gmail API
- [ ] Atropos training loop

## Démo gmail_triage (fixture)

```bash
ATLAS_INPUT_MAILBOX_PATH="$(pwd)/examples/fixtures/mailbox" \
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas workflow run examples/workflows/gmail_triage.yml
```

Sans `ATLAS_INPUT_MAILBOX_PATH`, le défaut est `examples/fixtures/mailbox` relatif à `ATLAS_ROOT` / cwd.

## Références

- [EPIC-13 Workflow](EPIC-13-workflow-engine.md)
- [EPIC-15 Codegraph + MCP](EPIC-15-codegraph-mcp.md)
- [docs/tools.md](../tools.md)
