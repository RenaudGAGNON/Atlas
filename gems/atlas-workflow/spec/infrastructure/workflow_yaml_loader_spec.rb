# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Workflow::WorkflowYamlLoader do
  let(:loader) { described_class.new }
  let(:examples_root) { File.expand_path("../../../../examples/workflows", __dir__) }

  describe "#load_file" do
    it "loads code_issue.yml" do
      path = File.join(examples_root, "code_issue.yml")
      result = loader.load_file(path)

      expect(result).to be_success
      workflow = result.value!
      expect(workflow.id.to_s).to eq("code_issue")
      expect(workflow.team).to eq("dev")
      expect(workflow.steps.map(&:id)).to include("implement", "review", "cleanup")
    end

    it "loads gmail_triage.yml" do
      path = File.join(examples_root, "gmail_triage.yml")
      result = loader.load_file(path)

      expect(result).to be_success
      workflow = result.value!
      expect(workflow.id.to_s).to eq("gmail_triage")
      expect(workflow.step("user_actions").when_expr).to eq("decisions.needs_user_action")
    end

    it "loads content_publish_loop.yml with wait: 48h" do
      path = File.join(examples_root, "content_publish_loop.yml")
      result = loader.load_file(path)

      expect(result).to be_success
      workflow = result.value!
      expect(workflow.step("collect").wait).to eq("48h")
      expect(workflow.step("compare").handler).to eq("marketing.compare_predicted_vs_actual")
    end

    it "loads observability_feedback_loop.yml" do
      path = File.join(examples_root, "observability_feedback_loop.yml")
      result = loader.load_file(path)

      expect(result).to be_success
      workflow = result.value!
      expect(workflow.step("ingest").handler).to eq("obs.ingest_logs_and_corrections")
      expect(workflow.step("export").wait).to eq("48h")
    end

    it "loads sdd_from_brief.yml with human gates" do
      path = File.join(examples_root, "sdd_from_brief.yml")
      result = loader.load_file(path)

      expect(result).to be_success
      workflow = result.value!
      expect(workflow.id.to_s).to eq("sdd_from_brief")
      expect(workflow.team).to eq("dev")
      expect(workflow.steps.map(&:id)).to include(
        "collect_context",
        "answer_study",
        "validate_architecture",
        "validate_plan",
        "implement",
        "update_docs"
      )
      expect(workflow.step("answer_study")).to be_human
      expect(workflow.step("validate_architecture")).to be_human
      expect(workflow.step("validate_plan")).to be_human
      expect(workflow.step("review").on_reject[:retry]).to eq("implement")
    end

    it "loads early_stop.min_score" do
      yaml = <<~YAML
        workflow:
          id: early
          team: dev
          early_stop:
            min_score: 0.7
          steps:
            - id: only
              type: tool
              handler: test.only
      YAML

      result = loader.load_string(yaml)
      expect(result).to be_success
      expect(result.value!.early_stop_min_score).to eq(0.7)
    end

    it "rejects cyclic workflows" do
      yaml = <<~YAML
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

      result = loader.load_string(yaml)
      expect(result).to be_failure
      expect(result.failure.message).to match(/cycle/)
    end
  end
end
