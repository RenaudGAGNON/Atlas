# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Mission::StartWorkflowRun do
  include_context "mission database"

  let(:workflow_path) { File.expand_path("../../../../examples/workflows/code_issue.yml", __dir__) }

  it "persists mission and steps from workflow YAML" do
    result = described_class.new(db).call(
      workflow_path: workflow_path,
      inputs: { "issue_id" => "42", "repo_url" => "https://example.com/repo.git" }
    )

    expect(result).to be_success
    payload = result.value!
    mission = payload[:mission]
    expect(mission.workflow_id).to eq("code_issue")
    expect(mission.team_id).to eq("dev")
    expect(mission.step_runs.size).to eq(8)
    expect(mission.step_runs.map(&:step_type).uniq).to include("tool", "agent")
  end

  it "rejects cyclic DAG before persist" do
    cyclic_yaml = <<~YAML
      workflow:
        id: cyclic
        team: dev
        steps:
          - id: a
            type: tool
            handler: test.a
            depends_on: [b]
          - id: b
            type: tool
            handler: test.b
            depends_on: [a]
    YAML

    path = File.join(Dir.tmpdir, "cyclic_workflow_#{Process.pid}.yml")
    File.write(path, cyclic_yaml)

    result = described_class.new(db).call(workflow_path: path)
    expect(result).to be_failure
    expect(result.failure.message).to include("cycle")
    expect(db[:missions].count).to eq(0)
  ensure
    FileUtils.rm_f(path)
  end
end
