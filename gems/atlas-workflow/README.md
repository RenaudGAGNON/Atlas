# atlas-workflow

YAML-driven workflow engine for Atlas Teams (EPIC-13).

## Layout

```
lib/atlas/workflow/
  domain/           WorkflowDefinition, StepDefinition, StepRun, DagValidator
  application/      LoadWorkflow, WorkflowExecutor
  infrastructure/   WorkflowYamlLoader, HandlerRegistry, port stubs
```

## Quick start

```ruby
require "atlas/workflow"

registry = Atlas::Workflow::HandlerRegistry.new
registry.register("git.clone") { |ctx| { path: "/tmp/repo" } }

loader = Atlas::Workflow::LoadWorkflow.new
workflow = loader.call("examples/workflows/code_issue.yml").value!

executor = Atlas::Workflow::WorkflowExecutor.new(handler_registry: registry)
run = executor.run(workflow: workflow, inputs: { "issue_id" => "42" }).value!
```

See `docs/epics/EPIC-13-workflow-engine.md` for full scope and EPIC-03 integration notes.
