# frozen_string_literal: true

require "spec_helper"
require "open3"
require "tmpdir"
require "fileutils"

RSpec.describe "workflow code_issue handlers", :integration do
  let(:registry) { Atlas::Workflow::HandlerRegistry.new }
  let(:executor) do
    Atlas::Workflow::WorkflowExecutor.new(
      handler_registry: registry,
      llm_provider: llm
    )
  end
  let(:llm) { Atlas::Workflow::StubLlmProvider.new }

  before do
    Atlas::Tools::WorkflowHandlers.register_all(registry)
    llm.register("developer") { { status: :approved, content: "fix" } }
    llm.register("reviewer") { { status: :approved, content: "ok" } }
  end

  it "executes tool steps against a local bare repository" do
    source = Dir.mktmpdir("source-repo")
    bare_repo = Dir.mktmpdir("bare-repo")
    system("git", "init", source, out: File::NULL, err: File::NULL)
    system("git", "-C", source, "config", "user.email", "dev@atlas.local", out: File::NULL, err: File::NULL)
    system("git", "-C", source, "config", "user.name", "Atlas", out: File::NULL, err: File::NULL)
    File.write(File.join(source, "app.rb"), "class App; def boot; end; end\n")
    system("git", "-C", source, "add", "app.rb", out: File::NULL, err: File::NULL)
    system("git", "-C", source, "commit", "-m", "init", out: File::NULL, err: File::NULL)
    system("git", "clone", "--bare", source, bare_repo, out: File::NULL, err: File::NULL)

    workflow_path = File.expand_path("../../../examples/workflows/code_issue.yml", __dir__)
    loader = Atlas::Workflow::WorkflowYamlLoader.new
    workflow = loader.load_file(workflow_path).value!

    inputs = {
      "issue_id" => "42",
      "repo_url" => bare_repo,
      "branch_prefix" => "issue/"
    }

    result = executor.run(workflow: workflow, inputs: inputs)
    expect(result).to be_success

    run = result.value!
    clone_step = run.step_run("clone")
    expect(clone_step.error).to be_nil, "clone failed: #{clone_step.error.inspect}"
    expect(run.step_run("workdir")).to be_done
    expect(clone_step).to be_done
    expect(run.step_run("index")).to be_done
    expect(run.completed?).to be(true)
  ensure
    FileUtils.rm_rf(bare_repo) if bare_repo
    FileUtils.rm_rf(source) if defined?(source) && source
  end

  it "filters a fixture mailbox without Gmail API" do
    mailbox = File.expand_path("../../../examples/fixtures/mailbox", __dir__)
    workflow = Atlas::Workflow::WorkflowDefinition.new(
      id: "gmail_unit",
      team: "personal",
      steps: [
        Atlas::Workflow::StepDefinition.new(id: "connect", type: :tool, handler: "gmail.connect"),
        Atlas::Workflow::StepDefinition.new(id: "fetch", type: :tool, depends_on: %w[connect], handler: "gmail.fetch_unread"),
        Atlas::Workflow::StepDefinition.new(id: "filter", type: :tool, depends_on: %w[fetch], handler: "mail.heuristic_filter")
      ]
    )

    result = executor.run(workflow: workflow, inputs: { "mailbox_path" => mailbox })
    expect(result).to be_success
    run = result.value!
    expect(run.completed?).to be(true)
    expect(run.blackboard.dig("gmail", "unread").size).to eq(2)
    expect(run.blackboard.dig("decisions", "needs_user_action")).to be(false)
    buckets = run.step_run("filter").output["filtered"].map { |msg| msg["bucket"] }
    expect(buckets).to contain_exactly("newsletter", "invoice")
  end
end
