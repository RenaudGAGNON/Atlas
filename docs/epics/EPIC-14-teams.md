# EPIC-14 — Teams config & métriques

**Statut** : Done (M2) — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P1 |
| **Durée estimée** | 1 semaine |
| **Dépend de** | [EPIC-13](EPIC-13-workflow-engine.md) |
| **Gem** | `atlas-team` |

## Objectif

Configurer des **Teams** (dev, marketing, improvement) avec workflows associés, profils de rôles (toolsets EPIC-07) et métriques de succès. Le registre permet au CLI et au supervisor de résoudre le workflow par défaut d'une team.

## Modèle

```yaml
# config/teams/dev.yml
team:
  id: dev
  description: "Software delivery"
  default_workflow: code_issue
  roles: [architect, developer, reviewer]
  workflows: [code_issue, bmad_design_review]
  success_metrics: [tests_pass, pr_merged]
```

```yaml
# config/roles/reviewer.yml
role: reviewer
toolset: [read_file, grep, memory, echo]
forbidden: [shell, write_file]
```

## Composants

| Composant | Rôle |
|-----------|------|
| `TeamDefinition` | Domaine — id, workflows, métriques |
| `RoleProfile` | Toolset + forbidden → capabilities |
| `TeamRegistry` | Charge `config/teams/*.yml` et `config/roles/*.yml` |
| `TeamYamlLoader` / `RoleYamlLoader` | Validation Dry::Schema |

## API

```ruby
registry = Atlas::Team::TeamRegistry.new
registry.find("dev")                    # → TeamDefinition
registry.default_workflow("dev")        # → "code_issue"
registry.list_workflows("dev")          # → ["code_issue", "bmad_design_review"]
registry.role_profile("reviewer")       # → RoleProfile
registry.resolve_workflow_path(team_id: "dev", workflow_ref: "code_issue")
```

## Teams livrées (P1)

| Team | Workflow par défaut | Métriques |
|------|---------------------|-----------|
| `dev` | `code_issue` | tests_pass, pr_merged |
| `marketing` | `content_publish_loop` (stub) | VA, display_rate, engagement_rate |
| `improvement` | `observability_feedback_loop` (stub) | failure_capture_rate, cost_per_turn |

## CLI

```bash
atlas workflow run --team dev code_issue.yml
# ou référence courte si le fichier n'existe pas localement :
atlas workflow run --team dev code_issue
```

## Definition of Done

- [x] Gem `atlas-team` sans dépendance runtime/mission
- [x] Config YAML teams + roles sous `config/`
- [x] `TeamRegistry` spec — load dev/marketing/improvement
- [x] Role reviewer — `write_file` interdit

## Références

- [EPIC-07 Supervisor](EPIC-07-supervisor.md)
- [EPIC-13 Workflow Engine](EPIC-13-workflow-engine.md)
