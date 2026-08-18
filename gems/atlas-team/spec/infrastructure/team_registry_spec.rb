# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Team::TeamRegistry do
  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:registry) { described_class.new(config_root: config_root) }

  describe "#find" do
    it "loads dev team from config/teams/dev.yml" do
      result = registry.find("dev")
      expect(result).to be_success

      team = result.value!
      expect(team.id).to eq("dev")
      expect(team.default_workflow).to eq("code_issue")
      expect(team.roles).to include("architect", "developer", "reviewer")
      expect(team.workflows).to include("code_issue", "bmad_design_review")
      expect(team.success_metrics).to include("tests_pass")
    end

    it "loads marketing and improvement stub teams" do
      marketing = registry.find("marketing").value!
      expect(marketing.default_workflow).to eq("content_publish_loop")

      improvement = registry.find("improvement").value!
      expect(improvement.default_workflow).to eq("observability_feedback_loop")
    end
  end

  describe "#list_workflows" do
    it "returns registered workflows for a team" do
      workflows = registry.list_workflows("dev").value!
      expect(workflows).to include("code_issue")
    end
  end

  describe "#role_profile" do
    it "loads reviewer role with write_file forbidden" do
      profile = registry.role_profile("reviewer").value!
      expect(profile.tool_allowed?("read_file")).to be(true)
      expect(profile.tool_allowed?("write_file")).to be(false)
      expect(profile.granted_capabilities).not_to include("fs:write")
    end
  end

  describe "#resolve_workflow_path" do
    it "resolves workflow id to examples/workflows path" do
      path = registry.resolve_workflow_path(team_id: "dev", workflow_ref: "code_issue").value!
      expect(path).to end_with("examples/workflows/code_issue.yml")
      expect(File.file?(path)).to be(true)
    end
  end
end
