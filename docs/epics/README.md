# Atlas — Epics

Index des epics du plan Atlas Agent OS.

Le cœur produit est **Teams + Workflow**. BMAD n'est pas le moteur : c'est un template de la Team DEV (`review` / `on_reject` dans `code_issue`, ou mission `examples/missions/oauth.yml`).

**M1 et M2 sont atteints** (2026-08-18). **P2-slice 15–22 est clos** (même date). **P3-slice 23–25 est clos** (2026-08-18). **P3-slice 26–33 est clos** (2026-08-20). Il ne reste plus de story P0/P1 ouverte dans le code ; le backlog ci-dessous est volontairement **P3 / hors scope produit** (secrets, GPU, SPA, flotte).

Suite de tests de référence : **243 examples, 0 failure** (2 pending : RSS opt-in, Qdrant live opt-in).

## Jalons

| Jalon | Epics | Statut | Critère |
|-------|-------|--------|---------|
| **M1** | EPIC-00 … EPIC-06, EPIC-13 | **Atteint** — 2026-08-18 | Workflow `code_issue`, checkpoint resume, Context Budget, `atlas chat` |
| **M2** | EPIC-07 … EPIC-12, EPIC-14 | **Atteint** — 2026-08-18 | Supervisor, Hindsight, validator/eval, router, Discord gateway, plugins, Teams |
| **P2-slice** | EPIC-15 … EPIC-22 | **Clos** — 2026-08-18 | Codegraph, MCP, adapters, Neo4j, export Atropos, admin Ruby, Swarm lite, Discord live-ready, early-stop |
| **P3-slice** | EPIC-23 … EPIC-25 | **Clos** — 2026-08-18 | Qdrant HTTP + RRF, summarize LLM opt-in, classifier router opt-in |
| **P3-slice** | EPIC-26 … EPIC-33 | **Clos** — 2026-08-20 | OpenRouter, policy, skills, budgets/replay, delegation, cron/queue, MCP serve, packing/gateway idle |
| **P3-slice** | EPIC-34 … EPIC-38 | **Clos** — 2026-08-20 | Hooks, guardrails, tracing, subagents/handoffs, hiérarchie org + Discord |
| **P3-slice** | EPIC-39 | **Clos** — 2026-08-21 | Plugin platform : ports canal, Boot.for, hooks unifiés, spans multi-niveaux |
| **P3-slice** | EPIC-40 | **Clos** — 2026-08-21 | Improvement loop : metrics, advisor, apply borné |
| **P3-slice** | EPIC-41 | **Clos** — 2026-08-21 | Weekly REX agent → rapport MD → PR |
| **P3-slice** | EPIC-42 | **Clos** — 2026-08-22 | Privacy redaction (`pre_llm_call`) + UI rules |
| **P3-slice** | EPIC-43 | **Clos** — 2026-08-25 | RSI bounded : Self-Harness, Reflexion, adversary gate |
| **P3-slice** | EPIC-46 | **Clos** — 2026-08-26 | Tool/Plugin Promotion Gate : stage, validate, promote |
| **P3-slice** | EPIC-47 | **Clos** — 2026-08-26 | Agents first-class : soul, mémoire, bindings |
| **P3-slice** | EPIC-44 | **Clos** — 2026-08-26 | Multi-tool round : parallel_tool_calls, tool_round spans, harness |
| **P3-slice** | EPIC-45 | **Clos** — 2026-08-26 | Session log complet : SessionLogRecorded, CLI, Operator Trajectory |
| **P3-slice** | EPIC-49 … EPIC-55 | **Clos** — 2026-09-02 | Isolation Continuum : profiles, sandbox, egress, broker, taint |
| **P3 / hors scope** | — | — | Backlog secrets/GPU/SPA fleets — [Reste à faire](#reste-à-faire) |
| **OpenClaw-gap** | EPIC-56 … EPIC-64 | **Clos** — 2026-09-17 | Mémoire provenance, SecretRef, Skills Workshop, shared sessions, automations, plugin UI, computer use, doctor repair |

## Vue d'ensemble

| Epic | Titre | Phase | Jalon | Statut | Gem(s) | Dépend de |
|------|-------|-------|-------|--------|--------|-----------|
| [EPIC-00](EPIC-00-foundation.md) | Foundation & architecture | P0 | M1 | Done M1 | `atlas-types`, `atlas-ports`, `atlas-events` | — |
| [EPIC-01](EPIC-01-runtime.md) | Runtime core (FSM + providers) | P0 | M1 | Done M1 | `atlas-runtime` | EPIC-00 |
| [EPIC-02](EPIC-02-memory-p0.md) | Memory Fabric P0 | P0 | M1 | Done M1 | `atlas-memory` | EPIC-00 |
| [EPIC-03](EPIC-03-agent-os-p0.md) | Mission, DAG, Blackboard, Checkpoints | P0 | M1 | Done M1 | `atlas-mission` | EPIC-00, EPIC-01 |
| [EPIC-04](EPIC-04-context-budget.md) | Context Budget | P0 | M1 | Done M1 | `atlas-context` | EPIC-02, EPIC-03 |
| [EPIC-05](EPIC-05-tools-response.md) | Tools & Response DSL | P0 | M1 | Done M1 | `atlas-tools`, `atlas-response` | EPIC-00, EPIC-01 |
| [EPIC-06](EPIC-06-cli.md) | CLI surface | P0 | M1 | Done M1 | `atlas-cli` | EPIC-01…05 |
| [EPIC-07](EPIC-07-supervisor.md) | Supervisor (BMAD = template DEV) | P1 | M2 | Done M2 | `atlas-supervisor` | EPIC-03, EPIC-06, EPIC-14 |
| [EPIC-08](EPIC-08-memory-p1.md) | Memory P1 (Hindsight, Failure, Decisions) | P1 | M2 | Done M2 | `atlas-memory` | EPIC-02 |
| [EPIC-09](EPIC-09-quality.md) | Validator & Eval minimal | P1 | M2 | Done M2 | `atlas-validator`, `atlas-eval` | EPIC-05 |
| [EPIC-10](EPIC-10-router.md) | Model Router | P1 | M2 | Done M2 | `atlas-router` | EPIC-03 |
| [EPIC-11](EPIC-11-discord.md) | Discord gateway | P1 | M2 | Done M2 | `atlas-gateway` | EPIC-06 |
| [EPIC-12](EPIC-12-plugins.md) | Plugins hermes-fc & caveman | P1 | M2 | Done M2 | `atlas-plugins`, `atlas-plugin-hermes-fc`, `atlas-plugin-caveman` | EPIC-05, EPIC-01 |
| [EPIC-13](EPIC-13-workflow-engine.md) | Workflow Engine (YAML DAG) | P0 | M1 | Done M1 | `atlas-workflow` | EPIC-00 |
| [EPIC-14](EPIC-14-teams.md) | Teams config & métriques | P1 | M2 | Done M2 | `atlas-team` | EPIC-13 |
| [EPIC-15](EPIC-15-codegraph-mcp.md) | Codegraph + MCP plugin host | P2 | P2 | Done P2-slice | `atlas-plugin-codegraph`, `atlas-mcp` | EPIC-05, EPIC-12, EPIC-13 |
| [EPIC-16](EPIC-16-adapters-export.md) | Workflow adapters + trajectory export | P2 | P2 | Done P2-slice | `atlas-tools`, `atlas-supervisor`, `atlas-eval`, `atlas-cli` | EPIC-07, EPIC-09, EPIC-13 |
| [EPIC-17](EPIC-17-neo4j-decisions.md) | Neo4j decision graph | P2 | P2 | Done P2-slice | `atlas-memory`, `atlas-ports`, `atlas-cli` | EPIC-08 |
| [EPIC-18](EPIC-18-atropos-export.md) | Atropos export (no GPU) | P2 | P2 | Done P2-slice | `atlas-eval`, `atlas-cli` | EPIC-09, EPIC-16 |
| [EPIC-19](EPIC-19-admin-graphviz.md) | Graph viz + admin opérateur | P2 | P2 | Done P2-slice | `atlas-admin`, `atlas-memory`, `atlas-cli` | EPIC-17, EPIC-03 |
| [EPIC-20](EPIC-20-swarm-lite-webview.md) | Swarm lite + `web_view` | P2 | P2 | Done P2-slice | `atlas-swarm`, `atlas-response`, `atlas-admin`, `atlas-cli` | EPIC-07, EPIC-05, EPIC-19 |
| [EPIC-21](EPIC-21-hardening.md) | Hardening Discord + MCP HTTP + Swarm TTL | P2 | P2 | Done P2-slice | `atlas-gateway`, `atlas-mcp`, `atlas-swarm`, `atlas-cli` | EPIC-11, EPIC-15, EPIC-20 |
| [EPIC-22](EPIC-22-early-stop-compress.md) | Early stop + chat compress + embeddings | P2 | P2 | Done P2-slice | `atlas-workflow`, `atlas-eval`, `atlas-cli`, `atlas-memory` | EPIC-07, EPIC-04, EPIC-02 |
| [EPIC-23](EPIC-23-qdrant-http.md) | Qdrant HTTP + recall hybride RRF | P3 | P3 | Done P3-slice | `atlas-memory` | EPIC-02, EPIC-22 |
| [EPIC-24](EPIC-24-llm-summarize.md) | Summarize LLM optionnel | P3 | P3 | Done P3-slice | `atlas-context`, `atlas-supervisor`, `atlas-cli` | EPIC-04, EPIC-10, EPIC-22 |
| [EPIC-25](EPIC-25-router-classifier.md) | Classifier LLM opt-in | P3 | P3 | Done P3-slice | `atlas-router`, `atlas-supervisor` | EPIC-10 |
| [EPIC-26](EPIC-26-openrouter-async.md) | OpenRouter + async-http + fallback | P3 | P3 | Done P3-slice | `atlas-runtime`, `atlas-router`, `atlas-supervisor` | EPIC-01, EPIC-10 |
| [EPIC-27](EPIC-27-policy-gate.md) | Policy gate + durable approval | P3 | P3 | Done P3-slice | `atlas-tools`, `atlas-supervisor`, `atlas-cli` | EPIC-05, EPIC-07 |
| [EPIC-28](EPIC-28-skills-context.md) | Skills + context files | P3 | P3 | Done P3-slice | `atlas-context`, `atlas-tools` | EPIC-04, EPIC-27 |
| [EPIC-29](EPIC-29-budget-replay.md) | Budget objet + replay + bench | P3 | P3 | Done P3-slice | `atlas-types`, `atlas-runtime`, `atlas-supervisor`, `atlas-cli` | EPIC-01, EPIC-07 |
| [EPIC-30](EPIC-30-delegation.md) | Delegation parallel + RunMission réel | P3 | P3 | Done P3-slice | `atlas-workflow`, `atlas-supervisor`, `atlas-runtime` | EPIC-07, EPIC-13 |
| [EPIC-31](EPIC-31-cron-queue.md) | Cron scheduler + MissionQueue | P3 | P3 | Done P3-slice | `atlas-supervisor`, `atlas-cli` | EPIC-07, EPIC-13 |
| [EPIC-32](EPIC-32-mcp-shell.md) | MCP serveur + shell filter | P3 | P3 | Done P3-slice | `atlas-mcp`, `atlas-tools`, `atlas-cli` | EPIC-15, EPIC-27 |
| [EPIC-33](EPIC-33-packing-compress.md) | Packing adaptatif + gateway idle | P3 | P3 | Done P3-slice | `atlas-context`, `atlas-gateway` | EPIC-04, EPIC-28 |
| [EPIC-34](EPIC-34-hooks.md) | Lifecycle hooks | P3 | P3 | Done P3-slice | `atlas-ports`, `atlas-tools`, `atlas-runtime` | EPIC-05, EPIC-01 |
| [EPIC-35](EPIC-35-subagents.md) | Subagents + handoffs | P3 | P3 | Done P3-slice | `atlas-supervisor`, `atlas-runtime` | EPIC-34, EPIC-14, EPIC-07 |
| [EPIC-36](EPIC-36-org-hierarchy.md) | Hiérarchie org + Discord | P3 | P3 | Done P3-slice | `atlas-team`, `atlas-gateway`, `atlas-cli` | EPIC-35, EPIC-11, EPIC-14 |
| [EPIC-37](EPIC-37-guardrails.md) | Parametric guardrails | P3 | P3 | Done P3-slice | `atlas-tools` | EPIC-27, EPIC-32 |
| [EPIC-38](EPIC-38-tracing.md) | Tracing minimum | P3 | P3 | Done P3-slice | `atlas-runtime`, `atlas-cli` | EPIC-29, EPIC-01 |
| [EPIC-39](EPIC-39-plugin-platform.md) | Plugin platform (canaux, boot, obs) | P3 | P3 | **Done** — 2026-08-21 | `atlas-ports`, `atlas-plugins`, `atlas-gateway`, … | EPIC-11, 12, 27, 34, 37, 38 |
| [EPIC-40](EPIC-40-improvement-loop.md) | Boucle d'amélioration continue | P3 | P3 | **Done** — 2026-08-21 | `atlas-runtime`, `atlas-supervisor`, `atlas-cli`, … | EPIC-38, 29, 39 |
| [EPIC-41](EPIC-41-weekly-rex.md) | Weekly REX → rapport → PR | P3 | P3 | **Done** — 2026-08-21 | `atlas-supervisor`, `atlas-cli`, `atlas-tools` | EPIC-40, 31, 14 |
| [EPIC-42](EPIC-42-privacy.md) | Privacy redaction pre_llm_call | P3 | P3 | **Done** — 2026-08-22 | `atlas-runtime`, `atlas-admin`, `atlas-supervisor` | EPIC-34, 19, 01 |
| [EPIC-43](EPIC-43-rsi-self-harness.md) | RSI bounded (Self-Harness) | P3 | P3 | **Done** — 2026-08-25 | `atlas-supervisor`, `atlas-cli`, … | EPIC-40, 38, 28, 34, 41 |
| [EPIC-46](EPIC-46-tool-promotion-gate.md) | Tool/Plugin Promotion Gate | P3 | P3 | **Done** — 2026-08-26 | `atlas-supervisor`, `atlas-cli`, `atlas-context` | EPIC-40, 43, 39, 34 |
| [EPIC-47](EPIC-47-agents.md) | Agents (soul, memory, bindings) | P3 | P3 | **Done** — 2026-08-26 | `atlas-team`, `atlas-gateway`, `atlas-admin` | EPIC-14, 11, 08, 19 |
| [EPIC-44](EPIC-44-multi-tool-round.md) | Multiples tools dans un round | P3 | P3 | **Done** — 2026-08-26 | `atlas-runtime`, `atlas-tools`, `atlas-cli` | EPIC-01, 05, 38 |
| [EPIC-45](EPIC-45-session-log-complet.md) | Session log complet (trajectory) | P3 | P3 | **Done** — 2026-08-26 | `atlas-runtime`, `atlas-eval`, `atlas-admin`, … | EPIC-16, 29, 38, 28, 42 |
| [EPIC-48](EPIC-48-memory-retention.md) | Mémoire efficace : TTL, decay, multi-scope recall | P3 | P3 | **Done** — 2026-09-17 | `atlas-memory`, `atlas-supervisor`, `atlas-cli` | EPIC-02, 08, 23, 47 |
| [EPIC-49](EPIC-49-isolation-continuum.md) | Isolation Continuum (umbrella) | P3 | P3 | **Done** — 2026-09-02 | docs | EPIC-27, 37, 47 |
| [EPIC-50](EPIC-50-security-profile.md) | Agent security profile + Policy continuum | P3 | P3 | **Done** — 2026-09-02 | `atlas-team`, `atlas-tools`, … | EPIC-49 |
| [EPIC-51](EPIC-51-sandbox-runner.md) | SandboxRunner + process sandbox | P3 | P3 | **Done** — 2026-09-02 | `atlas-ports`, `atlas-tools` | EPIC-50 |
| [EPIC-52](EPIC-52-egress-gateway.md) | Egress gateway + network profiles | P3 | P3 | **Done** — 2026-09-02 | `atlas-tools`, config | EPIC-51 |
| [EPIC-53](EPIC-53-credential-broker.md) | Credential broker + secret gateway | P3 | P3 | **Done** — 2026-09-02 | `atlas-ports`, `atlas-tools`, `atlas-mcp`, `atlas-cli` | EPIC-51 |
| [EPIC-54](EPIC-54-container-microvm.md) | Container + microVM backends | P3 | P3 | **Done** — 2026-09-02 | `atlas-tools` | EPIC-51, 52, 53 |
| [EPIC-55](EPIC-55-taint-behavior.md) | Intent / taint / behavior (shadow) | P3 | P3 | **Done** — 2026-09-02 | `atlas-tools`, `atlas-runtime` | EPIC-50 |
| [EPIC-56](EPIC-56-memory-provenance-wiki.md) | Memory provenance + wiki + fork | P3+ | OpenClaw P0 | **Done** — 2026-09-17 | `atlas-memory`, … | EPIC-02, 08, 23, 45, 48 |
| [EPIC-57](EPIC-57-secretref-approvals.md) | SecretRef + approvals request-bound | P3+ | OpenClaw P1 | **Done** — 2026-09-17 | `atlas-types`, `atlas-tools`, … | EPIC-53, 42, 27 |
| [EPIC-58](EPIC-58-skills-workshop.md) | Skills Workshop + Skill Cards | P3+ | OpenClaw P2 | **Done** — 2026-09-17 | `atlas-context`, `atlas-supervisor`, … | EPIC-28, 46, 39 |
| [EPIC-59](EPIC-59-shared-sessions.md) | Shared sessions (multiplayer) | P3+ | OpenClaw P3 | **Done** — 2026-09-17 | `atlas-runtime`, `atlas-admin`, … | EPIC-14, 35, 45, 56 |
| [EPIC-60](EPIC-60-automations-resilience.md) | Cron recovery + conditions + alerts | P3+ | OpenClaw P4* | **Done** — 2026-09-17 | `atlas-supervisor`, `atlas-cli` | EPIC-31 |
| [EPIC-61](EPIC-61-plugin-control-ui.md) | Plugin Control UI | P3+ | OpenClaw P5 | **Done** — 2026-09-17 | `atlas-admin`, `atlas-plugins` | EPIC-39, 19, 46 |
| [EPIC-62](EPIC-62-computer-use.md) | Computer Use (desktop) | P3+ | OpenClaw P6 | **Done** — 2026-09-17 | `atlas-ports`, `atlas-tools` | EPIC-51, 50, 27 |
| [EPIC-63](EPIC-63-doctor-repair.md) | Doctor repair + update inspect | P3+ | OpenClaw ops | **Done** — 2026-09-17 | `atlas-cli`, `atlas-admin` | EPIC-06 |
| [EPIC-64](EPIC-64-packages-scorecard-mcp-apps.md) | Packages, scorecard, MCP Apps | P3+ | OpenClaw P7 | **Done** — 2026-09-17 | docs / cli / admin | EPIC-58, 61 |
| [EPIC-65](EPIC-65-tool-packs-kern.md) | Ruby tool packs + sandbox continuum (Firecracker-first) | P3+ | — | **Done** — 2026-09-17 | `atlas-tools`, cli | EPIC-51, 50, 54, 05 |

\*Priorité Atlas : automations avant computer use (ops déjà cron-dépendantes).

## Reste à faire

Aucune epic P0/P1/P2 ouverte. **P3-slice 23–47 + EPIC-44/45** livrés. **Isolation Continuum EPIC-49…55** livré. **Mémoire retention EPIC-48** + **gap OpenClaw EPIC-56…64** livrés. Voir [isolation-continuum.md](../architecture/isolation-continuum.md), [maturity.md](../maturity.md) et [deepseek-harness-parity.md](../deepseek-harness-parity.md).

### OpenClaw 2.0 → Atlas (triage)

Ce qu’OpenClaw apporte **et que Clawdis/Atlas n’ont pas encore**, mappé sur l’existant (pas de doublon LanceDB / broker from scratch).

| Pri. | Epic | Gap OpenClaw | Déjà dans Atlas | Effort |
|------|------|--------------|-----------------|--------|
| **P0** | [56](EPIC-56-memory-provenance-wiki.md) | Cross-conversation + provenance + wiki + fork | EPIC-02/08/23 ; retention [48](EPIC-48-memory-retention.md) | Moyen |
| **P1** | [57](EPIC-57-secretref-approvals.md) | SecretRef + approvals attachées | EPIC-53 broker, 42 privacy, 27 policy | Faible–moyen |
| **P2** | [58](EPIC-58-skills-workshop.md) | Skill Workshop + cards + scan | EPIC-28 skills, 46 promotion tools | Moyen |
| **P3** | [59](EPIC-59-shared-sessions.md) | Multiplayer shared sessions | Teams 14, handoff rôle 35, swarm 20 | Lourd |
| **P4** | [60](EPIC-60-automations-resilience.md) | Cron recovery / conditions / alerts | EPIC-31 cron basique | Moyen |
| **P4-bis** | [63](EPIC-63-doctor-repair.md) | Doctor repair + update paths | `atlas doctor` checks only | Faible–moyen |
| **P5** | [61](EPIC-61-plugin-control-ui.md) | Plugin UI install/toggle | EPIC-39 + `/v1/plugins` list | Faible |
| **P6** | [62](EPIC-62-computer-use.md) | Desktop CUA | Sandbox 51–54 ; pas de desktop | Moyen |
| **P7** | [64](EPIC-64-packages-scorecard-mcp-apps.md) | Packages, LTS scorecard, MCP Apps | — | Tranche |

**Non retenu comme epic Atlas** : Android/Wear OS (hors Agent OS serveur) ; WhatsApp/Telegram (déjà backlog gateway post-39) ; remplacer Qdrant par LanceDB.

### P3 — mémoire & efficacité

| Epic | Objectif | Statut |
|------|----------|--------|
| [EPIC-48](EPIC-48-memory-retention.md) | TTL 6 mois, decay, prune, recall multi-scope | **Done** |
| [EPIC-56](EPIC-56-memory-provenance-wiki.md) | Provenance-gated cross-conversation + wiki + fork | **Done** |

### P3 — Isolation Continuum

| Epic | Objectif | Statut |
|------|----------|--------|
| [EPIC-49](EPIC-49-isolation-continuum.md) | Umbrella + architecture | **Done** |
| [EPIC-50](EPIC-50-security-profile.md) | Security profile agents/roles | **Done** |
| [EPIC-51](EPIC-51-sandbox-runner.md) | SandboxRunner + process | **Done** |
| [EPIC-52](EPIC-52-egress-gateway.md) | Network profiles + egress | **Done** |
| [EPIC-53](EPIC-53-credential-broker.md) | Credential broker | **Done** |
| [EPIC-54](EPIC-54-container-microvm.md) | Container + microVM | **Done** |
| [EPIC-55](EPIC-55-taint-behavior.md) | Taint / behavior shadow | **Done** |

### P3 — parity harness

| Epic | Objectif | Statut |
|------|----------|--------|
| [EPIC-44](EPIC-44-multi-tool-round.md) | N tool calls / round LLM | **Done** |
| [EPIC-45](EPIC-45-session-log-complet.md) | Log append-only trajectory | **Done** |

### P3 — nécessite secrets, GPU, ou un produit distinct

| Sujet | Pourquoi ce n'est pas fait | Prérequis |
|-------|----------------------------|-----------|
| **E2E Discord live** | Chemin live-ready livré (EPIC-11 + 21) ; pas de test CI sans bot | `DISCORD_BOT_TOKEN` + `DISCORD_APPLICATION_ID` + intents |
| **OAuth MCP interactif** | Bearer + rejet `:MCP_OAUTH_UNSUPPORTED` (EPIC-15/19) | Serveur d'autorisation OAuth (hors thèse Agent OS) |
| **Atropos GPU / boucle RL** | Export JSONL seulement (EPIC-18) | GPU + pipeline Atropos externe |
| **Admin React SPA** | Operator platform livré (`atlas-admin` /v1 + SPA + plugin mounts) — voir [operator-api.md](../operator-api.md) | Étendre panels plugins / Vite shell optionnel |
| **Swarm multi-hôtes / discovery** | Swarm lite same-host (EPIC-20/21) | UDP/mDNS ou bus multi-processus dédié |
| **API Gmail réelle** | Maildir fixture + stub live (EPIC-16) | OAuth Google |
| **Indexeurs codegraph polyglottes** | Ruby Ripper seulement (EPIC-15) | Parsers TS/Python/Go |
| **Planner LLM (DAG dynamique)** | DAG YAML validé par le moteur (EPIC-13) | Hors thèse « le moteur décide du processus » |
| **Telegram / Slack / voice** | Discord texte + STT audio léger (EPIC-11) ; voice channel full-duplex / autres canaux = [EPIC-39](EPIC-39-plugin-platform.md) | Gems `atlas-gateway-*` après EPIC-39 |
| **OpenTelemetry** | JSON logs + spans `runtime_events` (EPIC-38) ; port exporter stub = [EPIC-39](EPIC-39-plugin-platform.md) | Stack obs dédiée / export OTel |

### Stubs / limites connues (pas des epics)

| Zone | État actuel |
|------|-------------|
| LLM prod | OpenRouter prioritaire ; `MockProvider` seulement si `ATLAS_DEV_MOCK=1` ou pas de clé ; `atlas doctor` section stubs |
| Hindsight | Adapter HTTP + fallback Sequel ; reflect fail explicite si service down en prod |
| Qdrant | Client HTTP points + RRF ; dégradation FTS si down ; live skip sauf `ATLAS_LIVE_QDRANT=1` |
| Marketing loop | Fixtures déterministes `content_publish_loop` — tag `demo:` |
| Gmail live | Maildir fixture + stub live documenté hors scope OAuth |
| RuboCop | Offenses metrics préexistantes, non mass-corrigées |
| RSS 100 fibers | Spec pending sauf `ATLAS_STRICT_FIBER_RSS=1` ; bench 50 streams dans `benchmarks/fiber_stream_bench.rb` |
| Reload tools | Redis PUB/SUB + clear registry ; pas un Zeitwerk unload complet |
| Cron | `due?` minimal (tick 60s) — pas de parser cron complet ; recovery → [EPIC-60](EPIC-60-automations-resilience.md) |

### OpenClaw-gap — backlog priorisé

| Epic | Objectif | Statut |
|------|----------|--------|
| [EPIC-56](EPIC-56-memory-provenance-wiki.md) | Provenance + cross-conversation + wiki + fork | **Done P0** |
| [EPIC-57](EPIC-57-secretref-approvals.md) | SecretRef + approvals request-bound | **Done P1** |
| [EPIC-58](EPIC-58-skills-workshop.md) | Skills Workshop + Skill Cards | **Done P2** |
| [EPIC-59](EPIC-59-shared-sessions.md) | Shared sessions multiplayer | **Done P3** |
| [EPIC-60](EPIC-60-automations-resilience.md) | Automations recovery | **Done P4** |
| [EPIC-63](EPIC-63-doctor-repair.md) | Doctor repair | **Done P4-bis** |
| [EPIC-61](EPIC-61-plugin-control-ui.md) | Plugin Control UI | **Done P5** |
| [EPIC-62](EPIC-62-computer-use.md) | Computer Use | **Done P6** |
| [EPIC-64](EPIC-64-packages-scorecard-mcp-apps.md) | Packages / scorecard / MCP Apps | **Done P7** |

Voir aussi [maturity scorecard](../maturity.md) et [automations](../automations.md).

### Prochaine action possible (si on force P3)

1. Wayland / vision loop Computer Use (au-delà de X11Driver)
2. Provider clients wrapping SecretRef end-to-end ; Discord approval buttons
3. Explorer les candidats [parity DSH](../deepseek-harness-parity.md) (Code Mode)
4. Passer la [checklist Discord live](EPIC-21-hardening.md) avec un token opérateur
5. REX / improve loop — [docs/weekly-rex.md](../weekly-rex.md), [docs/improvement-loop.md](../improvement-loop.md)

## Gems livrées (24)

`atlas-types`, `atlas-ports`, `atlas-events`, `atlas-workflow`, `atlas-team`, `atlas-runtime`, `atlas-mission`, `atlas-supervisor`, `atlas-swarm`, `atlas-response`, `atlas-tools`, `atlas-memory`, `atlas-context`, `atlas-validator`, `atlas-eval`, `atlas-router`, `atlas-plugins`, `atlas-plugin-hermes-fc`, `atlas-plugin-caveman`, `atlas-plugin-codegraph`, `atlas-mcp`, `atlas-gateway`, `atlas-admin`, `atlas-cli`.

Toutes sont déclarées dans le `Gemfile` racine et dans `lib/tasks/architecture.rake`.

## Graphe de dépendances

```text
EPIC-00
  ├── EPIC-13 ── EPIC-14 ── EPIC-07
  ├── EPIC-01 ──┬── EPIC-05 ── EPIC-06 ──┬── EPIC-07
  │             │                         └── EPIC-11
  │             └── EPIC-03 ── EPIC-04
  │                      └── EPIC-10
  └── EPIC-02 ──┬── EPIC-04
                └── EPIC-08

EPIC-05 ── EPIC-09 ── EPIC-12 ── EPIC-15
EPIC-01 ── EPIC-12
EPIC-13 ── EPIC-15
EPIC-07 ── EPIC-16
EPIC-09 ── EPIC-16 ── EPIC-18
EPIC-08 ── EPIC-17 ── EPIC-19
EPIC-13 ── EPIC-16
EPIC-07 ── EPIC-20 ── EPIC-21
EPIC-05 ── EPIC-20
EPIC-19 ── EPIC-20
EPIC-07 ── EPIC-22
EPIC-04 ── EPIC-22
EPIC-02 ── EPIC-22
EPIC-11 ── EPIC-21
EPIC-15 ── EPIC-21
EPIC-02 ── EPIC-23
EPIC-22 ── EPIC-23
EPIC-04 ── EPIC-24
EPIC-10 ── EPIC-24
EPIC-22 ── EPIC-24
EPIC-10 ── EPIC-25
EPIC-01 ── EPIC-26 ── EPIC-30
EPIC-05 ── EPIC-27 ── EPIC-28 ── EPIC-32
EPIC-04 ── EPIC-28 ── EPIC-33
EPIC-07 ── EPIC-29 ── EPIC-30 ── EPIC-31
EPIC-15 ── EPIC-32
EPIC-11 ── EPIC-33
EPIC-05 ── EPIC-34 ── EPIC-35 ── EPIC-36
EPIC-27 ── EPIC-37
EPIC-29 ── EPIC-38
EPIC-11 + EPIC-12 + EPIC-27 + EPIC-34 + EPIC-37 + EPIC-38 ── EPIC-39
EPIC-38 + EPIC-29 + EPIC-39 ── EPIC-40
EPIC-40 + EPIC-31 + EPIC-14 ── EPIC-41
EPIC-40 + EPIC-38 + EPIC-28 + EPIC-34 + EPIC-41 ── EPIC-43
EPIC-16 + EPIC-29 + EPIC-38 + EPIC-28 + EPIC-42 ── EPIC-45 (Done)
EPIC-01 + EPIC-05 + EPIC-38 ── EPIC-44 (Done)
EPIC-02 + EPIC-08 + EPIC-23 + EPIC-47 ── EPIC-48 (Done)
EPIC-48 + EPIC-45 ── EPIC-56 (Done) ── EPIC-59 (Done)
EPIC-53 + EPIC-42 + EPIC-27 ── EPIC-57 (Done)
EPIC-28 + EPIC-46 ── EPIC-58 (Done)
EPIC-31 ── EPIC-60 (Done)
EPIC-39 + EPIC-19 ── EPIC-61 (Done)
EPIC-51 + EPIC-50 ── EPIC-62 (Done)
EPIC-06 ── EPIC-63 (Done)
EPIC-58 + EPIC-61 ── EPIC-64 (Done)
```

## Convention de nommage

- Fichiers : `EPIC-NN-<slug>.md`
- Stories : `NN.M` (ex. `3.4` = story 4 de l'EPIC-03)
- Branches Git suggérées : `epic/03-agent-os`, `epic/03-story-3.4-blackboard`
