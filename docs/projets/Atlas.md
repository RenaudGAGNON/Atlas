# llAtlas — Agent OS Ruby

> Orchestration déterministe d'agents au-dessus d'un runtime LLM minimal : Teams, workflows YAML, missions, mémoire, MCP, gateway Discord — le cœur n'est pas BMAD mais le moteur de workflow.

**Generated:** 2026-08-27 00:53:55 +0200 · Europe/Paris

## Summary

- **24 gems Ruby** en architecture hexagonale : workflow, team, supervisor, runtime, mission, memory, tools, gateway…
- Workflows **YAML DAG** avec checkpoints, étapes humaines, policy gates, hooks.
- CLI `atlas chat`, `workflow run`, `mission start`, `gateway`, `swarm`, `admin`.
- Benchmark harness Atlas vs Hermes (+ τ²-bench, SWE-bench).
- P3-slice EPIC-23–38 clos ; backlog : Discord live, OAuth MCP, swarm multi-hôtes.



## Pourquoi ce projet existe

Fournir une exécution d'agents **structurée et reproductible** là où les chaînes de prompts restent fragiles. Teams + Workflow YAML remplacent BMAD comme cœur. Cible : agent ops production avec traçabilité, garde-fous et extensibilité plugins.

## Ce qu'il fait


| Gem / surface        | Rôle                                                |
| -------------------- | --------------------------------------------------- |
| **atlas-workflow**   | Moteur DAG YAML (tool/agent/human steps)            |
| **atlas-team**       | Teams dev/marketing/improvement, rôles, toolsets    |
| **atlas-supervisor** | Exécution unifiée workflow + mission                |
| **atlas-runtime**    | FSM agent, providers LLM, boucle tools              |
| **atlas-mission**    | Persistance, blackboard, checkpoints, resume        |
| **atlas-memory**     | Recall/retain, failure memory, decision graph Neo4j |
| **atlas-cli**        | Thor CLI, REPL chat, doctor, validate               |
| **atlas-gateway**    | Discord live, slash commands, notify                |
| **atlas-mcp**        | Host MCP, stdio client                              |
| **atlas-admin**      | Operator API + SPA                                  |


Pipeline dispatch : `pre_hook → guardrails → PolicyGate → execute → post_hook`.

9 outils core : read/write/patch file, grep, shell, memory, echo, todo, skill.

## Stack technique

Ruby 4.0+ YJIT, Sequel (PostgreSQL/SQLite), Redis, Docker, Dry-monads, Thor, OpenRouter, Qdrant optionnel, RSpec (243+ examples).

## Architecture

```mermaid
flowchart TB
  cli[atlas-cli] --> boot[Atlas::Boot.for surface]
  boot --> sup[Supervisor]
  sup --> wf[Workflow Engine]
  sup --> miss[Mission]
  miss --> rt[Runtime FSM]
  rt --> llm[LLM Provider]
  rt --> tools[Dispatch Pipeline]
  tools --> hooks[Hooks]
  tools --> policy[Policy Gate]
  miss --> mem[Memory]
  gw[Gateway Discord] --> sup
  mcp[MCP Host] --> tools
```



Composition root : `Atlas::Boot.for(:cli|:gateway|:workflow|:cron|:mcp|:admin)`.

## Enjeux techniques

- **Orchestration déterministe** sur LLM non déterministes (checkpoints, human-in-the-loop).
- **24 gems** : frontières hexagonales maintenues via `bin/architecture`.
- **Context budget** : packing sous limites tokens.
- **Policy + guardrails** : deny paths, shell caps, PII redaction.
- **Improvement loop** : staging promotion, session reflection, weekly REX.
- **Parité harness** : benchmark vs Hermes Agent sur suite locale + τ² + SWE.



## État actuel

Mature et actif (août 2026). M1/M2 atteints, P2/P3 largement clos. WIP : TUI benchmark harness, hooks session_reflection/staging_promotion.

## Angles articles de blog

1. **YAML DAGs vs prompt chains** — pourquoi un moteur de workflow pour agents IA.
2. **Hexagonal à 24 gems** — garder le chaos LLM hors du domain layer.
3. **Checkpoints et étapes humaines** — workflows agents resumables après échec.
4. **Benchmark harness** — comparer Atlas et Hermes équitablement (local, τ², SWE).
5. **Improvement loop** — de la session reflection à la promotion d'outils.



## Sources

- `/home/renaud/dev/Atlas/README.md` · vue d'ensemble
- `/home/renaud/dev/Atlas/docs/architecture/hexagonal.md` · architecture
- `/home/renaud/dev/Atlas/docs/epics/README.md` · roadmap epics
- `/home/renaud/dev/Atlas/benchmarks/agent_harness/README.md` · benchmark harness
- `/home/renaud/dev/Atlas/examples/workflows/code_issue.yml` · workflow exemple

