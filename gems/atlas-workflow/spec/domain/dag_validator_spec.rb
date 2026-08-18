# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Workflow::DagValidator do
  def step(id, depends_on: [])
    Atlas::Workflow::StepDefinition.new(id: id, type: :tool, handler: "test.#{id}", depends_on: depends_on)
  end

  describe ".validate!" do
    it "accepts a valid DAG" do
      steps = [step("a"), step("b", depends_on: %w[a]), step("c", depends_on: %w[b])]
      result = described_class.validate!(steps)
      expect(result).to be_success
      expect(result.value!).to eq(%w[a b c])
    end

    it "rejects a cycle" do
      steps = [
        step("a", depends_on: %w[c]),
        step("b", depends_on: %w[a]),
        step("c", depends_on: %w[b])
      ]
      result = described_class.validate!(steps)
      expect(result).to be_failure
      expect(result.failure.message).to match(/cycle detected/)
    end
  end

  describe ".topological_sort" do
    it "orders dependencies before dependents" do
      steps = [step("clone", depends_on: %w[workdir]), step("workdir")]
      expect(described_class.topological_sort(steps)).to eq(%w[workdir clone])
    end
  end
end
