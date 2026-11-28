# frozen_string_literal: true

require "spec_helper"
require "json"

RSpec.describe Atlas::Tools::Registry do
  let(:registry) { described_class.new(granted_capabilities: %w[fs:read]) }

  it "denies tools when capabilities are missing" do
    secret = Atlas.tool(:secret) do
      description "needs write"
      capability "fs:write"
      params { required(:path).filled(:string) }
      execute { |path:, **_kwargs| Atlas::Response.text(path) }
    end
    registry.register("secret", secret)

    response = registry.dispatch("secret", arguments: { path: "/tmp/x" })
    expect(response.code).to eq(:TOOL_DENIED)
  end

  it "returns validation errors for bad arguments" do
    registry.register("echo", Atlas::Tools::Core.echo)
    response = registry.dispatch("echo", arguments: {})
    expect(response.code).to eq(:VALIDATION_FAILED)
  end

  it "accepts path aliases for write_file" do
    registry = described_class.new(
      granted_capabilities: Atlas::Tools::Capabilities::ALL,
      shell_approval: Atlas::Tools::ShellApproval::AutoApprove.new
    )
    Atlas::Tools::Core.register_all(registry)
    Dir.mktmpdir do |dir|
      registry.with_context(Atlas::Tools::ExecutionContext.new(cwd: dir)) do
        response = registry.dispatch(
          "write_file",
          arguments: { filepath: "out.txt", text: "hello" }
        )
        expect(response.code).to eq(:SUCCESS)
        expect(File.read(File.join(dir, "out.txt"))).to eq("hello")
      end
    end
  end

  it "exposes JSON schema for LLM registration" do
    registry.register("echo", Atlas::Tools::Core.echo)
    schema = registry.fetch("echo")
    expect(schema).to respond_to(:call)
    expect(registry.llm_tools.first.dig(:function, :name)).to eq("echo")
  end
end

RSpec.describe Atlas::Tools::Core, :integration do
  let(:registry) { Atlas::Tools::Boot.default_registry(load_tool_packs: false) }
  let(:ctx) { Atlas::Tools::ExecutionContext.new }

  it "registers thirteen core tools" do
    expect(registry.list).to contain_exactly(
      "decide.batch",
      "desktop_click", "desktop_screenshot", "desktop_type",
      "echo", "grep", "memory", "patch_file", "read_file", "shell", "skill", "todo", "write_file"
    )
  end

  it "loads tool packs by default" do
    full = Atlas::Tools::Boot.default_registry
    expect(full.list).to include("text.normalize", "sandbox.run_script")
  end

  it "executes echo" do
    registry.with_context(ctx) do
      response = registry.dispatch("echo", arguments: { message: "hi" })
      expect(response.text_content).to eq("hi")
      expect(response.code).to eq(:SUCCESS)
    end
  end

  it "reads and writes files" do
    Dir.mktmpdir do |dir|
      local_ctx = Atlas::Tools::ExecutionContext.new(cwd: dir)
      registry.with_context(local_ctx) do
        registry.dispatch("write_file", arguments: { path: "a.txt", content: "hello\n" })
        response = registry.dispatch("read_file", arguments: { path: "a.txt" })
        expect(response.text_content).to include("hello")
      end
    end
  end

  it "manages todos" do
    registry.with_context(ctx) do
      registry.dispatch("todo", arguments: { action: "add", item: "ship M1" })
      response = registry.dispatch("todo", arguments: { action: "list" })
      expect(response.text_content).to include("ship M1")
    end
  end
end

RSpec.describe Atlas::Tools::ShellApproval::Callback do
  it "blocks shell when callback returns false" do
    approval = described_class.new { |**_kwargs| false }
    registry = Atlas::Tools::Registry.new(
      granted_capabilities: Atlas::Tools::Capabilities::ALL,
      shell_approval: approval
    )
    Atlas::Tools::Core.register_all(registry)

    registry.with_context(Atlas::Tools::ExecutionContext.new) do
      response = registry.dispatch("shell", arguments: { command: "echo hi" })
      expect(response.code).to eq(:TOOL_DENIED)
    end
  end
end

RSpec.describe Atlas::Tools::WorkflowHandlers do
  let(:registry) { Atlas::Workflow::HandlerRegistry.new }

  before { described_class.register_all(registry) }

  def handler_context(run, step_id: "workdir")
    step = Atlas::Workflow::StepDefinition.new(id: step_id, type: :tool, handler: step_id)
    Atlas::Workflow::HandlerRegistry::HandlerContext.new(
      workflow_run: run,
      step: step,
      inputs: {}
    )
  end

  it "registers fs, git, codegraph, and decide.batch handlers" do
    %w[
      fs.create_temp_workdir fs.remove_workdir
      git.clone git.create_branch git.push_commits
      codegraph.index codegraph.query
      decide.batch
    ].each do |name|
      expect(registry.registered?(name)).to be(true)
    end
  end

  it "runs decide.batch with a stubbed DecisionFactory" do
    require "atlas/router"

    engine = Class.new do
      include Atlas::Ports::DecisionEngine
      def decide(**)
        Atlas::Router::DecisionResult.new(
          answers: {
            "keep" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.8)
          },
          model: "stub"
        )
      end
    end.new
    allow(Atlas::Router::DecisionFactory).to receive(:build_batch)
      .and_return(Atlas::Router::DecideBatch.new(engine: engine))

    run = Atlas::Workflow::WorkflowRun.new(
      workflow: Atlas::Workflow::WorkflowDefinition.new(id: "t", team: "dev", steps: []),
      inputs: {
        "items" => [{ "id" => "a", "text" => "important note" }],
        "questions" => { "keep" => { "type" => "noul", "instructions" => "Keep?" } },
        "filter" => { "keep_if" => { "keep" => { "gte" => 0.6 } } }
      }
    )
    step = Atlas::Workflow::StepDefinition.new(id: "classify", type: :tool, handler: "decide.batch")
    result = registry.call("decide.batch", workflow_run: run, step: step, inputs: {})
    expect(result).to be_success
    expect(result.value!["kept_count"]).to eq(1)
    expect(run.blackboard.dig("decide", "kept").size).to eq(1)
  end

  it "chains workdir and clone handlers" do
    registry = Atlas::Workflow::HandlerRegistry.new
    described_class.register_all(registry)

    workflow = Atlas::Workflow::WorkflowDefinition.new(
      id: "chain",
      team: "dev",
      steps: [
        Atlas::Workflow::StepDefinition.new(id: "workdir", type: :tool, handler: "fs.create_temp_workdir"),
        Atlas::Workflow::StepDefinition.new(
          id: "clone", type: :tool, depends_on: %w[workdir], handler: "git.clone"
        )
      ]
    )

    bare = Dir.mktmpdir("bare")
    source = Dir.mktmpdir("source")
    system("git", "init", source, out: File::NULL)
    system("git", "-C", source, "commit", "--allow-empty", "-m", "init", out: File::NULL)
    system("git", "clone", "--bare", source, bare, out: File::NULL)

    run = Atlas::Workflow::WorkflowRun.new(workflow: workflow, inputs: { "repo_url" => bare })
    workdir_step = workflow.step("workdir")
    clone_step = workflow.step("clone")

    workdir_result = registry.call("fs.create_temp_workdir", workflow_run: run, step: workdir_step, inputs: {})
    expect(workdir_result).to be_success
    run.step_run("workdir").mark_done!(output: workdir_result.value!)
    expect(run.blackboard.dig("fs", "workdir")).to be_a(String)

    clone_result = registry.call("git.clone", workflow_run: run, step: clone_step, inputs: {})
    expect(clone_result).to be_success, clone_result.failure&.full_message(highlight: false)
  end

  it "indexes ruby files into codegraph.json" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "widget.rb"), "class Widget\n  def draw; end\nend\n")
      run = Atlas::Workflow::WorkflowRun.new(
        workflow: Atlas::Workflow::WorkflowDefinition.new(id: "t", team: "dev", steps: []),
        inputs: {}
      )
      run.write_blackboard(section: "git", key: "repo_path", value: dir)
      result = registry.call("codegraph.index", workflow_run: run, step: handler_context(run).step, inputs: {})
      expect(result).to be_success
      payload = result.value!
      expect(payload[:indexed]).to be(true)
      expect(File).to exist(payload[:path])
      graph = JSON.parse(File.read(payload[:path]), symbolize_names: true)
      expect(graph[:nodes].map { |node| node[:name] }).to include("Widget")

      query = registry.call(
        "codegraph.query",
        workflow_run: run,
        step: handler_context(run).step,
        inputs: { "name" => "Widget" }
      )
      expect(query.value![:count]).to be >= 1
    end
  end
end
