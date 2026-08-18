# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Types::Result do
  describe ".success" do
    it "wraps a value in Success" do
      result = described_class.success(:ok)
      expect(result).to be_success
      expect(result.value!).to eq(:ok)
    end
  end

  describe ".failure" do
    it "wraps an error in Failure" do
      error = Atlas::Types::ValidationError.new("invalid")
      result = described_class.failure(error)
      expect(result).to be_failure
      expect(result.failure).to eq(error)
    end
  end
end

RSpec.describe Atlas::Types::MissionId do
  it "is a frozen string subclass" do
    id = described_class.new("mission-1")
    expect(id).to eq("mission-1")
    expect(id).to be_frozen
    expect(id).to be_a(String)
  end

  it "rejects blank values" do
    expect { described_class.new("  ") }.to raise_error(ArgumentError, /blank/)
  end
end

RSpec.describe Atlas::Types::TaskId do
  it "strips whitespace" do
    expect(described_class.new("  task-1  ")).to eq("task-1")
  end
end

RSpec.describe Atlas::Types::SessionId do
  it "is frozen" do
    expect(described_class.new("sess-1")).to be_frozen
  end
end

RSpec.describe Atlas::Types::Enums do
  describe "Scope" do
    it "accepts valid scope symbols" do
      expect(described_class::Scope[:mission]).to eq(:mission)
    end

    it "rejects invalid scope symbols" do
      expect { described_class::Scope[:invalid] }.to raise_error(Dry::Types::ConstraintError)
    end
  end

  describe "TaskStatus" do
    it "lists expected statuses" do
      expect(described_class::TASK_STATUSES).to include(:pending, :running, :completed)
    end
  end
end

RSpec.describe Atlas::Types::ValidationError do
  it "inherits from Atlas::Error" do
    expect(described_class.new).to be_a(Atlas::Error)
  end
end

RSpec.describe Atlas::Types::BudgetExceededError do
  it "inherits from Atlas::Error" do
    expect(described_class.new).to be_a(Atlas::Error)
  end
end
