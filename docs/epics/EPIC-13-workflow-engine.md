# EPIC-13 — Workflow Engine P0

**Statut** : Done (M1) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P0 |
| **Durée estimée** | 1,5 semaine |
| **Dépend de** | [EPIC-00](EPIC-00-foundation.md) |
| **Bloque** | [EPIC-03](EPIC-03-agent-os-p0.md), [EPIC-07](EPIC-07-supervisor.md), [EPIC-14](EPIC-14-teams.md) |
| **Gem** | `atlas-workflow` |

## Objectif

Moteur de workflow général (steps déterministes + agent + humain) piloté par des fichiers YAML. Remplace BMAD comme cœur d'orchestration : BMAD devient le sous-graphe `review` / `on_reject` du workflow `code_issue` Team DEV.

## Principe clé

> Le LLM propose du contenu ; le **moteur** décide du processus (DAG, retries, branches, approbations).

`atlas-workflow` **ne dépend pas** de `atlas-runtime` ni `atlas-mission`. Les steps `agent` appellent le port `LlmProvider` ; la persistence WorkflowRun arrive en EPIC-03.

## Périmètre

### In scope

- Modèles domaine : `WorkflowDefinition`, `StepDefinition`, `StepRun`, `WorkflowRun` (mémoire)
- Types de steps : `tool`, `agent`, `human`, `condition`, `parallel`
- Validation DAG (cycles) + tri topologique
- Parser YAML (`Psych` + `dry-schema`)
- `HandlerRegistry` pour handlers `tool` (ex. `git.clone`)
- `WorkflowExecutor` synchrone avec hook async (`on_async`) pour reprise humaine
- Stubs infra : `StubLlmProvider`, `StubHumanApproval`
- Exemples : `examples/workflows/code_issue.yml`, `gmail_triage.yml`
- RSpec : DAG, YAML, exécution tool, retry / `on_reject`

### Hors scope (cet epic)

- Persistence PostgreSQL WorkflowRun / StepRun (EPIC-03)
- Handlers réels `git.*`, `gmail.*` (EPIC-05 / EPIC-12)
- CLI `atlas workflow run` (EPIC-06)
- Team config et métriques (EPIC-14)
- Fibers / gem `async` (hooks documentés pour EPIC-07)

## Design technique

### Gem layout

```
gems/atlas-workflow/lib/atlas/workflow/
  domain/
    workflow_definition.rb
    step_definition.rb
    step_run.rb
    workflow_run.rb
    step_type.rb
    step_status.rb
    dag_validator.rb
    workflow_id.rb
  application/
    load_workflow.rb
    workflow_executor.rb
  infrastructure/
    workflow_yaml_loader.rb
    handler_registry.rb
    condition_evaluator.rb
    stub_llm_provider.rb
    stub_human_approval.rb
```

### StepDefinition

| Champ | Description |
|-------|-------------|
| `id` | Identifiant unique dans le workflow |
| `type` | `tool` \| `agent` \| `human` \| `condition` \| `parallel` |
| `depends_on` | IDs des steps prérequis |
| `handler` | Handler registry key (steps `tool` / `condition`) |
| `role` | Rôle agent (steps `agent`) |
| `inputs` / `outputs` | Refs blackboard (`section.key`) |
| `retry` | `{ max:, delay: }` ou entier |
| `on_failure` | `{ goto: step_id }` |
| `on_reject` | `{ retry: step_id, max: N }` — boucle BMAD |
| `when` | Expression dot-path ; skip si falsy |
| `always` | Exécuter même si upstream `failed` |
| `arms` | Steps `parallel` |

### StepRun — machine à états

```text
pending → running → done
                 → failed
                 → skipped
                 → waiting_human → running → done
```

### API d'exécution

```ruby
registry = Atlas::Workflow::HandlerRegistry.new
registry.register("git.clone") { |ctx| { path: "/tmp/repo" } }

workflow = Atlas::Workflow::LoadWorkflow.new.call("examples/workflows/code_issue.yml").value!

executor = Atlas::Workflow::WorkflowExecutor.new(handler_registry: registry)
result = executor.run(workflow: workflow, inputs: { "issue_id" => "42" })

run = result.value!          # Atlas::Workflow::WorkflowRun (in-memory)
run.step_run("review").status # :done
run.blackboard               # Hash section → key → value
```

Reprise step humain :

```ruby
executor.resume(run: run, workflow: workflow, step_id: "user_actions", human_payload: { approved: true })
```

Hook async (EPIC-07 fibers) :

```ruby
executor = Atlas::Workflow::WorkflowExecutor.new(
  handler_registry: registry,
  on_async: ->(hook) { Fiber.yield(hook.event, hook.step_id) }
)
```

## User stories

| ID | Story | Critères d'acceptation | Priorité |
|----|-------|------------------------|----------|
| 13.1 | DAG validation | Cycle → `Failure(ValidationError)` avant exécution | P0 |
| 13.2 | YAML loader | `code_issue.yml` et `gmail_triage.yml` parse OK | P0 |
| 13.3 | Handler registry | Step `tool` exécute handler enregistré par nom | P0 |
| 13.4 | Agent step stub | Step `agent` appelle `LlmProvider` stub | P0 |
| 13.5 | Human step | Step `human` passe par port `HumanApproval` | P0 |
| 13.6 | `on_reject` | Review reject → retry implement (max N) | P0 |
| 13.7 | `always` | Cleanup après échec upstream | P0 |
| 13.8 | Boundary CI | Gem n'importe pas runtime/cli/mission | P0 |

## Definition of Done

- [x] `bundle exec rspec` vert (foundation + workflow)
- [x] `bundle exec rubocop` sans offense (hors métriques préexistantes)
- [x] `bundle exec rake architecture:check` inclut `atlas-workflow`
- [x] Exemples YAML dans `examples/workflows/`
- [x] Intégration EPIC-03 WorkflowRun PG (livrée hors epic, via `atlas-mission`)

## Intégration EPIC-03 (blockers / next steps)

| Blocker | Owner epic | Action |
|---------|------------|--------|
| `WorkflowRun` PG + reprise crash | EPIC-03 | Porter `WorkflowRun` / `StepRun` vers tables `missions` / `task_nodes` généralisées |
| Blackboard générique | EPIC-03 | Brancher `write_blackboard` sur `BlackboardStore` |
| Runtime agent réel | EPIC-01 | Remplacer `StubLlmProvider` par adapter `RunTurn` |
| Handlers tool réels | EPIC-05 | Enregistrer `git.*`, `fs.*` dans supervisor |
| CLI | EPIC-06 | `atlas workflow run --team dev code_issue.yml` |

## Références

- [Teams + Workflow plan](../../.cursor/plans/teams_workflow_engine_overview_remplacer_bmad_comme_cœur_d'atlas_par_un_moteur_de_workflow_général_(_74e0b26c.plan.md)
- [EPIC-03 Agent OS](EPIC-03-agent-os-p0.md)
- Epic suivant : [EPIC-14 Teams](EPIC-14-teams.md) (stub doc à créer)
